/// Emits the `@ZorphyIntent` surface of a [PolymorphicIr] (ISSUE-014, #189).
///
/// An intent hierarchy is the one archetype family whose payload is replayed
/// across a trust boundary, so its generated surface carries an explicit
/// `replaySafe` decision, a wire name (`intentName`), a canonical
/// `intentDigest()` that a receiver can verify a replay against, and — since
/// #232 — a validated `fromWire` decode through the shared boundary codec
/// ([BoundaryCodecEmitter] with the intent constructor and value-exact
/// number decode). This emitter produces all of it — for a standalone intent
/// and for a sealed root with abstract intermediate leaves — through
/// `package:code_builder` only: every declaration is a [Spec].
///
/// The output is a PART-FILE BODY: a sequence of class declarations with no
/// `import`/`part` directives of its own. zorphy 3.0.0's output model is shared
/// parts (`shared_part_builder.dart`, `adds_to_library: true`), and a Dart part
/// may carry no directive other than `part of`. The Owning library is therefore
/// responsible for importing the symbols the fragment names — at minimum
/// [annotationImportUrl] — exactly the way `orchestrator.dart` folds
/// `pluginImports` into the library it generates. Since #232 the fragment also
/// NAMES the shared boundary helpers (`_boundaryAs`, `_boundaryDescribe`, …)
/// from its `fromWire` decode bodies, so the Owning library must emit
/// [BoundaryCodecEmitter.helperSpecs] (or the used subset) once per library —
/// which `ArchetypeComposer` already does; a hand-rolled composition must do
/// the same. Because the fragment is directive-free it composes into that
/// library (and its `part` wrapper) as-is.
///
/// Field types are emitted verbatim from the IR (`ZorphyFieldIr.type`), so a
/// non-`dart:core` field type resolves against the Owning library's existing
/// imports — the same imports that resolve the type in the hand-written
/// `$`-prefixed declaration this class was generated from. A field type with no
/// canonical JSON form, or one named after the discriminator, is rejected at
/// GENERATION by the resolver (ZORPHY_E004/E005) rather than emitting a method
/// that compiles and then throws at replay time.
///
/// Nothing here reads or writes a `.zorphy.dart` file: the emitter is a pure
/// `PolymorphicIr -> String` function the generator composes into a part file.
library;

import 'dart:collection';

import 'package:code_builder/code_builder.dart';

import '../parser/polymorphic_ir.dart';
import 'boundary_codec_emitter.dart';
import 'emitter.dart';
import 'emission_name_helpers.dart';
import 'polymorphic_class_emitter.dart';

/// The annotation package's import URI.
///
/// The emitted fragment carries no directives (it is a part-file body), so the
/// Owning library must import this for the symbols the fragment names —
/// `ZorphyIntentBase`, `ZorphyIntentDigestible`, `ZorphyIntentDigest` — to
/// resolve.
const String annotationImportUrl =
    'package:zorphy_annotation/zorphy_annotation.dart';

/// Emits the intent surface of one resolved hierarchy.
final class IntentEmitter {
  /// The shared spec-emission pipeline, so page width and the formatter are
  /// owned in ONE place (`ZorphyEmitter`) rather than re-created per call.
  final ZorphyEmitter _emitter;

  /// The clean class names in the owning library that a payload field may
  /// reference as a nested node (issue #600): a `@ZorphyValue` DTO field then
  /// encodes/decodes through its own `toWire`/`fromWire` instead of travelling
  /// as an opaque scalar. Empty for a hand-built composition.
  final Set<String> _knownNodes;

  /// Creates an emitter that formats through [ZorphyEmitter] at [pageWidth]
  /// (the shared `defaultPageWidth` by default).
  IntentEmitter({
    int pageWidth = ZorphyEmitter.defaultPageWidth,
    Set<String> knownNodes = const {},
  }) : _emitter = ZorphyEmitter.withPageWidth(pageWidth),
       _knownNodes = knownNodes;

