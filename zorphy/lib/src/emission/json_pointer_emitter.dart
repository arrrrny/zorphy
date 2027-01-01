/// IR-native JSON-Pointer resolver for the v3 archetypes (ISSUE-0230,
/// arrrrny/zorphy#230).
///
/// The legacy [JsonPointerGenerator] (`generators/json_pointer_generator.dart`)
/// emits the same `static ZorphyLens<T, Object?>? resolvePath(String pointer)`
/// entry point, but reads the analyzer's `ClassElement`/`ClassMetadata`. The v3
/// production path never builds those, so this emitter is the IR-native twin: it
/// reads the resolved [PolymorphicIr] and emits one resolver per non-generic
/// node — sealed roots and abstract intermediates included, since the issue
/// requires the root surface to resolve too.
///
/// The body is a Dart 3 `switch` expression over the pointer's own segments, so
/// one lookup costs one switch step per segment — O(depth) — with no regex, no
/// `dart:mirrors` and no reflective field lookup, which keeps it valid under AOT
/// (the #193 latency guard). Three cases, in resolution order:
///
/// 1. **Nested** (`/editDraft/price`) — the head segment names a field whose
///    type is another composed class, so the remainder is handed to that type's
///    own `resolvePath` and the two lenses are composed with [ZorphyLens.then].
/// 2. **Visible here** (`/id` on any node) — the field is part of this node's
///    own payload (declared on it or inherited), so the lens reads `root.<field>`
///    directly and writes through `copyWith` (a sealed root dispatches the write
///    to the concrete leaf the receiver actually is).
/// 3. **Subtype-only** (`/version` on the root) — the field exists only on some
///    strict subtype, so the lens dispatches on the RUNTIME subtype and its
///    fallback arm answers `null` (read) / the receiver unchanged (write). That
///    is what makes `Event.resolvePath('/version')` safe on a plain `Event`.
library;

import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../helpers.dart' as helpers;
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';

part 'json_pointer_emitter_internal.dart';
part 'json_pointer_resolution.dart';

/// RFC 6901-escapes a reference token for use as a JSON-Pointer segment:
/// `~` → `~0` and `/` → `~1`, applied in that order so the `~` introduced by
/// the `/` escape is not re-escaped. [pointerConstFields] and the nested
/// delegation in [_body] both escape the wire name with this, so the emitted
/// pointer segment is the RFC 6901 pointer a client actually sends rather than
/// the raw wire name (arrrrny/zorphy#1553; the #215 escaping lesson).
String _escapePointerToken(String raw) =>
    raw.replaceAll('~', '~0').replaceAll('/', '~1');

/// Emits the v3 `resolvePath` static method for every non-generic node.
final class JsonPointerEmitter {
  /// Creates a pointer emitter over [ir], the whole library graph — a node's
  /// resolver dispatches into its subtypes and nested types, so the emitter
  /// needs every node, not just the one it is emitting.
  ///
  /// [localQualNames], when non-null, restricts emitted `resolvePath` rebuild
  /// switches to the nodes this library declares (issue #1383): a
  /// cross-library leaf is left to a fallback arm instead of being named in a
  /// part that does not declare it.
  JsonPointerEmitter(this.ir, {this.localQualNames}) {
    _fields = _JsonPointerFields(this);
  }

  /// The whole resolved library graph.
  final PolymorphicIr ir;

  /// The locally-declared node qualified names, or null for no filter (#1383).
  final Set<String>? localQualNames;

  /// Expression/field classification helpers (issue #1463).
  late final _JsonPointerFields _fields;

  /// The clean names that will carry a `resolvePath` — the only legal targets
  /// of a nested delegation (`<Type>.resolvePath(remainder)`).
  /// Memoized because nested resolution checks this once per field.
  late final Set<String> _resolverNames = {
    // Every non-generic node carries a resolver, intents included since
    // issue #1137 (they now carry the `copyWith` a resolver writes through).
    for (final node in ir.nodes.values)
      if (node.typeParameters.isEmpty) node.cleanName,
  };

  /// The `resolvePath` static method for every non-generic node, keyed by
  /// `nodeMapKey(node)` (`qualifiedName` when present, else `className`) — the
  /// shape [PolymorphicClassEmitter]'s `extraMethods` map takes.
  Map<String, Method> resolvePathMethods() {
    final result = <String, Method>{};
    for (final node in ir.nodes.values) {
      if (node.typeParameters.isNotEmpty) continue;
      // A node that declares its own `resolvePath` keeps it; emitting the
      // static would be a duplicate member the analyzer rejects.
      if (_declaresOwnResolver(node)) continue;
      result[nodeMapKey(node)] = _buildResolvePath(node);
    }
    return result;
  }

