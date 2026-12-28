part of '../intent_emitter.dart';

extension _IntentDecode on IntentEmitter {
  /// The `fromWireWith` body of a GENERIC intent leaf's descriptor.
  ///
  /// A generic leaf's generated static takes one decoder per type parameter
  /// (ZRP-009, #272): a `ZorphyBoundaryResult<T> Function(Map<String, Object?>`
  /// `raw, {mode, depth, maxDepth})`. The descriptor's decoders map holds plain
  /// `Object? Function(Object?)` decoders, so each one is checked for presence
  /// (a missing one is a [BoundaryErr] naming the parameter, never a throw) and
  /// adapted to the codec's contract before the static is called.
  String _genericLeafDecodeBody(ZorphyNodeIr node, String nodeType) {
    final name = node.cleanName;
    final parameters = [
      for (final parameter in node.typeParameters) _bareTypeName(parameter),
    ];
    final lines = <String>[];
    for (final parameter in parameters) {
      lines.addAll(_boundDecoderLines(parameter, nodeType, path: '/'));
    }
    lines.add(
      'return $name.fromWire<${parameters.join(', ')}>('
      'raw, ${parameters.map((p) => 'bound$p').join(', ')});',
    );
    return lines.join('\n');
  }

  /// The presence check of one type parameter's decoder, without the
  /// `bound$parameter` boundary helper: the adapter that lifts a plain
  /// `Object? Function(Object?)` into the codec-parameterized decoder the
  /// generated static expects is emitted by [_boundDecoderLines] only where
  /// that static is actually called with it (issue #1397 — declaring the
  /// helper on a path that passes the plain decoder inline left an unused
  /// `bound$parameter` in the generated part, failing
  /// `dart analyze --fatal-infos` with `unused_element`).
  List<String> _decoderPresenceLines(
    String parameter,
    String targetType, {
    required String path,
  }) => [
    'final decode$parameter = decoders[$parameter];',
    'if (decode$parameter == null) {',
    '  return BoundaryErr<$targetType>(',
    "    targetType: '$parameter',",
    '    violations: <FieldViolation>[',
    "      FieldViolation(path: '$path', expected: 'a decoder for "
        "$parameter', actual: 'none'),",
    '    ],',
    '  );',
    '}',
  ];

  /// The declaration and presence check of one type parameter's decoder, plus
  /// the adapter that lifts a plain `Object? Function(Object?)` into the
  /// codec-parameterized decoder the generated static expects.
  List<String> _boundDecoderLines(
    String parameter,
    String targetType, {
    required String path,
  }) => [
    ..._decoderPresenceLines(parameter, targetType, path: path),
    'ZorphyBoundaryResult<$parameter> bound$parameter(',
    '  Map<String, Object?> wire, {',
    '  ZorphyWireMode mode = ZorphyWireMode.tolerant,',
    '  int depth = 0,',
    '  int maxDepth = 64,',
    '}) {',
    '  try {',
    '    final value = decode$parameter(wire);',
    '    if (value is $parameter) return BoundaryOk<$parameter>(value);',
    '    return BoundaryErr<$parameter>(',
    "      targetType: '$parameter',",
    '      violations: <FieldViolation>[',
    "        FieldViolation(path: '/', expected: '$parameter', "
        'actual: _boundaryDescribe(value)),',
    '      ],',
    '    );',
    '  } on Object catch (error) {',
    '    return BoundaryErr<$parameter>(',
    "      targetType: '$parameter',",
    '      violations: <FieldViolation>[',
    "        FieldViolation(path: '/', expected: '$parameter', "
        'actual: _boundaryDescribe(error)),',
    '      ],',
    '    );',
    '  }',
    '}',
  ];

