/// Encode expressions and element encoders.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryEncode on BoundaryCodecEmitter {
  /// [source] is the expression to encode — the field itself, or a local a
  /// nullable field was promoted into by [_leafToWireBody].
  ///
  String _wireExpression(
    BoundaryField field,
    _FieldType type, {
    String? source,
    String? recursion,
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
    Set<String> known = const {},
    Set<String> wireTypes = const {},
    Set<String> typeParams = const {},
  }) {
    // An unqualified field name can be shadowed by the output `map` local in
    // `toWire` (e.g. a non-nullable field named `map`). Nullable fields arrive
    // with an explicit [source] local, so only the direct read is qualified.
    final name = source ?? 'this.${field.name}';
    final args = recursion ?? _encodeRecursionArgs();
    switch (type.shape) {
      case _Shape.typeParam:
        return _encodeTypeParameter(
          name,
          type.inner,
          args,
          encoders: encoders,
          encoderNames: encoderNames,
        );
      case _Shape.node:
        return '$name.toWire($args)';
      case _Shape.patch:
        // A patch's `toWire()` takes no recursion arguments (issue #600).
        return '$name.toWire()';
      case _Shape.list:
        // `elementShape` is resolved by `_classify` with the hierarchy's
        // known node names; re-classifying `type.inner` here would lose that
        // context and turn a `List<Child>` into a scalar list whose elements
        // are never converted through `toWire()`.
        final element = _encodeListMapElement(
          type.elementShape,
          type.inner,
          recursion: recursion,
          enumTypes: field.enumElementTypes,
          enumWireTypes: field.enumWireTypes,
          encoders: encoders,
          encoderNames: encoderNames,
          known: known,
          wireTypes: wireTypes,
          typeParams: typeParams,
        );
        return element == null ? name : '$name.map((e) => $element).toList()';
      case _Shape.map:
        final value = _encodeListMapElement(
          type.elementShape,
          type.inner,
          recursion: recursion,
          enumTypes: field.enumElementTypes,
          enumWireTypes: field.enumWireTypes,
          encoders: encoders,
          encoderNames: encoderNames,
          known: known,
          wireTypes: wireTypes,
          typeParams: typeParams,
        );
        // A JSON object only accepts String keys: `jsonEncode` THROWS on a
        // non-String key, so a `Map<int, V>` is spelled with a String key and
        // parsed back on decode (`ZorphyPatchWire.mapKey`). The spelling is
        // shared with the patch path (`ZorphyPatchWire.mapKeyOf`) so both
        // agree on every key type an enum, `Duration`, `Uri` or `DateTime`
        // included.
        final keyType = type.keyType;
        final keyNullable = keyType.endsWith('?');
        final bareKey = keyNullable
            ? keyType.substring(0, keyType.length - 1).trim()
            : keyType;
        final key = bareKey == 'String'
            ? 'key'
            : bareKey == 'dynamic'
            // `dynamic` can hold a non-String key in memory, and `jsonEncode`
            // throws on one: only a String is safe to pass through.
            ? 'key is String ? key : key.toString()'
            : field.enumElementTypes.contains(bareKey)
            ? field.enumWireTypes.contains(_stripNullable(bareKey))
                  ? (keyNullable
                        ? 'key == null ? null : key!.toWire()'
                        : 'key.toWire()')
                  : (keyNullable
                        ? 'key == null ? null : EnumName(key!).name'
                        : 'EnumName(key).name')
            : 'ZorphyPatchWire.mapKeyOf(key)';
        if (value == null && key == 'key') return name;
        return '$name.map((key, e) => MapEntry($key, ${value ?? 'e'}))';
      case _Shape.set:
        // A raw `Set` is not JSON-encodable (`JsonUnsupportedObjectError` in
        // `dart:convert` and `ZfaCanonicalJson`), so the wire form is always a
        // non-growable `List<Object?>`. A primitive/enum element has a total
        // order on its wire form, so the list is sorted: two hosts holding the
        // same set then produce the same canonical JSON digest (issue #1024).
        final element = _encodeElement(
          type.elementShape,
          type.inner,
          recursion: recursion,
          enumTypes: field.enumElementTypes,
          enumWireTypes: field.enumWireTypes,
          encoders: encoders,
          encoderNames: encoderNames,
          known: known,
          wireTypes: wireTypes,
          typeParams: typeParams,
        );
        final mapped = element == null ? name : '$name.map((e) => $element)';
        final wire = 'List<Object?>.of($mapped, growable: false)';
        final comparator = setSortComparator(
          _strip(type.inner),
          isEnum: type.elementShape == _Shape.enumValue,
        );
        // Parenthesized: a cascade binds looser than the conditional that
        // wraps a nullable field, so an unparenthesized `..sort()` would sort
        // the nullable result instead of the encoded list.
        final sorted = comparator == null
            ? wire
            : comparator.isEmpty
            ? '($wire..sort())'
            : '($wire..sort($comparator))';
        // The Set field itself is non-nullable here: a nullable Set field's null is
        // guarded by the caller (towire_body binds a local), and a nested
        // nullable Set element is handled by _encodeElement, which keeps a null
        // wire entry. Guarding on the ELEMENT nullability was wrong (#1449) and
        // emitted an unnecessary null comparison.
        return sorted;
      case _Shape.dateTime:
        return '$name.toIso8601String()';
      case _Shape.duration:
        return '$name.inMicroseconds';
      case _Shape.uint8List:
        return 'ZorphyPatchWire.base64Of($name)';
      case _Shape.uri:
        return '$name.toString()';
      case _Shape.number:
        // A `double` field already carries a double, so identity is correct.
        // A `num` field may hold an `int` that the decode side ALWAYS widens to
        // a `double` (`_boundaryDouble`); emitting it raw would silently
        // truncate on the round-trip, so encode it symmetrically with `.toDouble()`.
        return _strip(type.inner) == 'num' ? '$name.toDouble()' : name;
      case _Shape.scalar:
        return name;
      case _Shape.enumValue:
        // An enum with its own wire codec encodes through `toWire()` (issue
        // #1719), so a keyword-escaped member (`as$('as')`) writes its wire
        // `"as"`; a plain enum still encodes by identifier name. Never the
        // instance `name` member: an enhanced enum may declare its own `name`
        // field, which shadows the constant (issue #1449; #1003 on the patch
        // path).
        return field.enumWireTypes.contains(_stripNullable(type.inner))
            ? '$name.toWire()'
            : 'EnumName($name).name';
    }
  }

  /// The named arguments a nested encode forwards: the current `depth + 1`
  /// (a field, list element or map value IS one structural level) and the
  /// bound, when the emitted signature carries one.
  ///
  /// The pre-#384 call shape (no `maxDepth`) when the emitter carries no
  /// bound; the digest seam overrides this with `''` at the call site.
  String _encodeRecursionArgs() => maxDepth == null
      ? 'depth: depth + 1'
      : 'depth: depth + 1, maxDepth: maxDepth';

  /// The per-element encode expression for a `List`/`Map` value of [shape],
  /// or `null` when the element needs no conversion.
  String? _encodeElement(
    _Shape shape,
    String inner, {
    String? recursion,
    Set<String> enumTypes = const {},
    Set<String> enumWireTypes = const {},
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
    Set<String> known = const {},
    Set<String> wireTypes = const {},
    Set<String> typeParams = const {},
  }) {
    final args = recursion ?? _encodeRecursionArgs();
    switch (shape) {
      case _Shape.typeParam:
        return _encodeTypeParameter(
          'e',
          inner,
          args,
          encoders: encoders,
          encoderNames: encoderNames,
        );
      case _Shape.node:
        return 'e.toWire($args)';
      case _Shape.patch:
        return 'e.toWire()';
      case _Shape.dateTime:
        return 'e.toIso8601String()';
      case _Shape.duration:
        return 'e.inMicroseconds';
      case _Shape.uint8List:
        return 'ZorphyPatchWire.base64Of(e)';
      case _Shape.uri:
        return 'e.toString()';
      case _Shape.enumValue:
        // An enum with its own wire codec encodes through `toWire()` (issue
        // #1719); a plain enum still encodes by identifier (issue #1449: never
        // the instance `name` member, which an enhanced enum may shadow).
        return enumWireTypes.contains(_stripNullable(inner))
            ? 'e.toWire()'
            : 'EnumName(e).name';
      case _Shape.set:
        // A nested Set element still must not reach the wire as a raw Set:
        // its wire form is the same non-growable `List<Object?>` a Set field
        // uses, with the inner element converted (an enum to its name, a
        // DateTime to its ISO string, a `num` widened) so a nested set
        // round-trips and stays JSON-encodable (review findings on #1032).
        final setType = _strip(inner);
        final setNullable = setType.endsWith('?');
        final bareSet = setNullable
            ? setType.substring(0, setType.length - 1).trim()
            : setType;
        final nestedInner = bareSet.startsWith('Set<') && bareSet.endsWith('>')
            ? _strip(bareSet.substring(4, bareSet.length - 1))
            : 'Object?';
        final nullable = nestedInner.endsWith('?');
        final nestedShape = _shapeOfType(
          nestedInner,
          known: known,
          typeParams: typeParams,
          enumTypes: enumTypes,
          wireTypes: wireTypes,
        );
        final conversion = switch (nestedShape) {
          _Shape.enumValue =>
            nullable
                ? 'v == null ? null : EnumName(v).name'
                : 'EnumName(v).name',
          _Shape.dateTime =>
            nullable ? 'v?.toIso8601String()' : 'v.toIso8601String()',
          _Shape.duration =>
            nullable ? 'v?.inMicroseconds' : 'v.inMicroseconds',
          _Shape.uint8List =>
            nullable
                ? 'v == null ? null : ZorphyPatchWire.base64Of(v)'
                : 'ZorphyPatchWire.base64Of(v)',
          _Shape.uri => nullable ? 'v?.toString()' : 'v.toString()',
          _Shape.node => nullable ? 'v?.toWire($args)' : 'v.toWire($args)',
          _Shape.patch => nullable ? 'v?.toWire()' : 'v.toWire()',
          _Shape.typeParam =>
            nullable
                ? 'v == null ? null : '
                      '${_encodeTypeParameter('v', nestedInner, args, encoders: encoders, encoderNames: encoderNames)}'
                : _encodeTypeParameter(
                    'v',
                    nestedInner,
                    args,
                    encoders: encoders,
                    encoderNames: encoderNames,
                  ),
          _Shape.number => nullable ? 'v?.toDouble()' : 'v.toDouble()',
          _ => null,
        };
        final source = conversion == null ? 'e' : 'e.map((v) => $conversion)';
        final list = 'List<Object?>.of($source, growable: false)';
        return setNullable ? 'e == null ? null : $list' : list;
      case _Shape.number:
        // A `List<num>`/`Map<K, num>` element must widen like the scalar `num`
        // field (:128) and the nested Set element (:207): the decode side
        // always widens via `_boundaryDouble`, so emitting the raw element
        // truncated an int to a double on the round-trip (#1565). A `double`
        // element is already a double and a `widenNumbers: false` emitter
        // keeps the int, so neither is touched here.
        if (widenNumbers && _stripNullable(inner) == 'num') {
          return 'e.toDouble()';
        }
        return null;
      case _Shape.list:
      case _Shape.map:
      case _Shape.scalar:
        // No conversion: a nested collection or a plain scalar is already a
        // wire value. Unchanged from before the recursion guard, which used
        // the same `_ => name` fallback.
        return null;
    }
  }

  // The per-element encode expression for a `List`/`Map` element of [shape],
  /// or `null` when the element needs no conversion.
  ///
  /// A nullable NODE element (`List<Node?>` / `Map<K, Node?>`) would dereference
  /// a nullable local with no check, so it carries `e == null ? null : ...` —
  /// mirroring the nullability the `Set` path guards. The `Set` path calls
  /// [_encodeElement] directly and keeps its emission unchanged (issue #1329).
  String? _encodeListMapElement(
    _Shape shape,
    String inner, {
    String? recursion,
    Set<String> enumTypes = const {},
    Set<String> enumWireTypes = const {},
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
    Set<String> known = const {},
    Set<String> wireTypes = const {},
    Set<String> typeParams = const {},
  }) {
    final element = _encodeElement(
      shape,
      inner,
      recursion: recursion,
      enumTypes: enumTypes,
      enumWireTypes: enumWireTypes,
      encoders: encoders,
      encoderNames: encoderNames,
      known: known,
      wireTypes: wireTypes,
      typeParams: typeParams,
    );
    if (element == null) return null;
    // A nullable element (`List<Duration?>`, `Map<String, Uri?>`) must not
    // dereference null: the classifier selects the element codec from the
    // `?`-stripped type (review finding on #1468), so every dereferencing
    // conversion of a nullable element is null-guarded here and the wire value
    // stays JSON-encodable and round-trippable. A nullable Set element is
    // already guarded inside its own conversion; scalar/number carry none.
    if (inner.endsWith('?') && shape != _Shape.set) {
      return 'e == null ? null : $element';
    }
    return element;
  }
}
