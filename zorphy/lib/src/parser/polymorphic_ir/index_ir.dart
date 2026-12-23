part of '../polymorphic_ir.dart';

final class ZorphyIndexIr {
  /// The declared index name, or `null` for the joined-field-name default.
  final String? name;

  /// The ordered component field names.
  final List<String> fields;

  /// Whether the index enforces tuple uniqueness.
  final bool unique;

  /// Whether the annotation declared a component that is not a `Symbol`.
  ///
  /// The parser keeps the valid components and flags the rest here instead of
  /// dropping them silently: an index that narrowed to a subset of what the
  /// user wrote (or to nothing at all) would otherwise emit a tuple that is
  /// not the declared one, with no diagnostic (issue #996).
  final bool malformed;

  /// The RESOLVED segments of every dotted path component, keyed by the
  /// component string (`current.observedAtMillis`), in hop order
  /// (issue #1275).
  ///
  /// The hierarchy resolver walks each path through the analyzer's getter
  /// chain, so the emitter reads each hop's exact type and nullability
  /// instead of re-deriving them from the node graph. Empty for top-level
  /// components and for hand-built IR that never ran the resolver.
  final Map<String, List<ZorphyIndexPathSegment>> pathSegments;

  const ZorphyIndexIr({
    this.name,
    required this.fields,
    this.unique = false,
    this.malformed = false,
    this.pathSegments = const {},
  });

  /// A copy carrying resolved [pathSegments]; every other declaration is
  /// kept. Used by the hierarchy resolver to attach what it walked.
  ZorphyIndexIr copyWith({
    Map<String, List<ZorphyIndexPathSegment>>? pathSegments,
  }) => ZorphyIndexIr(
    name: name,
    fields: fields,
    unique: unique,
    malformed: malformed,
    pathSegments: pathSegments ?? this.pathSegments,
  );

  /// The effective Dart member name: the declared name, or the camel-joined
  /// component names (`sellerId` + `channel` -> `sellerIdChannel`; a nested
  /// path `current.observedAtMillis` -> `currentObservedAtMillis`).
  ///
  /// Dotted path segments are folded into the SAME identifier so a
  /// `@ZorphyIndex.path(['current.observedAtMillis'])` never emits a '.' in a
  /// Dart member name (issue #1275).
  String get effectiveName {
    final declared = name;
    if (declared != null && declared.isNotEmpty) return declared;
    if (fields.isEmpty) return '';
    final words = <String>[];
    for (final field in fields) {
      for (final segment in field.split('.')) {
        if (segment.isEmpty) continue;
        words.add(
          words.isEmpty
              ? segment
              : '${segment[0].toUpperCase()}${segment.substring(1)}',
        );
      }
    }
    return words.join();
  }
}

/// One resolved hop of a dotted `@ZorphyIndex.path` component (issue #1275).
///
/// The hierarchy resolver produces these while validating the path, so an
/// emitter knows the hop's exact type and whether the next hop needs `?.`
/// without re-walking the node graph.
final class ZorphyIndexPathSegment {
  /// The field or getter name at this hop (`current`, `observedAtMillis`).
  final String name;

  /// The hop's declared type as source text, nullability included
  /// (`int?`, `$PriceCurrent`).
  final String type;

  /// Whether this hop's type is nullable, so the next hop is null-aware.
  final bool isNullable;

  const ZorphyIndexPathSegment({
    required this.name,
    required this.type,
    required this.isNullable,
  });

  @override
  String toString() => '$type $name${isNullable ? ' (nullable)' : ''}';
}

/// One node of a polymorphic hierarchy.
///
/// A node keeps BOTH names: [className] is the declared identifier
/// (`$UiNode`, `$$UiNode`), and [cleanName] is the generated class name
/// (`UiNode`) — the same split `ClassMetadata` uses, so emitters read the
/// field they need without re-deriving it.
