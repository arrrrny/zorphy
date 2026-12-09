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

import '../emission/boundary_codec_emitter.dart';
import '../emission/emitter.dart';
import '../emission/emission_name_helpers.dart';
import '../parser/polymorphic_ir.dart';

/// The annotation package's import URI.
///
/// The emitted fragment carries no directives (it is a part-file body), so the
/// Owning library must import this for the symbols the fragment names —
/// `ZorphyIntentBase`, `ZorphyIntentDigest` — to resolve.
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
    final nodes = _intentNodes(ir);
    if (nodes.isEmpty) return '';

    final specs = <Spec>[
      for (final node in nodes) _classSpec(node),
      // The descriptor classes follow the nodes they describe: a part file is a
      // flat sequence, so declaration order is the only binding that matters,
      // and a `static const` field may name a class declared later. A node that
      // gets no descriptor FIELD gets no class either: for a type-parameterized
      // node the descriptor type cannot be named without the argument, and when
      // every candidate field name is taken the class would be dead code.
      for (final node in nodes)
        if (_hasDescriptor(node)) _descriptorClassSpec(node),
    ];

    final library = Library((b) => b.body.addAll(specs));
    return _emitter.emit(library);
  }

  /// Every `@ZorphyIntent` node reachable from a root, roots first so a leaf's
  /// `implements` clause names an already-emitted type.
  ///
  /// A [ListQueue] with a `seen` set drains in O(n) and emits each node once,
  /// so a node reachable from two roots is declared once (not twice).
  List<ZorphyNodeIr> _intentNodes(PolymorphicIr ir) {
    final seen = <String>{};
    final nodes = <ZorphyNodeIr>[];
    final queue = ListQueue<ZorphyNodeIr>.from([
      for (final root in ir.roots)
        if (root.archetype == ArchetypeKind.intent) root,
    ]);
    while (queue.isNotEmpty) {
      final node = queue.removeFirst();
      if (!seen.add(node.cleanName)) continue;
      nodes.add(node);
      queue.addAll(node.directSubTypes);
    }
    return nodes;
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
      for (final superType in node.superTypes) refer(superType.cleanName),
    ];

    return Class((c) {
      c.name = node.cleanName;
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

      final descriptorField = _descriptorField(node, payload);
      if (descriptorField != null) c.fields.add(descriptorField);

      c.constructors.add(_constructor(payload));

      c.methods.addAll([
        _fromWireMethod(node, payload),
        _intentNameGetter(node),
        _replaySafeGetter(node),
        _toWireMethod(node, payload),
        _intentDigestMethod(node, payload),
      ]);
    });
  }

  /// The `static const ZorphyIntentDescriptor<X> descriptor = _XDescriptor._();`
  /// field spliced into [node]'s generated class (#844).
  ///
  /// It is the registration seam a container reads instead of inferring an
  /// intent's identity from `runtimeType` or re-deciding its replay safety: the
  /// decision lives on the annotation and this field REPORTS it. `null` for a
  /// type-parameterized node, whose generated type cannot be named without its
  /// argument — the same limit `EntityDescriptorGenerator` applies to generic
  /// leaves.
  Field? _descriptorField(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    if (node.typeParameters.isNotEmpty) return null;
    final fieldName = _descriptorFieldName(payload);
    if (fieldName == null) return null;
    final name = node.cleanName;
    return Field((f) {
      f
        ..name = fieldName
        ..static = true
        ..modifier = FieldModifier.constant
        ..type = refer('ZorphyIntentDescriptor<$name>')
        ..assignment = Code('_${name}Descriptor._()');
    });
  }

  /// Whether [node] gets a descriptor at all: a class whose type can be named
  /// without an argument, and a free field name to register it under.
  bool _hasDescriptor(ZorphyNodeIr node) =>
      node.typeParameters.isEmpty &&
      _descriptorFieldName(_payloadFields(node)) != null;

  /// The name [node]'s descriptor registers under, or `null` when every
  /// candidate is taken.
  ///
  /// `descriptor` is the name every caller reads. A payload field already
  /// declaring it would make the generated class declare the member twice — an
  /// uncompilable class — so the registry walks the same ladder
  /// `EntityDescriptorGenerator` uses: `descriptor`, `intentDescriptor`,
  /// `$$descriptor`. A node whose payload occupies all three loses the registry
  /// (together with its descriptor class) rather than emitting an uncompilable
  /// class.
  String? _descriptorFieldName(List<ZorphyFieldIr> payload) {
    final taken = {for (final field in payload) field.name};
    for (final candidate in const [
      'descriptor',
      'intentDescriptor',
      r'$$descriptor',
    ]) {
      if (!taken.contains(candidate)) return candidate;
    }
    return null;
  }

  /// The top-level `_<Intent>Descriptor` const instance [descriptorField] closes
  /// over (#844).
  ///
  /// Every member is a DECLARED value read off the same IR the instance getters
  /// read, so `descriptor.replaySafe` and `intent.replaySafe` cannot disagree —
  /// which is the whole point of the seam: one source (the annotation), two
  /// readers (the instance, the registration site). [fromWire] delegates to the
  /// class's own generated static, so the descriptor is a seam over the decoder,
  /// never a second one.
  Class _descriptorClassSpec(ZorphyNodeIr node) {
    final name = node.cleanName;
    return Class((c) {
      c
        ..name = '_${name}Descriptor'
        ..modifier = ClassModifier.final$
        ..docs.add(
          '/// The reflection-free descriptor for [$name] (issue #844).',
        )
        ..implements.add(refer('ZorphyIntentDescriptor<$name>'));
      c.constructors.add(
        Constructor((ctor) {
          ctor
            ..name = '_'
            ..constant = true;
        }),
      );

      c.methods.addAll([
        Method((m) {
          m
            ..name = 'intentName'
            ..type = MethodType.getter
            ..returns = refer('String')
            ..body = Code(
              'return ${dartStringLiteral(node.discriminatorValue)};',
            );
        }),
        Method((m) {
          m
            ..name = 'replaySafe'
            ..type = MethodType.getter
            ..returns = refer('bool')
            ..body = Code('return ${node.replaySafe ?? false};');
        }),
        Method((m) {
          m
            ..name = 'discriminator'
            ..type = MethodType.getter
            ..returns = refer('String')
            ..body = Code(
              'return ${dartStringLiteral(node.discriminatorKey)};',
            );
        }),
        Method((m) {
          m
            ..name = 'fromWire'
            ..returns = refer('ZorphyBoundaryResult<$name>')
            ..requiredParameters.add(
              Parameter((p) {
                p
                  ..name = 'raw'
                  ..type = refer('Map<String, Object?>');
              }),
            )
            ..body = Code('return $name.fromWire(raw);');
        }),
      ]);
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

  /// `String get intentName => 'inspect_product';`
  Method _intentNameGetter(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'intentName'
        ..type = MethodType.getter
        ..returns = refer('String')
        ..body = literalString(node.discriminatorValue).code;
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
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = refer('Map<String, Object?>')
        // An intent can be an ENTITY's field (#232), so the entity encodes it
        // through this member and both signatures must carry the same recursion
        // bound (issue #384). The guard mirrors the entity codec's.
        ..optionalParameters.addAll([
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
            "'${node.discriminatorKey}': intentName"
            '${_payloadEntries(payload)}};',
          ),
        ]);
    });
  }

  /// The `toWire` payload entries after the discriminator: each field goes
  /// through the codec's shared encode seam so an enum writes its NAME (and a
  /// collection of enums maps each element to its name) instead of leaving a
  /// raw `Enum` for `jsonEncode` to choke on.
  String _payloadEntries(List<ZorphyFieldIr> payload) => payload
      .map(
        (field) =>
            ", ${dartStringLiteral(field.name)}: "
            '${_codec.wireExpression(_boundaryField(field), known: _knownNodes)}',
      )
      .join();

  /// The `intentDigest` field map body (`{...}`) — the [toWireMethod] payload
  /// minus the discriminator, with each key escaped through
  /// [dartStringLiteral] so a `$`-bearing name stays one literal (zorphy#534).
  String _digestEntries(List<ZorphyFieldIr> payload) =>
      '{${payload.map((field) => '${dartStringLiteral(field.name)}: '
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