  /// Emits every `@ZorphyIntent` node in [ir] as one formatted source block.
  ///
  /// Returns an empty string when [ir] carries no intent hierarchy, so a
  /// caller can compose this unconditionally into a part file. The result has
  /// no directives: the Owning library supplies [annotationImportUrl] and the
  /// `part of` wrapper.
  String emitIntents(PolymorphicIr ir) {
    final specs = <Spec>[
      for (final root in ir.roots)
        if (root.archetype == ArchetypeKind.intent) ..._hierarchySpecs(root),
    ];
    if (specs.isEmpty) return '';

    // The `_<Intent>Descriptor` classes (zorphy#844) are top-level, one per
    // intent node, appended after the classes that own the `descriptor`
    // registry field that references them.
    for (final root in ir.roots) {
      if (root.archetype != ArchetypeKind.intent) continue;
      for (final node in _walk(root)) {
        final fieldName = _descriptorFieldName(node);
        if (fieldName == null) continue;
        specs.add(_descriptorClass(node));
      }
    }

    final library = Library((b) => b.body.addAll(specs));
    return _emitter.emit(library);
  }

  /// One root and its whole subtree, roots first so a leaf's `implements`
  /// clause names an already-emitted type.
  ///
  /// A [ListQueue] with a `seen` set drains in O(n) and emits each node once,
  /// so a node reachable from two roots is declared once (not twice).
  Iterable<Spec> _hierarchySpecs(ZorphyNodeIr root) sync* {
    for (final node in _walk(root)) {
      yield _classSpec(node);
    }
  }

  /// Every node of [root]'s subtree exactly once, parents before children.
  Iterable<ZorphyNodeIr> _walk(ZorphyNodeIr root) sync* {
    final seen = <String>{};
    final queue = ListQueue<ZorphyNodeIr>.from([root]);
    while (queue.isNotEmpty) {
      final node = queue.removeFirst();
      if (!seen.add(node.cleanName)) continue;
      yield node;
      queue.addAll(node.directSubTypes);
    }
  }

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

  /// The decoders map every descriptor's `fromWireWith` carries (zorphy#998):
  /// keyed by the type parameter's [Type], one plain `Object? Function(Object?)`
  /// per parameter.
  static const String _decodersType = 'Map<Type, Object? Function(Object?)>';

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

  /// `static ZorphyIntentDescriptor<Load<T>> descriptorFor<T>({required T
  /// Function(Object?) decodeT})` (zorphy#998).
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

  /// The `fromWireWith` body of a GENERIC intent leaf's descriptor.
  ///
  /// A generic leaf's generated static takes one decoder per type parameter
  /// (ZRP-009, #272): a `ZorphyBoundaryResult<T> Function(Map<String, Object?>
  /// raw, {mode, depth, maxDepth})`. The descriptor's decoders map holds plain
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

