// Regression tests for the review findings on arrrrny/zorphy#226 that live in
// `ArchetypeComposer` — the production wiring that composes the v3 emitters.
//
// The IR is built directly (the emitters' own golden tests do the same): the
// findings are about how the composer CLASSIFIES and FILTERS nodes before it
// hands them to an emitter, not about analyzer resolution.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String name,
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool isRoot = false,
  bool isUnion = false,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
}) {
  return ZorphyNodeIr(
    className: '\$$name',
    cleanName: name,
    archetype: archetype,
    isSealedRoot: isRoot,
    isAbstractIntermediate: superTypes.isNotEmpty && directSubTypes.isNotEmpty,
    isConcreteLeaf: directSubTypes.isEmpty,
    superTypes: superTypes,
    directSubTypes: directSubTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: name.toLowerCase(),
    fields: fields,
    typeParameters: typeParameters,
    isUnion: isUnion,
  );
}

/// A user-declared static member as the IR carries it (issue #310).
ZorphyUserMemberIr _staticMember(String name, String returnType, String body) =>
    ZorphyUserMemberIr(
      name: name,
      isFactory: false,
      returnType: returnType,
      typeParameters: const [],
      parameters: const [
        ZorphyUserParamIr(
          name: 'json',
          type: 'Map<String, dynamic>',
          isNamed: false,
          isRequired: false,
          isOptionalPositional: false,
          defaultValue: null,
        ),
      ],
      bodySource: body,
      bodyIsLambda: true,
    );