  /// The per-field JSON-Pointer constants for every node that carries a
  /// `resolvePath`, keyed by `nodeMapKey(node)` (`qualifiedName` when present,
  /// else `className`) — the shape [PolymorphicClassEmitter]'s `extraFields`
  /// map takes (arrrrny/zorphy#802).
  ///
  /// One `static const String <field>Pointer = '/<field>';` per visible field,
  /// emitted ONCE on the owning class and referenced from the `resolvePath`
  /// switch arm, the `<Name>Lenses` lens and the `<Name>Fields` descriptor. A
  /// single literal per field collapses the `builtin.arith.div` pointer mutants
  /// from three-or-four per field to one.
  Map<String, List<Field>> pointerConstFields() {
    final result = <String, List<Field>>{};
    final allocations = pointerConstNames();
    for (final node in _constBearingNodes) {
      // A node that declares its own `resolvePath` field KEEPS its pointer
      // constants: the lens and descriptor emitters still reference
      // `<Entity>.<field>Pointer` for every field, so skipping the constants
      // here would emit an undeclared name (review finding on #803). Only the
      // static `resolvePath` METHOD is skipped for such a node (see
      // [resolvePathMethods]), because it would conflict with the instance
      // field — the constants do not.
      final constNames = allocations[nodeMapKey(node)];
      if (constNames == null) continue;
      final fields = <String, _Field>{
        ..._fields._visibleFields(node),
        ..._fields._subtypeOnlyFields(node),
      };
      result[nodeMapKey(node)] = <Field>[
        for (final entry in constNames.entries)
          Field((f) {
            f
              ..name = entry.value
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = refer('String')
              ..assignment = Code(
                dartStringLiteral(
                  '/${_escapePointerToken(fields[entry.key]?.wireName ?? entry.key)}',
                ),
              );
          }),
      ];
    }
    return result;
  }

  /// The pointer-constant name each field of every constant-bearing node was
  /// allocated, keyed by `nodeMapKey(node)` (`qualifiedName` when present,
  /// else `className`) then field name — the allocation
  /// [pointerConstFields] DECLARES, published so the boundary codec's decode
  /// side references it instead of re-emitting the field's `'/field'` literal
  /// (review finding on arrrrny/zorphy#803).
  ///
  /// A node absent from this map receives no constants — a generic node (a
  /// static member cannot name a type parameter) — so a reference to
  /// `<field>Pointer` there would be undeclared; those emitters keep the
  /// literal.
  Map<String, Map<String, String>> pointerConstNames() {
    final result = <String, Map<String, String>>{};
    for (final node in _constBearingNodes) {
      final visible = _fields._visibleFields(node);
      final subtypeOnly = _fields._subtypeOnlyFields(node);
      final all = <String, _Field>{...visible, ...subtypeOnly};
      if (all.isEmpty) continue;
      result[nodeMapKey(node)] = allocatePointerConstNames(
        visible.keys,
        all.keys,
        node.cleanName,
      );
    }
    return result;
  }

  /// The nodes [pointerConstFields] declares constants on.
  Iterable<ZorphyNodeIr> get _constBearingNodes =>
      ir.nodes.values.where((node) => node.typeParameters.isEmpty);

  bool _declaresOwnResolver(ZorphyNodeIr node) =>
      node.fields.any((field) => field.name == 'resolvePath');

  // ── Table assembly ────────────────────────────────────────────────

  /// Builds the resolver for [node].
  ///
  /// Nested delegation is derived only from [visible] fields. A composed field
  /// carried solely by a strict subtype is not a legal nested head here, so a
  /// pointer descending through one answers `null` — consistent with the
  /// safe-null contract and the issue's scope, but explicit for future callers.
  ///
  /// A nullable nested value (`Address?`) IS a descent head (#1755): the arm
  /// emits a null-safe inline lens (a null parent answers `null` and a write
  /// through it, or a null leaf write, is a no-op) instead of `ZorphyLens.then`,
  /// which requires the outer value type to equal the child's source type
  /// exactly and so cannot compose a nullable intermediate.
  Method _buildResolvePath(ZorphyNodeIr node) {
    final className = node.cleanName;
    final visible = _fields._visibleFields(node);
    final subtypeOnly = _fields._subtypeOnlyFields(node);
    final nested = visible.entries
        .where(
          (entry) =>
              !entry.value.type.endsWith('?') &&
              _fields._nestedTarget(entry.value.type) != null,
        )
        .toList();
    final nullableNested = visible.entries
        .where(
          (entry) =>
              entry.value.type.endsWith('?') &&
              _fields._nestedTarget(entry.value.type) != null,
        )
        .toList();
    final constNames = _constNames(
      className,
      visible.keys.toSet(),
      visible,
      subtypeOnly,
    );

    return Method((m) {
      m.name = 'resolvePath';
      m.static = true;
      m.returns = referType('ZorphyLens<$className, Object?>?');
      m.requiredParameters.add(
        Parameter((p) {
          p.name = 'pointer';
          p.type = refer('String');
        }),
      );
      m.docs.add(
        '/// Resolves a JSON Pointer into a [ZorphyLens] over [$className].',
      );
      m.docs.add('///');
      m.docs.add(
        '/// One switch step per segment, so a pointer costs O(depth)',
      );
      m.docs.add('/// — no regex, no mirrors, no reflective lookup.');
      m.docs.add('///');
      m.docs.add('/// A pointer this node does not carry answers `null`.');
      m.body = Code(
        _body(
          className,
          visible,
          subtypeOnly,
          nested,
          nullableNested,
          constNames,
        ),
      );
    });
  }

