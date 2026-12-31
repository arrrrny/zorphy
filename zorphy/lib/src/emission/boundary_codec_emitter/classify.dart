/// Classifying a field type into the codec shape it uses.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryClassify on BoundaryCodecEmitter {
  _FieldType _classify(
    BoundaryField field,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final base = field.baseType;
    if (base.startsWith('List<') && base.endsWith('>')) {
      final element = _strip(base.substring(5, base.length - 1));
      return _FieldType(
        _Shape.list,
        inner: element,
        // A nullable element (`List<Duration?>`) selects the codec of its bare
        // type: `_strip` keeps the trailing `?`, and classifying `Duration?`
        // as a scalar would emit a raw object in `toWire()` that
        // `intentDigest()` cannot encode (review finding on #1468). The `?`
        // stays on `inner` so the encoder null-guards the conversion.
        elementShape: _shapeOfType(
          _stripNullable(element),
          known: known,
          typeParams: typeParams,
          enumTypes: field.enumElementTypes,
          wireTypes: field.wireElementTypes,
        ),
      );
    }
    if (base.startsWith('Set<') && base.endsWith('>')) {
      final element = _strip(base.substring(4, base.length - 1));
      return _FieldType(
        _Shape.set,
        inner: element,
        elementShape: _shapeOfType(
          _stripNullable(element),
          known: known,
          typeParams: typeParams,
          enumTypes: field.enumElementTypes,
          wireTypes: field.wireElementTypes,
        ),
      );
    }
    if (base.startsWith('Map<') && base.endsWith('>')) {
      final arguments = _splitArguments(base.substring(4, base.length - 1));
      final key = arguments.length == 2 ? _strip(arguments[0]) : 'String';
      final value = arguments.length == 2 ? _strip(arguments[1]) : 'Object?';
      // A nullable ENUM map key is refused (issue #1566): a JSON object cannot
      // carry a null key, so emitting `key == null ? null : EnumName(key!).name`
      // threw JsonUnsupportedObjectError on encode and dropped the entry on
      // decode. Reject the key type with a clear diagnostic instead of emitting
      // broken code. Non-nullable enum keys and non-enum keys are untouched.
      if (key.endsWith('?')) {
        final bareKey = key.substring(0, key.length - 1).trim();
        if (field.enumElementTypes.contains(bareKey)) {
          throw StateError(
            'boundary codec: map key type "$key" is a nullable enum; a JSON '
            'object cannot carry a null key, so the generated codec would '
            'throw JsonUnsupportedObjectError on encode and silently drop the '
            'entry on decode. Use a non-nullable enum key or an explicit '
            'sentinel.',
          );
        }
      }
      return _FieldType(
        _Shape.map,
        inner: value,
        keyType: key,
        // As with lists: a nullable map VALUE selects its bare codec so the
        // wire conversion is not a scalar, while `inner` keeps the `?` for
        // the encoder's null guard (review finding on #1468).
        elementShape: _shapeOfType(
          _stripNullable(value),
          known: known,
          typeParams: typeParams,
          enumTypes: field.enumElementTypes,
          wireTypes: field.wireElementTypes,
        ),
      );
    }
    // A top-level enum field (issue #313) is its own shape: the wire carries
    // the constant's NAME, so encode writes `.name` and decode resolves by name
    // through `ZorphyPatchWire.enumByName`. `field.isEnum` is set from the IR's
    // analyzer `EnumElement` detection, so a non-enum class is never matched.
    if (field.isEnum) {
      return _FieldType(_Shape.enumValue, inner: base);
    }
    // A `ZorphyPatch<T>` field (issue #600): encode through the patch's own
    // `toWire()`, decode through the concrete `<T>Patch.fromWire`. The inner
    // is the concrete patch class name the decoder names statically.
    if (base.startsWith('ZorphyPatch<') && base.endsWith('>')) {
      final arg = _strip(
        base.substring('ZorphyPatch<'.length, base.length - 1),
      );
      return _FieldType(_Shape.patch, inner: '${arg}Patch');
    }
    return _FieldType(
      _shapeOfType(
        base,
        known: known,
        typeParams: typeParams,
        wireTypes: field.wireElementTypes,
      ),
      inner: base,
    );
  }

  _Shape _shapeOfType(
    String type, {
    Set<String>? known,
    Set<String> typeParams = const {},
    Set<String> enumTypes = const {},
    Set<String> wireTypes = const {},
  }) {
    final base = _strip(type);
    // A type parameter is checked FIRST: a bare `T`, a nullable `T?` FIELD
    // (`baseType` has already lifted its trailing `?`), and a `T` element of a
    // `List<T>` / `Map<String, T>` all route through the parameter's codec,
    // never a reified `is` test (which could not name the parameter's bound).
    // Nullable ELEMENTS (`List<T?>`, `Map<String, T?>`) are deliberately
    // outside ZRP-009's listed shapes: `_strip` keeps their trailing `?`, so
    // they fall through to `scalar` and decode via `_boundaryAs` instead of
    // the parameter's decoder. A bare `T?` field is unaffected — its `?` is
    // stripped by `baseType` before classification.
    if (typeParams.contains(base)) return _Shape.typeParam;
    // An enum ELEMENT is a distinct type from its collection field, so it is
    // named by the IR's `enumElementTypes` rather than `field.isEnum`. Without
    // this check `List<Enum>`/`Map<String, Enum>` classify as scalars and the
    // element-level `enumValue` branches below are dead code (issue #313).
    if (enumTypes.contains(base)) return _Shape.enumValue;
    if (base == 'DateTime') return _Shape.dateTime;
    if (base == 'Duration') return _Shape.duration;
    if (base == 'Uint8List') return _Shape.uint8List;
    if (base == 'Uri') return _Shape.uri;
    if (base == 'double' || (widenNumbers && base == 'num')) {
      return _Shape.number;
    }
    if (base.startsWith('List<')) return _Shape.list;
    if (base.startsWith('Map<')) return _Shape.map;
    if (base.startsWith('Set<')) return _Shape.set;
    // A nested wire type decodes through its own codec even when it is not a
    // node of this hierarchy (arrrrny/zorphy#1035). The resolver records the
    // `?`-stripped name, while `_strip` keeps `?` on collection elements
    // (`List<TaskStatus?>`), so normalize the suffix before the lookup.
    final wireBase = base.endsWith('?')
        ? base.substring(0, base.length - 1)
        : base;
    if (wireTypes.contains(wireBase)) return _Shape.node;
    if (known != null && known.contains(base)) return _Shape.node;
    // A Record or Function type has no scalar codec: encoding it would emit
    // `jsonEncode` code that crashes at run time (issue #1440). Refuse it with
    // a clear message instead of emitting the crash.
    if (_isUnencodableRecordOrFunction(base)) {
      throw StateError(
        'boundary codec: field/element type "$type" is a Record or Function '
        'type with no canonical JSON form; the boundary codec cannot encode '
        'it — use a canonical JSON type (bool, num, String, '
        'Map<String, Object?>, List<...>) or a generated codec',
      );
    }
    return _Shape.scalar;
  }

  /// Whether [type] is a Dart 3 Record (`(A, B)` / `({A a, B b})`) or a
  /// Function type (`R Function(...)`) — the type forms the scalar codec
  /// cannot JSON-encode (issue #1440).
  bool _isUnencodableRecordOrFunction(String type) {
    // A leading `$` is the archetype-name marker, not part of the type; strip it
    // before detecting the record/function shape.
    final text = _strip(type).trim().replaceFirst(r'^\$', '');
    if (_startsAsRecord(text)) return true;
    // A Function type, not a call. The return type may be parenthesized (a
    // Record or a parenthesized generic, e.g. `({int a}) Function()`), and a
    // function-type constructor may sit anywhere in the type (e.g. nested in
    // a `List<...>`) — every one is unencodable by the scalar codec. The
    // `\b` anchors the keyword so a user type like `FooFunction(` is not
    // mistaken for a Function type. (Review gap: the old anchored regex
    // excluded a leading `(` and required the Function to lead, so a
    // parenthesized return slipped through to `_Shape.scalar`.)
    return RegExp(r'\bFunction\s*\(').hasMatch(text);
  }

  /// Whether [text] is a Record type spanning the whole string: a balanced
  /// paren group to the end containing a top-level comma or a named-field
  /// brace, at angle depth 0. Tracking angle depth keeps a parenthesized
  /// generic such as `(Map<String, int>)` from being mistaken for a record.
  bool _startsAsRecord(String text) {
    if (!text.startsWith('(')) return false;
    var paren = 0;
    var angle = 0;
    var sawRecordComma = false;
    var sawNamedBrace = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '(') {
        paren++;
      } else if (char == ')') {
        paren--;
        if (paren == 0) {
          return i == text.length - 1 && (sawRecordComma || sawNamedBrace);
        }
      } else if (char == '<') {
        angle++;
      } else if (char == '>') {
        if (angle > 0) angle--;
      } else if (paren == 1 && angle == 0) {
        if (char == ',') {
          sawRecordComma = true;
        } else if (char == '{') {
          sawNamedBrace = true;
        }
      }
    }
    return false;
  }
  // ── Formatting helpers ───────────────────────────────────────────
}

