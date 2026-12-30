/// Wire stage, encode/decode expressions.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchWireStageEncode on PolymorphicPatchEmitter {
  String _wireEncodeExpression(NameTypeClassComment field, String value) {
    // The field's own enum type only describes a TOP-LEVEL enum; collection
    // elements arrive as `enumElementTypes` (issue #1002). `value` is
    // `valueOrNull`, hence always nullable, so the scalar arm keeps `?.`.
    // Name an enum by its IDENTIFIER, never the instance `name` member: an
    // enhanced enum may declare its own `name` field, which shadows the
    // `EnumName` extension for the concrete type while the decoder (an
    // `E extends Enum` type variable) resolves the extension. `EnumName`
    // explicit keeps both sides on the identifier (#1003). `$value` is a
    // getter expression, so it cannot be promoted by the null check.
    if (field.isEnum) {
      return '$value == null ? null : EnumName($value!).name';
    }
    // `value` is `valueOrNull`, so the top-level value is nullable even when
    // the field's declared type is not.
    return _encodeValue(
      _concreteType(field.type),
      value,
      field.enumElementTypes,
      wireTypes: field.wireElementTypes,
      valueNullable: true,
    );
  }

  /// The encode expression for one wire value of [type].
  ///
  /// [enumTypes] names every enum type reachable as this field's own type or
  /// as a collection element/value: an enum is a first-class recursive kind,
  /// so a `List<Status>` element encodes as its `.name` exactly like a scalar
  /// `Status` field does (issue #1002).
  ///
  /// [wireTypes] names every type reachable as this field's own type or as a
  /// collection element/value that declares the Zorphy wire contract without
  /// being a node of this patch's hierarchy: it encodes through its own
  /// `toWire()` exactly like a hierarchy node does (arrrrny/zorphy#1182).
  ///
  /// [valueNullable] says the [value] expression itself is nullable
  /// (`valueOrNull` at the top level); nested values follow only their own
  /// declared type, so a non-nullable `List<int>` element is never handed a
  /// null-aware operator the analyzer would reject
  /// (`invalid_null_aware_operator`).
  String _encodeValue(
    String type,
    String value,
    Set<String> enumTypes, {
    required Set<String> wireTypes,
    bool valueNullable = false,
  }) {
    final trimmed = type.trim();
    final typeNullable = trimmed.endsWith('?');
    final nullable = valueNullable || typeNullable;
    final bang = nullable ? '?' : '';
    final bare = typeNullable
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
    final args = _typeArguments(bare);
    if (args != null && bare.startsWith('List<') && args.length == 1) {
      final encoded = _encodeValue(
        args.single,
        'element',
        enumTypes,
        wireTypes: wireTypes,
      );
      return '$value$bang.map((element) => $encoded).toList()';
    }
    if (args != null && bare.startsWith('Set<') && args.length == 1) {
      final element = args.single;
      final encoded = _encodeValue(
        element,
        'element',
        enumTypes,
        wireTypes: wireTypes,
      );
      // JSON has no Set: it travels as a List and the decode rebuilds it. The
      // list is SORTED (issue #1451 parity with the boundary codec, #1024):
      // two hosts holding the same set then produce the same canonical wire
      // form. Primitive/enum elements have a total order on their wire form;
      // a nested node or a type parameter keeps insertion order (sorting it
      // could throw or change the value).
      final mapped = '$value$bang.map((element) => $encoded)';
      final comparator = _setSortComparator(element, enumTypes);
      if (nullable) {
        // The input may be null, so the expression must stay null-safe (it
        // yields null for a null set, like the List arm). A cascade `..sort()`
        // is not null-shortened and `List<Object?>.of` takes a non-null
        // iterable, so a sortable nullable set is built in an immediately
        // invoked closure that returns null for a null input and a sorted list
        // otherwise (the local promotes after the null check); a non-sortable
        // element keeps the List arm's unsorted, null-safe chain.
        if (comparator == null) {
          return '$value$bang.map((element) => $encoded).toList()';
        }
        final sortCall = comparator.isEmpty ? '.sort()' : '.sort($comparator)';
        return '(() { final _src = $mapped; '
            'if (_src == null) return null; '
            'final _l = List<Object?>.of(_src, growable: false); _l$sortCall; '
            'return _l; })()';
      }
      // Non-nullable: the boundary codec's pattern — a non-growable
      // `List<Object?>` sorted in place. Parenthesized so the cascade binds
      // to the list, not to a nullable wrapper.
      final wire = 'List<Object?>.of($mapped, growable: false)';
      return comparator == null
          ? wire
          : comparator.isEmpty
          ? '($wire..sort())'
          : '($wire..sort($comparator))';
    }
    if (args != null && bare.startsWith('Map<') && args.length == 2) {
      final key = _encodeKey(args[0], 'key', enumTypes);
      final entry = _encodeValue(
        args[1],
        'value',
        enumTypes,
        wireTypes: wireTypes,
      );
      return '$value$bang.map((key, value) => MapEntry($key, $entry))';
    }
    if (enumTypes.contains(bare)) {
      // Same identifier-not-member rule as the scalar arm (#1003); `$value`
      // is a closure parameter here, so the null check promotes it.
      return nullable
          ? '$value == null ? null : EnumName($value).name'
          : 'EnumName($value).name';
    }
    // A nested Zorphy node travels as its own wire map, not as a live
    // instance: the patch's wire is the same transport the entity codec
    // writes, so a patch round-trips through `fromWire` (zorphy#1035). A wire
    // type outside the hierarchy travels the same way (zorphy#1182).
    if (nodeTypes.contains(bare) || wireTypes.contains(bare)) {
      return '$value$bang.toWire()';
    }
    if (bare == 'DateTime') return '$value$bang.toIso8601String()';
    // A Duration and a Uri have no JSON spelling of their own: the wire form
    // is the microsecond count and the string form, both decoded back by
    // `ZorphyPatchWire.asDuration` / `asUri` (matrix row Duration/Uri).
    if (bare == 'Duration') return '$value$bang.inMicroseconds';
    if (bare == 'Uri') return '$value$bang.toString()';
    // Uint8List travels as base64; `base64Of` accepts the nullable read a
    // nullable field's encode expression carries.
    if (bare == 'Uint8List') return 'ZorphyPatchWire.base64Of($value)';
    return value;
  }

  /// The sort comparator for a `Set` encode, mirroring the boundary codec's
  /// `_setSortComparator` (encode.dart:261): enums and the orderable
  /// primitives default-sort, `bool` needs an explicit comparator (it is not
  /// `Comparable`), and a nested node / type parameter / nullable element keeps
  /// insertion order.
  String? _setSortComparator(String element, Set<String> enumTypes) {
    // A nullable element is never sorted (parity with the boundary codec,
    // #1024): sorting it would throw on the null and the wire order would not
    // be canonical anyway, so it keeps insertion order.
    if (element.endsWith('?')) return null;
    final bare = element;
    if (enumTypes.contains(bare)) return '';
    if (bare == 'bool') {
      return '(a, b) => (a == true ? 1 : 0) - (b == true ? 1 : 0)';
    }
    return const {
          'String',
          'int',
          'double',
          'num',
          'DateTime',
          'Duration',
        }.contains(bare)
        ? ''
        : null;
  }

  /// The decode expression for one field's wire value.
  ///
  /// Every arm answers a `PatchValue<T>?`: `PatchValue.set(<decoded>)` on a
  /// clean read, `null` when the read recorded a violation.
  ///
  /// [mode]/[maxDepth]/[depth] are the generated SOURCE TOKENS for the
  /// recursion policy the `fromWire` carries (issue #384 / #1451 item 4) —
  /// they are interpolated into the emitted expression, not Dart values.
  /// [unknownEnumValue] is this field's `@ZorphyField(unknownEnumValue: …)`
  /// fallback expression, threaded to every enum element of this field.
  String _wireDecodeExpression(
    NameTypeClassComment field,
    String value, {
    required String nome,
    required String mode,
    required String maxDepth,
    required String depth,
    String? unknownEnumValue,
  }) {
    final declared = _concreteType(field.type);
    // Strip only the OUTER nullable suffix: `List<int?>` / `Map<String, int?>`
    // must keep their nullable element/value types so a valid `[null]` patch
    // decodes instead of failing the `as<int>` cast. A deliberate field clear
    // is still handled by the outer-null branch below (#215).
    final bare = declared.endsWith('?')
        ? declared.substring(0, declared.length - 1).trim()
        : declared;
    // The read path carries the envelope prefix (`$prefix/<field>`), so an
    // envelope decode reports `/ops/<field>` and a bare patch `/<field>` (#284).
    // The literal is composed here rather than through [_literal]: `$prefix`
    // must stay a REAL interpolation (the generated local), while the name
    // segment is escaped so a `$`-bearing field does not open a second one
    // (zorphy#534). `_literal` would re-escape the backslash.
    final path = "'\$prefix/${dartStringContents(_wireKey(field))}'";
    // The field's own enum type (top-level) plus every enum reachable as a
    // collection element/value (issue #1002) is what makes an enum a
    // first-class recursive wire kind on the decode path too.
    final enumTypes = <String>{
      if (field.isEnum) _concreteType(field.type).replaceAll('?', '').trim(),
      ...field.enumElementTypes,
    };
    // A delta-capable field is shape-discriminated: a list travels as a bare
    // array (whole value) or an `{'ops': [...]}` map (delta), a map as a map
    // (whole value) or a bare step list (delta). Both shapes decode through
    // the same codecs the standalone deltas use (#1001).
    if (_carriesListDelta(field)) {
      return _listDeltaDecode(
        field,
        value,
        path,
        declared,
        enumTypes,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
    }
    if (_carriesMapDelta(field)) {
      return _mapDeltaDecode(
        field,
        value,
        path,
        declared,
        enumTypes,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
    }
    if (_carriesSetDelta(field)) {
      // A set field: a bare array is a whole-set replacement, the wrapped
      // `{'ops': [...]}` map an element-level SetPatchDelta (#1462).
      return _setDeltaDecode(
        field,
        value,
        path,
        declared,
        enumTypes,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
    }
    final read = _readValue(
      bare,
      value,
      path,
      enumTypes,
      wireTypes: field.wireElementTypes,
      wireCodecs: field.wireInterfaceCodecs,
      mode: mode,
      maxDepth: maxDepth,
      depth: depth,
      unknownEnumValue: unknownEnumValue,
    );
    // A local is what promotes: `switch` over a nullable result does not
    // narrow the binder itself, and `PatchValue.set` needs the non-null value.
    // A nullable declared type with an explicit null is a CLEAR, not a failed
    // read: `nullable: true` alone cannot distinguish the two (#215).
    final local = '${nome}Decoded';
    final nullable = declared.endsWith('?');
    // Emit the branch for a nullable declaration OR a top-level `dynamic`
    // field: `dynamic` admits null, so an explicit null is a deliberate
    // set-to-null, not a failed read. Without this the null falls through to
    // the sentinel below and `_concreteFromWire` substitutes
    // `PatchValue.unchanged()`, dropping the clear (#433). A constant-false
    // `if` still type-checks its body and records dead code in analysis.
    final nullBranch = (nullable || declared == 'dynamic')
        ? 'if ($value == null) return PatchValue<$declared>.set(null); '
        : '';
    return '(() { $nullBranch'
        'final $local = $read; '
        'return $local == null '
        '? null '
        ': PatchValue<$declared>.set($local); })()';
  }
}

/// The `unknownEnumValue` fallback matching [enumType]'s COMPLETE resolved
/// enum identity, or `null` when the fallback names a different enum (or no
/// enum at all). An `unknownValue:` argument must be assignable to `E?`, so a
/// prefixed `p.E.unknown` matches only `p.E` — never a local `E` — and a
/// field-level fallback (`ValueEnum.unknown`) is only forwarded to readers of
/// its own enum, never to a `Map<KeyEnum, ValueEnum>` key reader of another
/// enum type.
String? _enumFallbackFor(String? unknownEnumValue, String enumType) {
  if (unknownEnumValue == null) return null;
  final memberDot = unknownEnumValue.lastIndexOf('.');
  if (memberDot <= 0) return null;
  final qualifier = unknownEnumValue.substring(0, memberDot).trim();
  final bareEnum = enumType.endsWith('?')
      ? enumType.substring(0, enumType.length - 1).trim()
      : enumType.trim();
  return qualifier == bareEnum ? unknownEnumValue : null;
}

extension _PolymorphicPatchWireReadStage on PolymorphicPatchEmitter {
  String _readValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes, {
    required Set<String> wireTypes,
    Map<String, String> wireCodecs = const {},
    required String mode,
    required String maxDepth,
    required String depth,
    String? unknownEnumValue,
  }) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      return '($value == null ? null : '
          '${_readValue(bare, value, path, enumTypes, wireTypes: wireTypes, wireCodecs: wireCodecs, mode: mode, maxDepth: maxDepth, depth: depth, unknownEnumValue: unknownEnumValue)})';
    }
    if (enumTypes.contains(type)) {
      // #1451: honor the field's `@ZorphyField(unknownEnumValue: …)` fallback
      // and the recursion policy, matching the boundary codec (issue #1275 /
      // #384). The fallback is only valid for its own enum type, so a
      // `Map<KeyEnum, ValueEnum>` field's fallback does not reach a key reader.
      final fallback = _enumFallbackFor(unknownEnumValue, type);
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations, '
          '${fallback != null ? 'unknownValue: $fallback, ' : ''}'
          'mode: $mode)';
    }
    final args = _typeArguments(type);
    if (args != null && type.startsWith('List<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)';
    }
    if (args != null && type.startsWith('Set<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
      // #1451: assemble with `ZorphyPatchWire.setValue` so a STRICT-mode
      // duplicate is a named `duplicateElement` violation instead of the
      // silent cardinality loss a bare `toSet()` causes (issue #1024 parity);
      // tolerant mode dedups. The element decode threads the policy + depth.
      return 'ZorphyPatchWire.setValue<${args.single}>('
          '$value, $path, violations, '
          'strict: $mode == ZorphyWireMode.strict, '
          'decodeElement: (element, elementPath, violations) => $element)';
    }
    if (args != null && type.startsWith('Map<') && args.length == 2) {
      final key = _readKeyValue(
        args[0],
        'key',
        'keyPath',
        enumTypes,
        mode: mode,
        unknownEnumValue: unknownEnumValue,
      );
      final entry = _readValue(
        args[1],
        'entry',
        'entryPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
        unknownEnumValue: unknownEnumValue,
      );
      return 'ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $key, '
          'decodeValue: (entry, entryPath, violations) => $entry)';
    }
    // A nested Zorphy node decodes through ITS OWN boundary codec, exactly
    // like the entity decoder: the wire carries a map, never a live
    // instance, so `as<T>` would always be a violation (zorphy#1035). A wire
    // type outside the hierarchy declares the same contract (static
    // `fromWire` returning a `ZorphyBoundaryResult`, instance `toWire`), so it
    // routes identically (zorphy#1182). The nested decode's violations are
    // re-pathed under this field's pointer, and the recursion policy
    // (mode/maxDepth/depth) is forwarded so a nested patch honors the same
    // bound (#1451 item 4 / #384). The field's unknownEnumValue does NOT
    // cross into a nested node (its own fields carry their own fallback).
    if (nodeTypes.contains(type) || wireTypes.contains(type)) {
      // A field type that delegates its wire contract to a directly
      // implemented interface decodes through THAT codec and casts back to
      // the field type, exactly like the boundary codec (arrrrny/zorphy#1238).
      final codec = wireCodecs[type];
      return '(() { '
          'final map = ZorphyPatchWire.asObject($value, $path, violations); '
          'return map == null '
          '? null '
          ': ${codec ?? type}.fromWire(map, mode: $mode, maxDepth: $maxDepth, depth: ($depth) + 1).fold<$type?>('
          // The interface's `fromWire` is only declared to return the
          // interface, so the cast back to the field type is tolerant: a
          // rogue implementor becomes a violation, never a `TypeError`.
          '(decoded) => ${codec == null ? 'decoded' : 'ZorphyPatchWire.as<$type>(decoded, $path, violations)'}, '
          '(error) { violations.addAll('
          'ZorphyPatchWire.prefix(error.violations, $path)); '
          'return null; }); })()';
    }
    if (type == 'DateTime') {
      return 'ZorphyPatchWire.asDateTime($value, $path, violations)';
    }
    if (type == 'Duration') {
      return 'ZorphyPatchWire.asDuration($value, $path, violations)';
    }
    if (type == 'Uri') {
      return 'ZorphyPatchWire.asUri($value, $path, violations)';
    }
    if (type == 'Uint8List') {
      return 'ZorphyPatchWire.asUint8List($value, $path, violations)';
    }
    if (type == 'double') {
      return 'ZorphyPatchWire.asDouble($value, $path, violations)';
    }
    if (type == 'num') {
      return 'ZorphyPatchWire.asNum($value, $path, violations)';
    }
    // `dynamic` admits null (e.g. a `Map<String, dynamic>` value or a
    // `List<dynamic>` element may legally be null), so the boundary read must
    // not record a violation for it — pass `nullable: true` (#433).
    if (type == 'dynamic') {
      return 'ZorphyPatchWire.as<dynamic>($value, $path, violations, '
          'nullable: true)';
    }
    return 'ZorphyPatchWire.as<$type>($value, $path, violations)';
  }
}
