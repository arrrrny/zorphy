/// Method-level helpers: the intermediate apply method and the fluent
/// per-field builders.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchMethodHelpers on PolymorphicPatchEmitter {
  /// The intermediate patch's `apply`: dispatch each concrete leaf under the
  /// intermediate to its own `copyWith`, writing only the fields this patch
  /// carries (the intermediate's payload) and leaving leaf-only fields intact.
  Method _intermediateApplyMethod(
    String intermediate,
    List<NameTypeClassComment> fields,
    List<String> leafNames,
    Map<String, Map<String, String>> leafFieldTypes,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(intermediate)
      ..requiredParameters.add(_covariantTarget(intermediate));
    m.annotations.add(refer('override'));

    if (leafNames.isEmpty) {
      // No concrete leaf to dispatch to: an empty patch is the no-op the shared
      // patch uses; a non-empty patch cannot name any leaf here, so it keeps
      // the loud failure (review finding #1391: return the empty intermediate
      // patch unchanged for foreign targets).
      m.body = Code(
        'if (isEmpty) return target;\n'
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
    } else {
      final lines = <String>['if (isEmpty) return target;'];
      for (final leafName in leafNames) {
        final leaf = _clean(leafName);
        lines.add('if (target is $leaf) {');
        lines.add('return target.copyWith(');
        for (final f in fields) {
          final narrowed = leafFieldTypes[leaf]?[f.name];
          lines.add(
            '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
          );
        }
        lines.add(');');
        lines.add('}');
      }
      lines.add(
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
      m.body = Code(lines.join('\n'));
    }
  });

  /// The fluent builder for [field]: `with<Name>(value)` returns a NEW patch
  /// with every other field carried over and this one set.
  ///
  /// The patches are immutable values, so the builder is a copy-with rather
  /// than the mutating map write the legacy `PatchBase` surface uses; the
  /// call shape a consumer writes (`patch = patch.withId('…')`) is the same.
  Method _fluentBuilder({
    required String patchName,
    required NameTypeClassComment field,
    required List<NameTypeClassComment> fields,
  }) {
    final member = _memberName(field.name);
    final capitalized =
        member.substring(0, 1).toUpperCase() + member.substring(1);
    final args = <String>[
      for (final f in fields)
        f.name == field.name
            ? '${_memberName(f.name)}: PatchValue.set(value)'
            : '${_memberName(f.name)}: this.${_memberName(f.name)}',
    ];
    return Method((m) {
      m
        ..name = 'with$capitalized'
        ..returns = referType(patchName)
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'value'
              ..type = referType(_concreteType(field.type));
          }),
        );
      m.body = Code('return $patchName(${args.join(', ')});');
    });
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
    // A nullable ENUM map key is refused (issue #1566): a JSON object cannot
    // carry a null key, so emitting `key == null ? null : EnumName(key!).name`
    // threw JsonUnsupportedObjectError on encode and dropped the entry on
    // decode. Reject the key type instead of emitting broken code. Non-nullable
    // enum keys and non-enum keys are untouched.
    if (nullable && enumTypes.contains(bare)) {
      throw StateError(
        'patch codec: map key type "$trimmed" is a nullable enum; a JSON object '
        'cannot carry a null key, so the generated patch would throw '
        'JsonUnsupportedObjectError on encode and silently drop the entry on '
        'decode. Use a non-nullable enum key or an explicit sentinel.',
      );
    }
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
  /// An enum key keeps its name resolution and threads the decode [mode] (and
  /// the field's `unknownEnumValue` fallback, only when it names that enum);
  /// a nullable key keeps its null.
  String _readKeyValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes, {
    required String mode,
    String? unknownEnumValue,
  }) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      // A nullable ENUM map key is refused (issue #1566) — same diagnostic as
      // the encode arm: a JSON object cannot carry a null key. Non-nullable
      // enum keys and non-enum keys still null-guard as before.
      if (enumTypes.contains(bare)) {
        throw StateError(
          'patch codec: map key type "$type" is a nullable enum; a JSON object '
          'cannot carry a null key, so the generated patch would throw '
          'JsonUnsupportedObjectError on encode and silently drop the entry on '
          'decode. Use a non-nullable enum key or an explicit sentinel.',
        );
      }
      return '($value == null ? null : '
          '${_readKeyValue(bare, value, path, enumTypes, mode: mode, unknownEnumValue: unknownEnumValue)})';
    }
    if (enumTypes.contains(type)) {
      final fallback = _enumFallbackFor(unknownEnumValue, type);
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations, '
          '${fallback != null ? 'unknownValue: $fallback, ' : ''}'
          'mode: $mode)';
    }
    if (type == 'String' || type == 'dynamic') {
      return 'ZorphyPatchWire.as<$type>($value, $path, violations)';
    }
    return 'ZorphyPatchWire.mapKey<$type>($value, $path, violations)';
  }

  /// The shape-discriminated decode for a delta-capable `List` field (#1001):
  /// a bare array is a whole value, an `{'ops': [...]}` map a list delta.
  String _listDeltaDecode(
    NameTypeClassComment field,
    String value,
    String path,
    String declared,
    Set<String> enumTypes, {
    required String mode,
    required String maxDepth,
    required String depth,
    String? unknownEnumValue,
  }) {
    final element = _listElementType(declared)!;
    final read = _readValue(
      element,
      'element',
      'elementPath',
      enumTypes,
      wireTypes: field.wireElementTypes,
      wireCodecs: field.wireInterfaceCodecs,
      mode: mode,
      maxDepth: maxDepth,
      depth: depth,
      unknownEnumValue: unknownEnumValue,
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

  /// The shape-discriminated decode for a delta-capable `Map` field (#1001):
  /// a map is a whole value, a bare step list a map delta.
  String _mapDeltaDecode(
    NameTypeClassComment field,
    String value,
    String path,
    String declared,
    Set<String> enumTypes, {
    required String mode,
    required String maxDepth,
    required String depth,
    String? unknownEnumValue,
  }) {
    final args = _typeArguments(declared)!;
    final readKey = _readKeyValue(
      args[0],
      'key',
      'keyPath',
      enumTypes,
      mode: mode,
      unknownEnumValue: unknownEnumValue,
    );
    final readValue = _readValue(
      args[1],
      'entry',
      'entryPath',
      enumTypes,
      wireTypes: field.wireElementTypes,
      wireCodecs: field.wireInterfaceCodecs,
      mode: mode,
      maxDepth: maxDepth,
      depth: depth,
      unknownEnumValue: unknownEnumValue,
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

  /// The shape-discriminated decode for a delta-capable `Set` field (#1462):
  /// a bare array is a whole set decoded through `setValue` with strict-mode
  /// duplicate detection (one [SetReplaceAll]), the wrapped `{'ops': [...]}`
  /// map a [SetPatchDelta] of element-level steps. Mirrors [_listDeltaDecode];
  /// the whole-value branch keeps the #1451/#1024 strict `duplicateElement`
  /// parity, and the delta branch reads through `ZorphyPatchWire.setDelta`.
  String _setDeltaDecode(
    NameTypeClassComment field,
    String value,
    String path,
    String declared,
    Set<String> enumTypes, {
    required String mode,
    required String maxDepth,
    required String depth,
    String? unknownEnumValue,
  }) {
    final element = _setElementType(declared)!;
    final read = _readValue(
      element,
      'element',
      'elementPath',
      enumTypes,
      wireTypes: field.wireElementTypes,
      wireCodecs: field.wireInterfaceCodecs,
      mode: mode,
      maxDepth: maxDepth,
      depth: depth,
      unknownEnumValue: unknownEnumValue,
    );
    return '(() { '
        'if ($value is List) { '
        'final decoded = ZorphyPatchWire.setValue<$element>('
        '$value, $path, violations, '
        'strict: $mode == ZorphyWireMode.strict, '
        'decodeElement: (element, elementPath, violations) => $read); '
        'return decoded == null '
        '? null '
        ': PatchValue<$declared>.set(decoded); '
        '} '
        'if ($value is Map) { '
        'final decoded = ZorphyPatchWire.setDelta<$element>('
        '$value, $path, violations, '
        '(element, elementPath, violations) => $read); '
        'return decoded == null '
        '? null '
        ': PatchValue<$declared>.delta(decoded); '
        '} '
        'violations.add(FieldViolation(path: $path, '
        "expected: 'Set<Object?> or a set delta', "
        'actual: ZorphyPatchWire.describe($value))); '
        'return null; })()';
  }
}