  /// The field-name -> pointer-constant-name map for the node's visible and
  /// subtype-only fields — the SAME allocation [pointerConstFields] declares
  /// (member names = the visible payload, field names = visible + subtype-only),
  /// so the resolver references the declared name even when a payload member
  /// forces a `_`-prefixed spelling (review finding on #803).
  Map<String, String> _constNames(
    String className,
    Set<String> memberNames,
    Map<String, _Field> visible,
    Map<String, _Field> subtypeOnly,
  ) {
    final all = <String, _Field>{...visible, ...subtypeOnly};
    return allocatePointerConstNames(memberNames, all.keys, className);
  }

  /// The method body: nested delegation first (a nested pointer carries a second
  /// `/`, so it can never equal a single-segment arm), then one `switch`
  /// expression over the exact pointer.
  ///
  /// Non-nullable nested fields delegate through `ZorphyLens.then`; nullable
  /// nested fields (#1755) emit a null-safe inline lens because `then` cannot
  /// compose a nullable intermediate.
  String _body(
    String className,
    Map<String, _Field> visible,
    Map<String, _Field> subtypeOnly,
    List<MapEntry<String, _Field>> nested,
    List<MapEntry<String, _Field>> nullableNested,
    Map<String, String> constNames,
  ) {
    final lines = <String>[];

    if (nested.isNotEmpty || nullableNested.isNotEmpty) {
      lines.add("final separator = pointer.indexOf('/', 1);");
      lines.add('if (separator > 0) {');
      lines.add('final remainder = pointer.substring(separator);');
      for (final entry in nested) {
        final field = entry.value;
        final target = _fields._nestedTarget(field.type)!;
        lines.add(
          "if (pointer.startsWith("
          "${dartStringLiteral('/${_escapePointerToken(field.wireName)}/')})) {",
        );
        lines.add('final nested = $target.resolvePath(remainder);');
        lines.add('if (nested == null) return null;');
        lines.add(
          'return ZorphyLens<$className, $target>('
          'path: ${constNames[field.name]}, '
          'get: (root) => root.${field.name}, '
          // No cast: the lens generic already carries `$target`, so `value`
          // is typed for the rebuild (a cast here is `unnecessary_cast`).
          'set: (root, value) => '
          '${_rebuild(className, field.name, target, 'value', target)}, '
          ').then(nested);',
        );
        lines.add('}');
      }
      for (final entry in nullableNested) {
        final field = entry.value;
        final target = _fields._nestedTarget(field.type)!;
        lines.add(
          "if (pointer.startsWith("
          "${dartStringLiteral('/${_escapePointerToken(field.wireName)}/')})) {",
        );
        lines.add('final nested = $target.resolvePath(remainder);');
        lines.add('if (nested == null) return null;');
        // Nullable intermediate (#1755): `ZorphyLens.then` requires the outer
        // value type to equal the child's source type exactly, so the arm is a
        // null-safe inline lens — a null parent answers null and a write
        // through it (or a null leaf write) is a no-op. The path is the head
        // pointer constant joined with the child lens's remainder path; both
        // are well-formed pointers (the head has no trailing slash, the child
        // path is a non-empty remainder), so concatenation is the segment join.
        lines.add(
          'return ZorphyLens<$className, Object?>('
          'path: ${constNames[field.name]} + nested.path, '
          'get: (root) { '
          'final ${field.name} = root.${field.name}; '
          'return ${field.name} == null ? null : nested.get(${field.name}); '
          '}, '
          'set: (root, value) { '
          'final ${field.name} = root.${field.name}; '
          'if (${field.name} == null) return root; '
          'if (value == null) return root; '
          'return ${_rebuild(className, field.name, target, 'nested.set(${field.name}, value)', target, cast: false)}; '
          '}, '
          ');',
        );
        lines.add('}');
      }
      lines.add('}');
    }

    lines.add('return switch (pointer) {');
    for (final entry in visible.entries) {
      final field = entry.value;
      lines.add(
        '${constNames[field.name]} => '
        'ZorphyLens<$className, Object?>('
        'path: ${constNames[field.name]}, '
        'get: (root) => root.${field.name}, '
        'set: (root, value) => '
        '${_rebuild(className, field.name, field.type, 'value', 'Object?')}),',
      );
    }
    for (final entry in subtypeOnly.entries) {
      final field = entry.value;
      lines.add(
        '${constNames[field.name]} => '
        'ZorphyLens<$className, Object?>('
        'path: ${constNames[field.name]}, '
        'get: ${_subtypeRead(className, field)}, '
        'set: ${_subtypeWrite(className, field)}),',
      );
    }
    lines.add('_ => null,');
    lines.add('};');

    return lines.join('\n');
  }

  // ── Field classification ──────────────────────────────────────────
}
