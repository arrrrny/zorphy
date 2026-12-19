part of '../intent_emitter.dart';

/// The decoders map every descriptor's `fromWireWith` carries (zorphy#998).
const String _decodersType = 'Map<Type, Object? Function(Object?)>';

extension _IntentDescriptor on IntentEmitter {
  /// The name the `descriptor` registry field takes on [node], or `null` when
  /// the node's own payload already declares both candidates.
  ///
  /// A static and an instance member cannot share a name, so a payload field
  /// called `descriptor` pushes the registry to `intentDescriptor`; a node
  /// occupying every candidate gets no descriptor rather than an uncompilable
  /// class (the `EntityDescriptorGenerator` rule).
  String? _descriptorFieldName(ZorphyNodeIr node) {
    final fieldNames = {
      for (final field in _payloadFields(node)) field.name,
      // A computed getter is an instance member of the class (issue #972), so
      // the static descriptor field may not take its name.
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters) getter.name,
    };
    if (!fieldNames.contains('descriptor')) return 'descriptor';
    if (!fieldNames.contains('intentDescriptor')) return 'intentDescriptor';
    return null;
  }

  /// The top-level `_<Intent>Descriptor` class behind [node]'s registry field
  /// (zorphy#844).
  ///
  /// It reads the three decisions straight off the IR — the declared name, the
  /// resolved replay-safety and the hierarchy's discriminator key — and decodes
  /// through the node's own generated static, so the descriptor and the class
  /// it describes cannot disagree. Reflection-free and `const`, so a generic
  /// consumer can hold one under AOT.
  ///
  /// A descriptor over a generic leaf (or over a subtree that contains one) is
  /// itself generic over those type parameters (zorphy#998): its decoders map
  /// is keyed by each parameter's [Type], which is the only handle a
  /// `fromWireWith` call has on a type parameter. A leaf binds them once in
  /// `descriptorFor<T>(decodeT: ...)`; a dispatch node uses them to route a
  /// generic leaf by its discriminator.
  Class _descriptorClass(ZorphyNodeIr node) {
    final name = node.cleanName;
    final generics = _subtreeTypeParameters(node);
    final ownNames = [
      for (final parameter in node.typeParameters) _bareTypeName(parameter),
    ];
    final nodeType = ownNames.isEmpty ? name : '$name<${ownNames.join(', ')}>';
    final generic = generics.isNotEmpty;
    return Class((c) {
      c
        ..name = '_${name}Descriptor'
        ..implements.add(refer('ZorphyIntentDescriptor<$nodeType>'));
      if (generic) {
        for (final parameter in generics) {
          c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
        }
      }
      c.constructors.add(
        Constructor((k) {
          k
            ..name = '_'
            ..constant = true;
          if (generic) {
            k.requiredParameters.add(
              Parameter((p) {
                p
                  ..name = '_decoders'
                  ..toThis = true
                  ..type = refer(_decodersType);
              }),
            );
          }
        }),
      );
      if (generic) {
        c.fields.add(
          Field((f) {
            f
              ..name = '_decoders'
              ..modifier = FieldModifier.final$
              ..type = refer(_decodersType);
          }),
        );
      }
      c.methods.addAll([
        _descriptorGetter(
          name: 'intentName',
          returns: 'String',
          // `raw: true`: a plain literal only escapes quotes and newlines, so a
          // name carrying `$` or `\` would interpolate or lose characters.
          body: literalString(_intentName(node), raw: true).code,
        ),
        _descriptorGetter(
          name: 'replaySafe',
          returns: 'bool',
          body: literalBool(node.replaySafe ?? false).code,
        ),
        _descriptorGetter(
          name: 'discriminator',
          returns: 'String',
          body: literalString(node.discriminatorKey, raw: true).code,
        ),
        Method((m) {
          m
            ..name = 'fromWire'
            ..returns = refer('ZorphyBoundaryResult<$nodeType>')
            ..requiredParameters.add(_rawParameter())
            ..body = Code(
              generic
                  ? 'return fromWireWith(raw, _decoders);'
                  : 'return fromWireWith(raw, '
                        'const <Type, Object? Function(Object?)>{});',
            );
        }),
        Method((m) {
          m
            ..name = 'fromWireWith'
            ..returns = refer('ZorphyBoundaryResult<$nodeType>')
            ..requiredParameters.addAll([
              _rawParameter(),
              Parameter((p) {
                p
                  ..name = 'decoders'
                  ..type = refer(_decodersType);
              }),
            ]);
          if (node.isConcreteLeaf) {
            m.body = Code(
              ownNames.isEmpty
                  ? 'return $name.fromWire(raw);'
                  : _genericLeafDecodeBody(node, nodeType),
            );
          } else {
            m.body = Code(_dispatchDecodeBody(node, nodeType));
          }
        }),
      ]);
    });
  }

  /// The `raw` parameter every decode entry point carries.
  Parameter _rawParameter() => Parameter((p) {
    p
      ..name = 'raw'
      ..type = refer('Map<String, Object?>');
  });

  /// `static ZorphyIntentDescriptor<Load<T>> descriptorFor<T>({required T`
  /// `Function(Object?) decodeT})` (zorphy#998).
  ///
  /// The factory binds the decoders ONCE into the descriptor's map, keyed by
  /// each type parameter's [Type]. It is emitted on every node whose subtree
  /// declares a type parameter: on the generic leaf that decodes, and on a
  /// dispatch ancestor that routes to it.
  Method _descriptorFactory(ZorphyNodeIr node, List<String> generics) {
    final name = node.cleanName;
    final ownNames = [
      for (final parameter in node.typeParameters) _bareTypeName(parameter),
    ];
    final nodeType = ownNames.isEmpty ? name : '$name<${ownNames.join(', ')}>';
    final names = [for (final generic in generics) _bareTypeName(generic)];
    return Method((m) {
      m
        ..name = 'descriptorFor'
        ..static = true
        ..returns = refer('ZorphyIntentDescriptor<$nodeType>');
      for (final generic in generics) {
        m.types.add(PolymorphicClassEmitter.genericParameterSpec(generic));
      }
      for (final parameter in names) {
        m.optionalParameters.add(
          Parameter((p) {
            p
              ..name = 'decode$parameter'
              ..named = true
              ..required = true
              ..type = TypeReference(
                (t) => t..symbol = '$parameter Function(Object?)',
              );
          }),
        );
      }
      m.body = Code(
        'return _${name}Descriptor<${names.join(', ')}>._('
        '<Type, Object? Function(Object?)>{'
        '${names.map((p) => '$p: decode$p').join(', ')}});',
      );
    });
  }

  /// One expression-bodied getter of a `_<Intent>Descriptor`.
  Method _descriptorGetter({
    required String name,
    required String returns,
    required Code body,
  }) {
    return Method((m) {
      m
        ..name = name
        ..type = MethodType.getter
        ..returns = refer(returns)
        ..body = body;
    });
  }
}
