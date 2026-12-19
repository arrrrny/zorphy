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
  /// as a collection element/value: an enum is a first-class recursive kind, so
  /// a `List<Status>` element encodes as its `.name` exactly like a scalar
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
      final encoded = _encodeValue(
        args.single,
        'element',
        enumTypes,
        wireTypes: wireTypes,
      );
      // JSON has no Set: it travels as a List and the decode rebuilds it.
      return '$value$bang.map((element) => $encoded).toList()';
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

  /// The decode expression for one field's wire value.
  ///
  /// Every arm answers a `PatchValue<T>?`: `PatchValue.set(<decoded>)` on a
  /// clean read, `null` when the read recorded a violation.
  String _wireDecodeExpression(
    NameTypeClassComment field,
    String value, {
    required String nome,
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
      final element = _listElementType(declared)!;
      final read = _readValue(
        element,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: field.wireElementTypes,
      );
      return '(() { '
          'if ($value is List) { '
          'final decoded = ZorphyPatchWire.listValue<$element>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $read); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.set(decoded); '
          '} '
          'if ($value is Map) { '
          'final decoded = ZorphyPatchWire.listDelta<$element>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $read); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.delta(decoded); '
          '} '
          'violations.add(FieldViolation(path: $path, '
          "expected: 'List<Object?> or a list delta', "
          'actual: ZorphyPatchWire.describe($value))); '
          'return null; })()';
    }
    if (_carriesMapDelta(field)) {
      final args = _typeArguments(declared)!;
      final readKey = _readKeyValue(args[0], 'key', 'keyPath', enumTypes);
      final readValue = _readValue(
        args[1],
        'entry',
        'entryPath',
        enumTypes,
        wireTypes: field.wireElementTypes,
      );
      return '(() { '
          'if ($value is Map) { '
          'final decoded = ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $readKey, '
          'decodeValue: (entry, entryPath, violations) => $readValue); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.set(decoded); '
          '} '
          'if ($value is List) { '
          'final decoded = ZorphyPatchWire.mapDelta<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $readKey, '
          'decodeValue: (entry, entryPath, violations) => $readValue); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.delta(decoded); '
          '} '
          'violations.add(FieldViolation(path: $path, '
          "expected: 'Map<Object?, Object?> or a map delta', "
          'actual: ZorphyPatchWire.describe($value))); '
          'return null; })()';
    }
    final read = _readValue(
      bare,
      value,
      path,
      enumTypes,
      wireTypes: field.wireElementTypes,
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

  String _readValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes, {
    required Set<String> wireTypes,
  }) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      return '($value == null ? null : '
          '${_readValue(bare, value, path, enumTypes, wireTypes: wireTypes)})';
    }
    if (enumTypes.contains(type)) {
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations)';
    }
    final args = _typeArguments(type);
    if (args != null && type.startsWith('List<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: wireTypes,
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
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)?.toSet()';
    }
    if (args != null && type.startsWith('Map<') && args.length == 2) {
      final key = _readKeyValue(args[0], 'key', 'keyPath', enumTypes);
      final entry = _readValue(
        args[1],
        'entry',
        'entryPath',
        enumTypes,
        wireTypes: wireTypes,
      );
      return 'ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $key, '
          'decodeValue: (entry, entryPath, violations) => $entry)';
    }
    // A nested Zorphy node decodes through ITS OWN boundary codec, exactly
    // like the entity decoder: the wire carries a map, never a live instance,
    // so `as<T>` would always be a violation (zorphy#1035). A wire type
    // outside the hierarchy declares the same contract (static `fromWire`
    // returning a `ZorphyBoundaryResult`, instance `toWire`), so it routes
    // identically (zorphy#1182). The nested decode's violations are re-pathed
    // under this field's pointer.
    if (nodeTypes.contains(type) || wireTypes.contains(type)) {
      return '(() { '
          'final map = ZorphyPatchWire.asObject($value, $path, violations); '
          'return map == null '
          '? null '
          ': $type.fromWire(map).fold<$type?>('
          '(decoded) => decoded, '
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

  /// The encode expression for one `Map` key of [type].
  ///
  /// A JSON object only accepts String keys (`jsonEncode` throws otherwise), so
  /// a non-String key is spelled as a String and parsed back on decode; an
  /// enum key keeps its identifier, which `enumByName` resolves, and every
  /// other supported type shares `ZorphyPatchWire.mapKeyOf` with the boundary
  /// codec.
  String _encodeKey(String type, String value, Set<String> enumTypes) {
    final trimmed = type.trim();
    final nullable = trimmed.endsWith('?');
    final bare = nullable
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
    if (enumTypes.contains(bare)) {
      // `EnumName` is the SDK extension on `Enum`, so a nullable key (`E?`)
      // must be null-guarded before the call: `E?` is not assignable to `Enum`.
      return nullable
          ? '$value == null ? null : EnumName($value!).name'
          : 'EnumName($value).name';
    }
    if (bare == 'String') return value;
    // `dynamic` can hold a non-String key in memory, and `jsonEncode` throws
    // on one: only a String is safe to pass through unchanged.
    if (bare == 'dynamic') {
      return '$value is String ? $value : $value.toString()';
    }
    // The same wire spelling the boundary codec uses; it refuses a key type
    // with no JSON round-trip instead of corrupting every entry on decode.
    return 'ZorphyPatchWire.mapKeyOf($value)';
  }

  /// The decode expression for one `Map` key of [type].
  ///
  /// A JSON transport spells every key as a `String`, so a non-String key
  /// (`Map<int, V>`) is parsed back through `ZorphyPatchWire.mapKey` instead of
  /// being read with a bare `as<T>` that would report every entry as corrupt.
  /// An enum key keeps its name resolution; a nullable key keeps its null.
  String _readKeyValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes,
  ) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      return '($value == null ? null : '
          '${_readKeyValue(bare, value, path, enumTypes)})';
    }
    if (enumTypes.contains(type)) {
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations)';
    }
    if (type == 'String' || type == 'dynamic') {
      return 'ZorphyPatchWire.as<$type>($value, $path, violations)';
    }
    return 'ZorphyPatchWire.mapKey<$type>($value, $path, violations)';
  }
}