  /// The declaration and presence check of one type parameter's decoder, plus
  /// the adapter that lifts a plain `Object? Function(Object?)` into the
  /// codec-parameterized decoder the generated static expects.
  List<String> _boundDecoderLines(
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
      if (readsTag) 'final Object? tag = raw[${_literalString(key)}];',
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
      lines
        ..add('if (tag == ${_literalString(leaf.discriminatorValue)}) {')
        ..addAll(
          parameters.expand(
            (p) => _boundDecoderLines(p, nodeType, path: '/$key'),
          ),
        )
        ..add(
          // A leaf that occupies both registry names has no descriptor (and no
          // factory), so it is decoded through its own static instead.
          _descriptorFieldName(leaf) != null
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

  /// The type parameters of [node] and every node below it, in walk order,
  /// deduplicated by bare name.
  ///
  /// A descriptor routes a generic leaf, so it must name that leaf's type
  /// parameters too; the first declaration of a name wins.
  List<String> _subtreeTypeParameters(ZorphyNodeIr node) {
    final seen = <String>{};
    final parameters = <String>[];
    for (final current in _walk(node)) {
      for (final parameter in current.typeParameters) {
        if (seen.add(_bareTypeName(parameter))) parameters.add(parameter);
      }
    }
    return parameters;
  }

  /// A type parameter declaration's bare name (`T extends num` -> `T`).
  static String _bareTypeName(String declaration) {
    final separator = declaration.indexOf(' extends ');
    return (separator == -1 ? declaration : declaration.substring(0, separator))
        .trim();
  }

  /// A type parameter declaration's bound, `Object?` when it declares none.
  static String _typeParameterBound(String declaration) {
    final separator = declaration.indexOf(' extends ');
    return separator == -1
        ? 'Object?'
        : declaration.substring(separator + ' extends '.length).trim();
  }

  /// The type arguments a const registry field instantiates a generic
  /// descriptor with: each parameter's bound (a bound naming another parameter
  /// is replaced by `Object?`, since that parameter is not in scope there).
  String _registryTypeArguments(List<String> generics) {
    final names = {for (final generic in generics) _bareTypeName(generic)};
    return [
      for (final generic in generics)
        names.any(
              (name) =>
                  RegExp('\\b${RegExp.escape(name)}\\b')
                      .hasMatch(_typeParameterBound(generic)),
            )
            ? 'Object?'
            : _typeParameterBound(generic),
    ].join(', ');
  }

  /// A plain Dart string literal for [value].
  static String _literalString(String value) =>
      "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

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

  /// One generated intent class: concrete for a leaf, abstract otherwise.
  ///
  /// Instantiable-ness comes from the SUBTREE, not from the declaration's
  /// `abstract` keyword: zorphy's `$`-prefix convention means `abstract class
  /// $InspectProductIntent` is the hand-written DECLARATION, and the generated
  /// class it names (`InspectProductIntent`) is concrete unless something
  /// further implements it. A node with subtypes is therefore abstract — and a
  /// sealed root is `sealed`, so `switch (intent)` over it is exhaustive.
  Class _classSpec(ZorphyNodeIr node) {
    final payload = _payloadFields(node);
    final hasSubtypes = node.directSubTypes.isNotEmpty;
    final parents = <Reference>[
      refer('ZorphyIntentBase'),
      // The wire capability is an opt-in interface, never a member of the
      // marker: a member on ZorphyIntentBase breaks every part generated
      // before it (#1041). Every intent class emits a bounded `toWire`, so
      // the opt-in is always satisfiable.
      refer('ZorphyBoundedWireEncodable'),
      // Same rule for the digest (#1059): every intent class emits
      // `intentDigest()`, so the capability is always satisfiable, and the
      // marker stays memberless for pre-3.7.0 parts.
      refer('ZorphyIntentDigestible'),
      for (final superType in node.superTypes) refer(superType.cleanName),
    ];
    // #864: the hand-written declaration's own `implements` clause is part of
    // the intent's contract, and `superTypes` is the archetype HIERARCHY, so a
    // plain interface (`abstract class $X implements KernelContract`) was
    // silently dropped. The resolver carries those clauses on
    // [ZorphyNodeIr.declaredInterfaces]; a name the hierarchy already emits
    // (the archetype base, or a parent lowered to its clean name) is skipped so
    // the class never declares the same interface twice.
    // Both producers already answer one normalised spelling: a hierarchy parent
    // is a clean name (`ProductIntent`) and a declared interface is
    // `NamedType.toSource()`, which drops the interstitial whitespace. So the
    // emitted text is its own dedupe key and no whitespace folding is needed.
    final taken = <String>{for (final parent in parents) parent.symbol ?? ''};
    for (final declared in node.declaredInterfaces) {
      if (taken.add(declared)) parents.add(refer(declared));
    }

    // A member redeclared from an ancestor overrides that ancestor's
    // declaration; one the node introduces does not, and marking it
    // `@override` is an analyzer error. An intent class `implements` its
    // generated ancestors, so an ancestor's stored field and its computed
    // getter both count (issue #972).
    final inheritedNames = <String>{
      for (final ancestor in node.superTypes)
        for (final field in ancestor.fields) field.name,
      for (final ancestor in node.superTypes)
        for (final getter in ancestor.computedGetters) getter.name,
    };

    return Class((c) {
      c.name = node.cleanName;
      // The node's declared type parameters (bounds included) reach the
      // generated class, so an interface that names one (`Holder<T>`) resolves
      // and the boundary codec's `CleanName<T>` signatures stay valid (#864).
      for (final parameter in node.typeParameters) {
        c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
      }
      c.implements.addAll(parents);
      if (node.isSealedRoot && hasSubtypes) {
        c.sealed = true;
      } else if (hasSubtypes) {
        c.abstract = true;
      }

      for (final field in payload) {
        c.fields.add(
          Field((f) {
            f
              ..name = field.name
              ..modifier = FieldModifier.final$
              ..type = refer(_dartType(field));
          }),
        );
      }

      final descriptorFieldName = _descriptorFieldName(node);
      final descriptorGenerics = _subtreeTypeParameters(node);
      if (descriptorFieldName != null) {
        final typeArguments = _registryTypeArguments(descriptorGenerics);
        // A static field cannot name the class's type parameters, but it must
        // not erase them either (zorphy#998): its type is the intent
        // parameterized at each own parameter's bound, exactly the instantiation
        // the descriptor field below assigns.
        final ownTypeArguments = _registryTypeArguments(node.typeParameters);
        final fieldType = ownTypeArguments.isEmpty
            ? 'ZorphyIntentDescriptor<${node.cleanName}>'
            : 'ZorphyIntentDescriptor<${node.cleanName}<$ownTypeArguments>>';
        c.fields.add(
          Field((f) {
            f
              ..name = descriptorFieldName
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = refer(fieldType)
              ..assignment = Code(
                typeArguments.isEmpty
                    ? '_${node.cleanName}Descriptor._()'
                    : '_${node.cleanName}Descriptor<$typeArguments>._('
                          'const <Type, Object? Function(Object?)>{})',
              );
          }),
        );
        // A generic leaf binds its decoders once here (zorphy#998): the
        // returned descriptor carries the map, so `fromWire` can decode the
        // type parameters without the caller repeating them.
        if (descriptorGenerics.isNotEmpty) {
          c.methods.add(_descriptorFactory(node, descriptorGenerics));
        }
      }

      c.constructors.add(_constructor(payload));

      c.methods.addAll([
        _fromWireMethod(node, payload),
        _intentNameGetter(node),
        _replaySafeGetter(node),
        _toWireMethod(node, payload),
        _intentDigestMethod(node, payload),
      ]);

      // A getter the source COMPUTED (a body, not a stored field) is emitted
      // verbatim (issue #972), exactly as `PolymorphicClassEmitter` does: it
      // is the variant's documented invariant, and since an intent class
      // `implements` its ancestors it may be the only concrete implementation
      // of a member one of them declares. No parameters and no generic
      // parameters exist on a getter, so the body is the whole signature.
      for (final getter in node.computedGetters) {
        c.methods.add(
          Method((m) {
            m.type = MethodType.getter;
            m.name = getter.name;
            // A computed getter always carries a type: the resolver builds it
            // from the declaration's own return type. The `if (returnType !=
            // null)` this replaces was an equivalent mutant — an untyped getter
            // with an inferred body compiles and behaves identically, so no
            // assertion could ever observe it (AGENTS rule 14).
            m.returns = refer(_stripGeneratorPrefix(getter.returnType!));
            if (inheritedNames.contains(getter.name)) {
              m.annotations.add(refer('override'));
            }
            m.lambda = getter.bodyIsLambda;
            m.body = Code(getter.bodySource);
          }),
        );
      }
    });
  }

  /// The boundary codec every intent class decodes through (#232).
  ///
  /// Two decisions differ from the entity/value codec, both owned by the
  /// intent's replay contract:
  ///
  /// - `trustedConstructor: null` — intents construct through their plain
  ///   named-parameter constructor; they carry no `fromTrusted`.
  /// - `widenNumbers: false` — `ZorphyIntentDigest` keeps the int `2` and the
  ///   double `2.0` distinct, so a `num` field must decode value-exact or the
  ///   digest would change across `fromWire(intent.toWire())`.
  // `maxDepth: 64` matches the entity/value codec (issue #384): an intent can
  // sit in an entity's field, so the entity encodes it through THIS `toWire`
  // and both signatures must carry the same bound.
  static final BoundaryCodecEmitter _codec = const BoundaryCodecEmitter(
    trustedConstructor: null,
    widenNumbers: false,
    maxDepth: 64,
  );

  /// `static ZorphyBoundaryResult<InspectProductIntent> fromWire(Map<String, Object?> raw);`
  ///
  /// A dispatch node (a sealed root or an abstract intermediate) resolves
  /// `raw[discriminatorKey]` against the concrete leaves below it and
  /// re-types the leaf's result onto the root's contract; a leaf validates
  /// every payload field with `is` tests that record a `FieldViolation`
  /// instead of throwing, then constructs once no violation remains. A
  /// validated decode preserves the leaf's own `intentName`/`replaySafe`/
  /// `intentDigest` — those getters read the leaf's own annotation decisions,
  /// which the constructor restores exactly (#232).
  Method _fromWireMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return _codec.fromWire(node, {
      node.className: [for (final field in payload) _boundaryField(field)],
    }, additionalNodes: _knownNodes);
  }

  /// The codec-facing shape of an intent payload field. The SAME conversion
  /// feeds decode and encode so an enum field is classified identically on
  /// both sides of the wire.
  BoundaryField _boundaryField(ZorphyFieldIr field) => BoundaryField(
    name: field.name,
    type: field.emitsQuestionMark ? '${field.type}?' : field.type,
    isEnum: field.isEnum,
    enumElementTypes: field.enumElementTypes,
    wireElementTypes: field.wireElementTypes,
    wireName: field.wireName,
    ignore: field.isIgnored,
  );

  /// `InspectProductIntent({required this.productId, this.note});`
  ///
  /// A non-nullable field is `required`: an intent missing a non-null field
  /// would hash a fabricated `null` into a valid-looking digest. A NULLABLE
  /// field stays optional — `null` is itself a canonical form that
  /// `ZorphyIntentDigest` hashes as `"note":null`, so forcing `note: null` at
  /// every call site would only be noise.
  Constructor _constructor(List<ZorphyFieldIr> payload) {
    return Constructor((k) {
      for (final field in payload) {
        // A named parameter is an OPTIONAL parameter carrying `required`:
        // code_builder emits `requiredParameters` positionally whatever
        // `named` says, so a required named field lives in the optional list.
        k.optionalParameters.add(
          Parameter((p) {
            p
              ..name = field.name
              ..named = true
              ..required = !field.isNullable
              ..toThis = true;
          }),
        );
      }
    });
  }

  /// The node's declared identity name (zorphy#844): `@ZorphyIntent(name:)`, or
  /// the generated class name when the annotation sets none.
  ///
  /// The class name is the default because it is what
  /// `runtimeType.toString()` produced on the identity path before the
  /// descriptor existed, so a persisted intent name stays resolvable. It is NOT
  /// [ZorphyNodeIr.discriminatorValue]: that is the polymorphic dispatch tag,
  /// which stays snake_case whatever the class is called.
  String _intentName(ZorphyNodeIr node) => node.intentName ?? node.cleanName;

  /// `String get intentName => 'InspectProductIntent';`
  Method _intentNameGetter(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'intentName'
        ..type = MethodType.getter
        ..returns = refer('String')
        ..body = literalString(_intentName(node), raw: true).code;
    });
  }

  /// `bool get replaySafe => true;` — the node's OWN resolved decision, so a
  /// leaf that overrides the sealed root's baseline says so in its own class.
  Method _replaySafeGetter(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'replaySafe'
        ..type = MethodType.getter
        ..returns = refer('bool')
        ..body = literalBool(node.replaySafe ?? false).code;
    });
  }

  /// `Map<String, Object?> toWire() => {...};`
  ///
  /// The leaf's whole payload plus the wire name, because a receiver that only
  /// got the fields could not tell an `inspect_product` from a
  /// `delete_product` carrying the same `productId`. The discriminator is
  /// guaranteed not to collide with a payload field name by the resolver
  /// (ZORPHY_E005).
  Method _toWireMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    final typeParams = [
      for (final parameter in node.typeParameters)
        parameter.split(RegExp(r'\s+(extends|super|in)\b')).first.trim(),
    ];
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = refer('Map<String, Object?>')
        // An intent can be an ENTITY's field (#232), so the entity encodes it
        // through this member and both signatures must carry the same recursion
        // bound (issue #384). The guard mirrors the entity codec's.
        ..optionalParameters.addAll([
          // One encoder per type parameter, mirroring `fromWire<T>`'s decoder
          // (criterion 3 of #1115): a `T` payload field routes through the
          // caller's parameterized encoder instead of only the runtime guard.
          for (final parameter in typeParams)
            Parameter((p) {
              p
                ..name = 'encode$parameter'
                ..named = true
                ..type = TypeReference(
                  (t) => t
                    ..symbol =
                        'Map<String, Object?> Function($parameter value, {int depth, int maxDepth})?',
                );
            }),
          Parameter((p) {
            p
              ..name = 'depth'
              ..named = true
              ..type = refer('int')
              ..defaultTo = const Code('0');
          }),
          Parameter((p) {
            p
              ..name = 'maxDepth'
              ..named = true
              ..type = refer('int')
              ..defaultTo = const Code('64');
          }),
        ])
        ..body = Block.of([
          Code(_depthGuard),
          Code(
            'return <String, Object?>{'
            '${dartStringLiteral(node.discriminatorKey)}: '
            '${dartStringLiteral(node.discriminatorValue)}'
            '${_payloadEntries(payload, typeParams)}};',
          ),
        ]);
    });
  }

  /// The `toWire` payload entries after the discriminator: each field goes
  /// through the codec's shared encode seam so an enum writes its NAME (and a
  /// collection of enums maps each element to its name) instead of leaving a
  /// raw `Enum` for `jsonEncode` to choke on.
  String _payloadEntries(
    List<ZorphyFieldIr> payload,
    List<String> typeParams,
  ) => payload
      .where((field) => !field.isIgnored)
      .map(
        (field) =>
            ", ${dartStringLiteral(field.wireName ?? field.name)}: "
            '${_codec.wireExpression(_boundaryField(field), known: _knownNodes, typeParams: typeParams.toSet(), encoders: typeParams, encoderNames: {for (final parameter in typeParams) parameter: 'encode$parameter'})}',
      )
      .join();

  /// The `intentDigest` field map body (`{...}`) — the [toWireMethod] payload
  /// minus the discriminator, with each key escaped through
  /// [dartStringLiteral] so a `$`-bearing name stays one literal (zorphy#534).
  String _digestEntries(List<ZorphyFieldIr> payload) =>
      '{${payload.where((field) => !field.isIgnored).map((field) => '${dartStringLiteral(field.wireName ?? field.name)}: '
          '${_codec.wireExpression(_boundaryField(field), recursion: '', known: _knownNodes)}').join(', ')}}';

  /// The encode-side recursion guard, as emitted source (issue #384).
  static const String _depthGuard =
      "if (depth > maxDepth) { throw StateError('max_depth_exceeded: "
      "depth \$depth > maxDepth \$maxDepth while encoding \$intentName'); }";

  /// `String intentDigest() => ZorphyIntentDigest.compute(intentName, {...});`
  ///
  /// The field map matches [toWireMethod] minus the wire name: the digest is
  /// taken over the intent's MEANING (`ZorphyIntentDigest` folds `intentName`
  /// in itself), so the discriminator key cannot change a digest by being
  /// renamed.
  Method _intentDigestMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return Method((m) {
      m
        ..name = 'intentDigest'
        ..returns = refer('String')
        ..body = refer('ZorphyIntentDigest').property('compute').call([
          refer('intentName'),
          // The digest must match `toWire()` field-for-field (its contract
          // above). Reading the raw Enum instance throws in
          // `ZorphyIntentDigest._canonicalJson`, so enum fields go through the
          // SAME encode seam as toWire — names on both sides (issue #313).
          // The key is routed through `dartStringLiteral` (not `literalMap`,
          // which splices a `$`-bearing name raw) so the digest map matches
          // the toWire payload's escaping (zorphy#534).
          CodeExpression(Code(_digestEntries(payload))),
        ]).code;
    });
  }

  /// The whole payload of [node], nearest declaration first: the node's own
  /// fields, then each ancestor's, with the first declaration of a name
  /// winning so a redeclared field appears once.
  List<ZorphyFieldIr> _payloadFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final payload = <ZorphyFieldIr>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) payload.add(field);
      }
    }
    return payload;
  }

  /// [field]'s type as source text, with nullability where it belongs.
  ///
  /// The `$`/`$$` generator prefixes are stripped (issue #600): a payload
  /// field may name a generated `@ZorphyValue`/`@ZorphyEntity` class whose
  /// source declaration is `$`-prefixed, and the emitted field must reference
  /// the clean generated name.
  String _dartType(ZorphyFieldIr field) {
    final type = _stripGeneratorPrefix(field.type);
    return field.emitsQuestionMark ? '$type?' : type;
  }

  /// Strips the `$`/`$$` generator prefix from a type's source [text]
  /// (issue #600) wherever it introduces a generated class reference — at the
  /// start of the type or of any type argument — while leaving a `$` that is a
  /// genuine identifier character inside a name untouched (issue #606 review).
  static String _stripGeneratorPrefix(String text) {
    var result = text.replaceAllMapped(
      RegExp(r'([<,]\s*)\$+'),
      (m) => '${m.group(1)}',
    );
    while (result.startsWith(r'$')) {
      result = result.substring(1);
    }
    return result;
  }
}
