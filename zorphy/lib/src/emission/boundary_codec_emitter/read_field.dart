/// Reading one field off the wire.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryReadField on BoundaryCodecEmitter {
  /// The constructor call a leaf decode builds its value with: through
  /// [trustedConstructor] when one is named, otherwise the plain generative
  /// constructor (`IntentEmitter`'s intent classes, #232).
  String _constructorCall(String clean, String arguments) =>
      trustedConstructor == null
      ? '$clean($arguments)'
      : '$clean.$trustedConstructor($arguments)';

  /// The statements that read one field off `raw`, bind it to a local, and
  /// record a violation instead of throwing when the shape is wrong.
  ///
  /// [pointerConsts] is the field-name -> pointer-constant map the node's class
  /// declares (see [pointerConstNames]); when it names [field] the decode
  /// references that constant, so the field's `'/field'` literal exists once in
  /// the whole generated library (review finding on arrrrny/zorphy#803).
  List<Code> _readField(
    BoundaryField field,
    Set<String> known,
    Set<String> typeParams, [
    Map<String, String>? pointerConsts,
  ]) {
    final rawVar = 'raw_${field.name}';
    final local = _local(field);
    final path =
        pointerConsts?[field.name] ?? dartStringLiteral('/${field.wireKey}');
    final out = <Code>[
      Code(
        'final Object? $rawVar = rawMap[${dartStringLiteral(field.wireKey)}];',
      ),
    ];
    final type = _classify(field, known, typeParams);
    final hasDefault = field.defaultValue != null;
    if (!field.isNullable && _isSimpleShape(type.shape) && !hasDefault) {
      // A non-nullable scalar/number/dateTime/enum field decodes in a single
      // unconditional assignment. Emit it as a `final` local with the decode
      // inlined so no analyzer version flags `prefer_final_locals` on the
      // generated source (the 3.12.0/3.13.3 SDK-compat legs resolve an
      // analyzer that does; the declare-then-assign form failed them).
      out.add(
        Code(
          'final ${field.baseType}? $local = '
          '${_simpleDecodeExpr(field, type, rawVar, path)};',
        ),
      );
      return out;
    }
    out.add(Code('${field.baseType}? $local;'));
    final decode = _decode(field, known, typeParams, rawVar, local, path);
    if (hasDefault && !field.isNullable) {
      // A present null on a non-nullable defaulted field is still invalid:
      // guard on the KEY, not the decoded value, so it runs the decoder and
      // records its violation (review finding on #1022).
      out
        ..add(
          Code(
            'if (rawMap.containsKey(${dartStringLiteral(field.wireKey)})) {',
          ),
        )
        ..addAll(decode)
        ..add(const Code('}'));
    } else if (field.isNullable) {
      // An ABSENT (or null) nullable field is legal: decode only when the raw
      // value is there, so a null never manufactures a violation. A defaulted
      // nullable field keeps its explicit null: the argument site decides the
      // default on key presence.
      out
        ..add(Code('if ($rawVar != null) {'))
        ..addAll(decode)
        ..add(const Code('}'));
    } else {
      out.addAll(decode);
    }
    return out;
  }

  /// Whether [shape] decodes in a single unconditional expression — the shapes
  /// whose non-nullable local can be emitted `final` with an inlined
  /// initializer. The collection/param/node shapes expand to multiple
  /// statements under a null guard and stay declare-then-assign.
  bool _isSimpleShape(_Shape shape) => switch (shape) {
    _Shape.dateTime ||
    _Shape.duration ||
    _Shape.uint8List ||
    _Shape.uri ||
    _Shape.number ||
    _Shape.scalar ||
    _Shape.enumValue => true,
    _Shape.typeParam ||
    _Shape.node ||
    _Shape.patch ||
    _Shape.list ||
    _Shape.map ||
    _Shape.set => false,
  };
}
