part of '../shared_part_builder.dart';

/// build_runner option key (`zorphyBuilder`/`:zorphy`): max lines per emitted
/// grouped part file AND the split trigger — a sealed family whose generated
/// output exceeds it is emitted into grouped part files. `<= 0` disables
/// grouping and always writes the single colocated `<library>.zorphy.dart`.
/// See issue #1729.
const String kGroupedPartThresholdOption = 'grouped_part_threshold';

/// Default: a sealed archetype whose generated family exceeds 4000 lines is
/// split; smaller archetypes keep the single colocated part untouched (issue
/// #1729 AC2).
const int kDefaultGroupedPartThreshold = 4000;

/// Lines of per-part header (`// dart format width=80` + `part of …` + blank +
/// `// ignore_for_file: type=lint`) the packer reserves so the assembled,
/// re-formatted part file stays within the configured cap (issue #1729).
const int kGroupedPartHeaderReserveLines = 16;

/// One grouped part file's declarations (headerless — the builder adds the
/// `part of` header and the lint header). The slices are the exact formatted
/// declaration slices of the single-part output, so partitioning cannot change
/// the generated surface.
class GroupedPart {
  const GroupedPart(this.index, this.declarations);

  /// 1-based part index; the file is `<library>.zorphy.part<index>.dart`.
  final int index;

  /// The part's declarations, joined by blank lines, already formatted.
  final String declarations;
}

/// The split plan for one library's composed part.
class GroupedPartsPlan {
  const GroupedPartsPlan(this.parts);

  /// The grouped parts in emission order; one element means "no split"
  /// (the single colocated part is written instead, byte-identical).
  final List<GroupedPart> parts;

  bool get isSplit => parts.length > 1;
}

/// Reads `grouped_part_threshold` from builder options: absent → the default
/// (automatic splitting); a non-int throws (fail closed); `<= 0` disables
/// grouping. Recognised keys only — anything else is a caller error, not a
/// silent default.
int groupedPartThresholdFromOptions(BuilderOptions options) {
  final raw = options.config[kGroupedPartThresholdOption];
  if (raw == null) return kDefaultGroupedPartThreshold;
  final int value;
  if (raw is int) {
    value = raw;
  } else if (raw is String) {
    value =
        int.tryParse(raw.trim()) ??
        (throw ArgumentError.value(
          raw,
          kGroupedPartThresholdOption,
          'grouped_part_threshold must be an integer number of lines '
          '(use 0 or a negative number to disable grouping)',
        ));
  } else {
    throw ArgumentError.value(
      raw,
      kGroupedPartThresholdOption,
      'grouped_part_threshold must be an integer number of lines '
      '(use 0 or a negative number to disable grouping)',
    );
  }
  return value;
}