  /// The `fromWireWith` body of a dispatch node (a sealed root or an abstract
  /// intermediate).
  ///
  /// The generated static dispatch prunes every generic leaf
  /// ([BoundaryCodecEmitter.leavesOf]), so a generic leaf is reached here
  /// instead: the discriminator selects it and each of its type parameters is
  /// bound from the decoders map (the factory generated on the leaf is what
  /// knows the parameter names). A non-generic node then falls back to its
  /// static
  /// dispatch for every other leaf; a generic dispatch node has no static
  /// dispatch at all, so it answers the error directly.
  String _dispatchDecodeBody(ZorphyNodeIr node, String nodeType) {
    final name = node.cleanName;
    final key = node.discriminatorKey;
    // The tag is read only where it routes a generic leaf or reports the
    // expected tags on a generic dispatch node. Declaring it unconditionally
    // left an unused local in every plain dispatch descriptor, failing
    // `dart analyze --fatal-infos` on the generated part (#1093).
    final genericLeaves = [
      for (final leaf in _walk(node))
        if (leaf.isConcreteLeaf && leaf.typeParameters.isNotEmpty) leaf,
    ];
    final readsTag = node.typeParameters.isNotEmpty || genericLeaves.isNotEmpty;
    final lines = <String>[
      if (readsTag) 'final Object? tag = raw[${dartStringLiteral(key)}];',
    ];
    if (node.typeParameters.isNotEmpty) {
      // A generic dispatch node's static `fromWire` is fail-closed (it cannot
      // forward decoders to a leaf) and its result type is the raw class, so
      // it cannot be returned as `ZorphyBoundaryResult<$nodeType>`.
      lines.add(
        'return BoundaryErr<$nodeType>('
        "targetType: '$name',"
        ' violations: <FieldViolation>[FieldViolation('
        "path: '/$key', expected: 'String (one of: ${_dispatchTags(node)})',"
        ' actual: _boundaryDescribe(tag))]);',
      );
      return lines.join('\n');
    }
    for (final leaf in genericLeaves) {
      final parameters = [
        for (final parameter in leaf.typeParameters) _bareTypeName(parameter),
      ];
      final hasDescriptor = _descriptorFieldName(leaf) != null;
      lines
        ..add('if (tag == ${dartStringLiteral(leaf.discriminatorValue)}) {')
        ..addAll(
          parameters.expand(
            // A descriptor leaf is decoded through its own `descriptorFor`,
            // which binds the plain decoders inline — so only the presence
            // check is emitted there. The `bound$parameter` helper is owed
            // only by the static-fromWire branch that consumes it; declaring
            // it on the descriptorFor path left an unused helper in the
            // generated part (issue #1397).
            (p) => hasDescriptor
                ? _decoderPresenceLines(p, nodeType, path: '/$key')
                : _boundDecoderLines(p, nodeType, path: '/$key'),
          ),
        )
        ..add(
          // A leaf that occupies both registry names has no descriptor (and no
          // factory), so it is decoded through its own static instead.
          hasDescriptor
              ? '  return ${leaf.cleanName}.descriptorFor<'
                    '${parameters.join(', ')}>('
                    '${parameters.map((p) => 'decode$p: (wire) => decode$p(wire) as $p').join(', ')}).'
                    'fromWire(raw).fold<ZorphyBoundaryResult<$nodeType>>('
              : '  return ${leaf.cleanName}.fromWire<'
                    '${parameters.join(', ')}>('
                    'raw, ${parameters.map((p) => 'bound$p').join(', ')}).'
                    'fold<ZorphyBoundaryResult<$nodeType>>(',
        )
        ..add('    (value) => BoundaryOk<$nodeType>(value),')
        ..add(
          '    (error) => BoundaryErr<$nodeType>('
          'targetType: error.targetType, violations: error.violations),',
        )
        ..add('  );')
        ..add('}');
    }
    lines.add('return $name.fromWire(raw);');
    return lines.join('\n');
  }

  /// Every discriminator tag a dispatch node can receive, for the error text.
  String _dispatchTags(ZorphyNodeIr node) => [
    for (final leaf in _walk(node))
      if (leaf.isConcreteLeaf) leaf.discriminatorValue,
  ].join(', ');
}