/// Whether [node]'s dispatch may name [leaf] at [node]'s OWN type arguments.
///
/// A variant may declare a TIGHTER bound than the node that dispatches to it
/// (`$Narrow<T extends int>` under a `$Measure<T extends num>` root). The
/// dispatch instantiates the leaf at the node's parameters, so that arm is
/// `type_argument_not_matching_bounds` — and the matcher and morphing
/// emitters already WITHHOLD their dependent surface for exactly this shape
/// ([PolymorphicClassEmitter.typeParameterSatisfies]). The codec applies the
/// same rule to its dispatch arms instead of emitting an arm that does not
/// compile. The two directions then end differently:
///
/// - DECODE: the withheld tag falls through to the `BoundaryErr` naming the
///   tags that WOULD have been accepted.
/// - ENCODE: `_dispatchToWireBody` has no error arm — it returns the
///   runtime-type map (`{<key>: '$runtimeType'}`), the most informative map
///   a codec can produce for a value it cannot dispatch. That map does NOT
///   round-trip: the decode side has no arm for it. The #1085 round-trip
///   test pins this (`Narrow<int>` held as `Measure<num>`).
bool _canNameAt(ZorphyNodeIr node, ZorphyNodeIr leaf) {
  if (leaf.typeParameters.isEmpty) return true;
  if (node.typeParameters.length != leaf.typeParameters.length) {
    return false;
  }
  for (var i = 0; i < leaf.typeParameters.length; i++) {
    if (!PolymorphicClassEmitter.typeParameterSatisfies(
      node.typeParameters[i],
      leaf.typeParameters[i],
    )) {
      return false;
    }
  }
  return true;
}