/// Plans the grouped-part split of an already-formatted single-part output.
///
/// The output is parsed and its top-level declarations sliced; each declaration
/// is assigned to its sealed-hierarchy family (through [localNodes] by generated
/// class name, with the emitter's per-node helper suffixes aliased back to their
/// node) or to a shared bucket for cross-cutting helpers. Buckets are packed
/// into parts of at most [threshold] lines, deterministic in emission order; a
/// single family over the cap is chunked across consecutive parts. When no
/// family exceeds the cap the plan holds one part and the caller writes the
/// single colocated part unchanged.
@visibleForTesting
GroupedPartsPlan planGroupedParts({
  required String formattedSingleOutput,
  required List<ZorphyNodeIr> localNodes,
  required int threshold,
}) {
  // Generated class name -> node, with the emitter's per-node helper suffixes
  // aliased to their node so helpers group with their family. An alias that is
  // itself another node's primary name does not steal that node's declaration.
  final byName = <String, ZorphyNodeIr>{};
  for (final node in localNodes) {
    byName.putIfAbsent(node.cleanName, () => node);
  }
  for (final node in localNodes) {
    for (final alias in _helperAliases(node.cleanName)) {
      if (byName.containsKey(alias)) continue;
      byName[alias] = node;
    }
  }

  final unit = parseString(content: formattedSingleOutput).unit;
  final families = <String, List<String>>{};
  final shared = <String>[];
  for (final declaration in unit.declarations) {
    final slice = formattedSingleOutput.substring(
      declaration.offset,
      declaration.end,
    );
    final node = _declarationName(declaration) == null
        ? null
        : byName[_declarationName(declaration)];
    if (node == null) {
      shared.add(slice);
    } else {
      (families[(node.root ?? node).cleanName] ??= <String>[]).add(slice);
    }
  }

  // Deterministic bucket order: shared first, then families by root name.
  final buckets = <List<String>>[
    if (shared.isNotEmpty) shared,
    for (final key in families.keys.toList()..sort()) families[key]!,
  ];

  // F1: the split trigger is a sealed FAMILY over the cap, not the total.
  // When no bucket exceeds it the plan holds ONE part (the whole output) and
  // the caller writes the single colocated part unchanged — never a grouped
  // split of a total that no single family crosses, which would fail closed on
  // an un-migrated library that previously emitted one part.
  final anyBucketOverCap = buckets.any(
    (bucket) => _lines(bucket.join('\n\n')) > threshold,
  );
  if (!anyBucketOverCap) {
    return GroupedPartsPlan([GroupedPart(1, buckets.join('\n\n'))]);
  }

  final parts = <String>[];
  var current = <String>[];
  void flushCurrent() {
    if (current.isNotEmpty) {
      parts.add(current.join('\n\n'));
      current = <String>[];
    }
  }

  for (final bucket in buckets) {
    if (_lines(bucket.join('\n\n')) > threshold) {
      // One family over the cap: flush, then chunk it into <= cap parts.
      flushCurrent();
      var chunk = <String>[];
      for (final slice in bucket) {
        if (chunk.isNotEmpty &&
            _lines([...chunk, slice].join('\n\n')) > threshold) {
          parts.add(chunk.join('\n\n'));
          chunk = <String>[slice];
        } else {
          chunk = [...chunk, slice];
        }
      }
      if (chunk.isNotEmpty) parts.add(chunk.join('\n\n'));
    } else {
      if (current.isNotEmpty &&
          _lines([...current, ...bucket].join('\n\n')) > threshold) {
        flushCurrent();
      }
      current.addAll(bucket);
    }
  }
  flushCurrent();

  return GroupedPartsPlan([
    for (var i = 0; i < parts.length; i++) GroupedPart(i + 1, parts[i]),
  ]);
}

/// The per-node helper name suffixes the emitter adds (`<Name>MockData`,
/// `<Name>Lenses`, `<Name>Patch`, `<Name>Descriptor`, `_<Name>Descriptor`),
/// aliased back to [cleanName] so a family's helpers travel with it.
List<String> _helperAliases(String cleanName) => [
  '${cleanName}MockData',
  '${cleanName}Lenses',
  '${cleanName}Patch',
  '_${cleanName}Descriptor',
  '${cleanName}Descriptor',
];

/// The top-level declaration name, or null when the declaration carries none
/// (rare at top level — such a declaration falls to the shared bucket, which is
/// still emitted, just not family-grouped). Analyzer 14 accessors:
/// `ClassDeclaration`/`EnumDeclaration` expose `namePart`, `TypeAlias` is the
/// typedef type, and extensions are optionally named.
String? _declarationName(
  CompilationUnitMember declaration,
) => switch (declaration) {
  ClassDeclaration classDeclaration =>
    classDeclaration.namePart.typeName.lexeme,
  EnumDeclaration enumDeclaration => enumDeclaration.namePart.typeName.lexeme,
  FunctionDeclaration functionDeclaration => functionDeclaration.name.lexeme,
  MixinDeclaration mixinDeclaration => mixinDeclaration.name.lexeme,
  TypeAlias typedefDeclaration => typedefDeclaration.name.lexeme,
  ExtensionDeclaration extensionDeclaration =>
    extensionDeclaration.name?.lexeme,
  _ => null,
};

int _lines(String source) => source.isEmpty ? 0 : source.split('\n').length;