void main() {
  group('ArchetypeComposer — review findings on #226', () {
    test(
      'an intent-typed field decodes through the intent\'s own fromWire',
      () {
        final intent = _node(
          name: 'InspectIntent',
          archetype: ArchetypeKind.intent,
          isRoot: true,
          fields: const [ZorphyFieldIr(name: 'target', type: 'String')],
        );
        final order = _node(
          name: 'Order',
          isRoot: true,
          fields: const [
            ZorphyFieldIr(name: 'id', type: 'String'),
            ZorphyFieldIr(name: 'intent', type: 'InspectIntent'),
          ],
        );
        final ir = PolymorphicIr(
          nodes: {'\$Order': order, '\$InspectIntent': intent},
          roots: [order, intent],
          diagnostics: const [],
        );

        final emitted = const ArchetypeComposer().compose(ir);

        // Since #232 the intent surface carries `fromWire` (emitted by
        // IntentEmitter through the shared codec), so the entity codec MUST
        // classify an intent-typed field as a nested node: the value decodes
        // through the intent's own boundary instead of travelling as an
        // unvalidated raw wire value.
        expect(
          emitted,
          contains('static ZorphyBoundaryResult<InspectIntent> fromWire('),
          reason: 'the intent emits the decoder the field names',
        );
        expect(
          emitted,
          contains('InspectIntent.fromWire('),
          reason: 'the entity codec decodes the intent-valued field through it',
        );
      },
    );

    test('a generic standalone entity emits no unbound patch', () {
      final box = _node(
        name: 'Box',
        isRoot: true,
        typeParameters: const ['T'],
        fields: const [
          ZorphyFieldIr(name: 'id', type: 'String'),
          ZorphyFieldIr(name: 'value', type: 'T'),
        ],
      );
      final ir = PolymorphicIr(
        nodes: {'\$Box': box},
        roots: [box],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      // MockFixtureEmitter fails closed on generic nodes (no samplePatch is
      // emitted), so no patch may be emitted either — `BoxPatch` would name
      // `T` and `ZorphyPatch<Box>` without a type argument.
      expect(
        emitted,
        isNot(contains('BoxPatch')),
        reason: 'a generic entity has no compilable patch surface',
      );
    });

    test('a generic union DISPATCH root emits its class surface and a '
        'codec-parameterized dispatch codec, but no patch or mock', () {
      final box = _node(
        name: 'Box',
        archetype: ArchetypeKind.value,
        isRoot: true,
        isUnion: true,
        typeParameters: const ['T'],
        fields: const [
          ZorphyFieldIr(name: 'id', type: 'String'),
          ZorphyFieldIr(name: 'value', type: 'T'),
        ],
      );
      final leaf = _node(
        name: 'Filled',
        archetype: ArchetypeKind.value,
        isUnion: true,
        typeParameters: const ['T'],
        superTypes: [box],
        fields: const [ZorphyFieldIr(name: 'extra', type: 'T')],
      );
      final wiredBox = box.copyWith(
        directSubTypes: [leaf],
        isConcreteLeaf: false,
      );
      final ir = PolymorphicIr(
        nodes: {'\$Box': wiredBox, '\$Filled': leaf},
        roots: [wiredBox],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      // Issue #231: the generic root is no longer pruned — the class
      // emitter declares the type parameter, so the surface compiles.
      expect(emitted, contains('sealed class Box<T>'));
      expect(emitted, contains('final class Filled<T> extends Box<T>'));
      // The generic DISPATCH root DOES have a wire surface. This expectation
      // used to assert the opposite — "a dispatch `fromWire` would have to
      // forward the decoders to a leaf's own re-declared static, which the IR
      // cannot express" — but #1060 made the IR express exactly that: the
      // root re-declares its type parameters and forwards the decoder to the
      // leaves below it, the same shape `_walkCodec` has always emitted for a
      // generic CONCRETE LEAF (#272). The claim is not a reading of the
      // emitter's source: `wire_capability_matrix_test.dart`'s
      // "a generic union root dispatches fromWire<T>/toWire to its leaves"
      // row compiles and RUNS this exact output (`generic union` coverage),
      // which is what the wire-capability matrix rule requires of a behavior
      // before it may land. So the guard is obsolete, not the emitter.
      expect(
        emitted,
        contains('static ZorphyBoundaryResult<Box<T>> fromWire<T>('),
        reason: 'the generic dispatch root decodes through a bounded codec',
      );
      expect(
        emitted,
        contains('Filled.fromWire<T>('),
        reason: 'the root forwards its decoder to the leaf it routes to',
      );
      // The patch and mock surfaces stay fail-closed: neither can name `T`
      // without a type argument, so a generic node still gets neither.
      expect(emitted, isNot(contains('BoxPatch')));
      expect(emitted, isNot(contains('BoxMockData')));
    });

    test('a generic dispatch child under a non-generic root still satisfies '
        'toWire on its concrete leaves', () {
      final node = _node(
        name: 'Node',
        isRoot: true,
        fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
      );
      final box = _node(
        name: 'Box',
        typeParameters: const ['T'],
        fields: const [ZorphyFieldIr(name: 'value', type: 'T')],
        superTypes: [node],
      );
      final filled = _node(
        name: 'Filled',
        typeParameters: const ['T'],
        fields: const [ZorphyFieldIr(name: 'extra', type: 'T')],
        superTypes: [box],
      );
      final wiredBox = box.copyWith(
        directSubTypes: [filled],
        isConcreteLeaf: false,
      );
      final wiredNode = node.copyWith(
        directSubTypes: [wiredBox],
        isConcreteLeaf: false,
      );
      final ir = PolymorphicIr(
        nodes: {'\$Node': wiredNode, '\$Box': wiredBox, '\$Filled': filled},
        roots: [wiredNode],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      expect(emitted, contains('class Box<T> extends Node'));
      expect(emitted, contains('final class Filled<T> extends Box<T>'));
      // The pruned dispatch node declares the interface member abstractly...
      expect(
        emitted,
        contains('Map<String, Object?> toWire({'),
        reason: 'the generic dispatch node declares toWire abstractly',
      );
      // ...and its concrete leaf still gets an implementation, or the emitted
      // class is `Missing concrete implementation of
      // ZorphyBoundedWireEncodable.toWire`.
      final filledSurface = emitted.substring(
        emitted.indexOf('final class Filled<T>'),
      );
      expect(
        filledSurface,
        contains('Map<String, Object?> toWire('),
        reason:
            'the concrete leaf under a pruned generic dispatch child '
            'must still implement ZorphyBoundedWireEncodable.toWire',
      );
      // The codec is emitted for the generic dispatch subtree too (#1060):
      // both the generic dispatch child and its generic leaf re-declare `T`
      // and forward the decoder down the chain. Every generic node in the
      // hierarchy has to answer `ZorphyBoundedWireEncodable`, and a forwarded
      // decoder is what makes an unbounded `T` decodable at all — the
      // runtime proof lives in `wire_capability_matrix_test.dart`'s generic
      // union row, which executes this emitted shape.
      expect(
        emitted,
        contains('static ZorphyBoundaryResult<Box<T>> fromWire<T>('),
        reason: 'the generic dispatch child decodes through a bounded codec',
      );
      expect(
        emitted,
        contains('static ZorphyBoundaryResult<Filled<T>> fromWire<T>('),
        reason: 'the generic leaf decodes through its own bounded codec',
      );
      expect(
        emitted,
        contains('Filled.fromWire<T>('),
        reason: 'the generic child forwards its decoder to its leaf',
      );
    });

    test('a generic CONCRETE LEAF root emits a codec-parameterized wire '
        'surface (ZRP-009, #272)', () {
      final params = _node(
        name: 'CreateParams',
        archetype: ArchetypeKind.value,
        isRoot: true,
        typeParameters: const ['T'],
        fields: const [
          ZorphyFieldIr(name: 'data', type: 'T'),
          ZorphyFieldIr(name: 'idempotencyKey', type: 'String?'),
        ],
      );
      final ir = PolymorphicIr(
        nodes: {'\$CreateParams': params},
        roots: [params],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      expect(emitted, contains('class CreateParams<T>'));
      // `fromWire` re-declares the type parameter and takes a decoder;
      // `toWire` takes an encoder.
      expect(emitted, contains('static ZorphyBoundaryResult<CreateParams<T>>'));
      expect(emitted, contains('fromWire<T>('));
      expect(emitted, contains('decodeT'));
      expect(emitted, contains('encodeT'));
      // The `T` field routes through the codec parameter, not a reified cast.
      expect(
        emitted,
        matches(
          RegExp(
            r'final encoder = encodeT;\s*if \(encoder != null\)\s*return encoder\(item,\s*depth: depth \+ 1,\s*maxDepth: maxDepth\)',
          ),
        ),
      );
      // The patch and mock surfaces stay fail-closed on a generic node.
      expect(emitted, isNot(contains('CreateParamsPatch')));
      expect(emitted, isNot(contains('CreateParamsMockData')));
    });

    test('helper selection covers the intent codecs', () {
      final intent = _node(
        name: 'TagIntent',
        archetype: ArchetypeKind.intent,
        isRoot: true,
        fields: const [ZorphyFieldIr(name: 'tags', type: 'List<String>')],
      );
      final order = _node(
        name: 'Order',
        isRoot: true,
        fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
      );
      final ir = PolymorphicIr(
        nodes: {'\$Order': order, '\$TagIntent': intent},
        roots: [order, intent],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      // Since #232 the intent's `fromWire` IS an emitted codec, so the
      // helpers its field shapes call must be selected — an unreferenced
      // helper would be an `unused_element` warning, and a MISSING one would
      // not compile. The intent's `List<String>` field needs `_boundaryList`.
      expect(
        emitted,
        contains('_boundaryList'),
        reason: 'the intent codec\'s list field selects the list helper',
      );
      // A field shape NO emitted codec calls still selects nothing: the
      // entity's plain `String` field alone would not have pulled the list
      // helper in.
      expect(
        emitted,
        contains('static ZorphyBoundaryResult<TagIntent> fromWire('),
      );
    });

    test(
      'the shared apply narrows an inherited field the leaf did not redeclare',
      () {
        final root = _node(
          name: 'Node',
          isRoot: true,
          fields: const [ZorphyFieldIr(name: 'payload', type: 'Object')],
        );
        final mid = _node(
          name: 'Mid',
          fields: const [ZorphyFieldIr(name: 'payload', type: 'String')],
          superTypes: [root],
        );
        final leaf = _node(name: 'Leaf', superTypes: [mid]);
        final wiredMid = mid.copyWith(
          directSubTypes: [leaf],
          isConcreteLeaf: false,
        );
        final wiredRoot = root.copyWith(
          directSubTypes: [wiredMid],
          isConcreteLeaf: false,
        );
        final ir = PolymorphicIr(
          nodes: {'\$Node': wiredRoot, '\$Mid': wiredMid, '\$Leaf': leaf},
          roots: [wiredRoot],
          diagnostics: const [],
        );

        final emitted = const ArchetypeComposer().compose(ir);

        // `payload` is declared on the intermediate, not on the leaf. Building
        // the subtype type map from `leaf.fields` alone drops it, and the
        // shared apply writes an `Object?` into `copyWith(payload: String?)`.
        expect(
          emitted,
          contains('payload.valueOrNull as String'),
          reason: 'the nearest inherited declaration must win in the apply arm',
        );
      },
    );

    test('a generic leaf under a live root emits its class + its own codec, '
        'but the dispatch keeps no arm for it (ZRP-009, #272)', () {
      final root = _node(
        name: 'Node',
        isRoot: true,
        fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
      );
      final leaf = _node(name: 'Leaf', superTypes: [root]);
      final generic = _node(
        name: 'Box',
        typeParameters: const ['T'],
        fields: const [ZorphyFieldIr(name: 'value', type: 'T')],
        superTypes: [root],
      );
      final wiredRoot = root.copyWith(
        directSubTypes: [leaf, generic],
        isConcreteLeaf: false,
      );
      final ir = PolymorphicIr(
        nodes: {'\$Node': wiredRoot, '\$Leaf': leaf, '\$Box': generic},
        roots: [wiredRoot],
        diagnostics: const [],
      );

      final emitted = const ArchetypeComposer().compose(ir);

      // Issue #231: the generic leaf is no longer pruned from the CLASS
      // surface — a non-generic parent needs no type argument, so `Box<T>`
      // compiles as-is.
      expect(emitted, contains('Leaf'));
      expect(emitted, contains('class Box<T> extends Node'));
      // ZRP-009 (#272): a generic CONCRETE LEAF now carries its own
      // codec-parameterized wire surface — a re-declared static `fromWire<T>`
      // with a decoder, and a `toWire` with an encoder.
      expect(emitted, contains('static ZorphyBoundaryResult<Box<T>>'));
      expect(emitted, contains('fromWire<T>('));
      expect(
        emitted,
        matches(
          RegExp(
            r'final encoder = encodeT;\s*if \(encoder != null\)\s*return encoder\(item,\s*depth: depth \+ 1,\s*maxDepth: maxDepth\)',
          ),
        ),
      );
      // The non-generic dispatch root still has NO arm for the generic leaf:
      // `leavesOf` prunes a generic node, so the root cannot name a decoder
      // for it. No `case 'box':` and no `Box.fromWire(raw)` delegation. (The
      // string `'box'` still appears inside Box's OWN `toWire`, which stamps
      // its discriminator tag — that is the leaf's surface, not an arm.)
      expect(emitted, isNot(contains("case 'box':")));
      expect(emitted, isNot(contains('Box.fromWire(raw)')));
      // And the mock rotation names only leaves it actually emits seeds
      // for — a generic leaf stays out of it.
      expect(emitted, isNot(contains('BoxMockData')));
    });

    test('a field naming a pruned generic node fails generation loudly', () {
      final root = _node(
        name: 'Shelf',
        isRoot: true,
        fields: const [ZorphyFieldIr(name: 'boxes', type: 'List<Box>')],
      );
      final generic = _node(
        name: 'Box',
        isRoot: true,
        typeParameters: const ['T'],
        fields: const [ZorphyFieldIr(name: 'value', type: 'T')],
      );
      final ir = PolymorphicIr(
        nodes: {'\$Shelf': root, '\$Box': generic},
        roots: [root, generic],
        diagnostics: const [],
      );

      // With the pruned name absent from the codec's known-node set the
      // field would classify as a scalar and the raw object would reach the
      // wire silently; the composer must refuse the generation instead.
      expect(() => const ArchetypeComposer().compose(ir), throwsArgumentError);
    });

    test('a non-generic descendant of a generic node is not a codec node', () {
      final root = _node(
        name: 'Node',
        isRoot: true,
        fields: const [
          ZorphyFieldIr(name: 'id', type: 'String'),
          ZorphyFieldIr(name: 'leaf', type: 'Leaf'),
        ],
      );
      final generic = _node(
        name: 'Box',
        typeParameters: const ['T'],
        fields: const [ZorphyFieldIr(name: 'value', type: 'T')],
        superTypes: [root],
      );
      final leaf = _node(
        name: 'Leaf',
        superTypes: [generic],
        fields: const [ZorphyFieldIr(name: 'tag', type: 'String')],
      );
      final wiredRoot = root.copyWith(
        directSubTypes: [generic],
        isConcreteLeaf: false,
      );
      final ir = PolymorphicIr(
        nodes: {'\$Node': wiredRoot, '\$Box': generic, '\$Leaf': leaf},
        roots: [wiredRoot],
        diagnostics: const [],
      );

      // `Leaf` carries no type parameters of its own but hangs under the
      // generic `Box`, so no codec is emitted for it: classifying a field
      // named `Leaf` as a nested node would emit a `fromWire` that does not
      // exist. The field must refuse the generation (see the guard above).
      expect(() => const ArchetypeComposer().compose(ir), throwsArgumentError);
    });
  });

  group('ArchetypeComposer — issue #310 compat-alias collisions', () {
    // The compat aliases `fromJson`/`toJson` must not collide with a user
    // member of the same name forwarded onto a non-generic union root: two
    // statics give `duplicate_definition`, a user static `toJson` against the
    // generated instance `toJson()` gives `conflicting_static_and_instance`.
    // The author's member wins (issue #271 §3.4) and the generated alias
    // yields — for BOTH aliases — so libraries that compile today keep doing
    // so. `fromWire`/`toWire` stay reserved and are emitted as usual.
    String _unionWithJsonMembers() {
      final leaf = _node(name: 'NetworkFailure');
      final root = _node(
        name: 'AppFailure',
        isRoot: true,
        isUnion: true,
        archetype: ArchetypeKind.value,
      );
      // Return the concrete leaf from `fromJson`: the union root is sealed.
      final userRoot = root.copyWith(
        userMembers: [
          _staticMember('fromJson', 'AppFailure', 'NetworkFailure()'),
          _staticMember('toJson', 'String', "'custom'"),
        ],
      );
      final wiredLeaf = leaf.copyWith(
        superTypes: [userRoot],
        isConcreteLeaf: true,
      );
      final wiredRoot = userRoot.copyWith(
        directSubTypes: [wiredLeaf],
        isConcreteLeaf: false,
      );
      final ir = PolymorphicIr(
        nodes: {'\$AppFailure': wiredRoot, '\$NetworkFailure': wiredLeaf},
        roots: [wiredRoot],
        diagnostics: const [],
      );
      return const ArchetypeComposer().compose(ir);
    }

    test('a user fromJson/toJson wins and the generated aliases yield', () {
      final out = _unionWithJsonMembers();
      // Isolate the root class: its leaf still carries the generated aliases,
      // which is correct (it forwards no user members).
      final root = out.substring(
        out.indexOf('sealed class AppFailure'),
        out.indexOf('final class NetworkFailure'),
      );
      expect(root, contains('static AppFailure fromJson('));
      expect(root, contains('static String toJson('));
      expect(
        root,
        isNot(contains('static ZorphyBoundaryResult<AppFailure> fromJson(')),
        reason: 'the generated fromJson alias yields to the user member',
      );
      expect(
        root,
        isNot(contains('Map<String, dynamic> toJson()')),
        reason: 'the generated toJson alias yields to the user member',
      );
      // The canonical wire pair is untouched.
      expect(
        root,
        contains('static ZorphyBoundaryResult<AppFailure> fromWire('),
      );
      // The composed codec encodes under the SAME bound it decodes with
      // (issue #384), so the pair is symmetric.
      expect(
        root,
        contains(
          'Map<String, Object?> toWire({int depth = 0, int maxDepth = 64})',
        ),
      );
    });
  });
}
