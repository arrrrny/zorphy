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
import '../helpers.dart' as helpers;
import 'emission_name_helpers.dart';
import 'polymorphic_class_emitter.dart';

part 'intent_emitter/descriptor.dart';
part 'intent_emitter/decode.dart';
part 'intent_emitter/type_helpers.dart';
part 'intent_emitter/class_spec.dart';
part 'intent_emitter/class_members.dart';
part 'intent_emitter/class_members_copy_with.dart';
part 'intent_emitter/payload_helpers.dart';

/// The annotation package's import URI.
///
/// The emitted fragment carries no directives (it is a part-file body), so the
/// Owning library must import this for the symbols the fragment names —
/// `ZorphyIntentBase`, `ZorphyIntentDigestible`, `ZorphyIntentDigest` — to
/// resolve.
const String annotationImportUrl =
    'package:zorphy_annotation/zorphy_annotation.dart';

/// The boundary codec shared by every intent wire helper.
final BoundaryCodecEmitter _codec = const BoundaryCodecEmitter(
  trustedConstructor: null,
  widenNumbers: false,
  maxDepth: 64,
);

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

  /// The `resolvePath` static method per intent node (issue #1137), keyed by
  /// `className` — the same IR-native resolver every other archetype gets.
  final Map<String, Method> _resolvePaths;

  /// The `static const <Name>Lenses lenses` registry field per intent node
  /// (issue #1137), keyed by `className`.
  final Map<String, Field> _lensRegistries;

  /// The per-field JSON-Pointer constants per intent node (issue #1137),
  /// keyed by `className`; the lens registry references them.
  final Map<String, List<Field>> _pointerConsts;

  /// Creates an emitter that formats through [ZorphyEmitter] at [pageWidth]
  /// (the shared `defaultPageWidth` by default).
  IntentEmitter({
    int pageWidth = ZorphyEmitter.defaultPageWidth,
    Set<String> knownNodes = const {},
    Map<String, Method> resolvePaths = const {},
    Map<String, Field> lensRegistries = const {},
    Map<String, List<Field>> pointerConsts = const {},
  }) : _emitter = ZorphyEmitter.withPageWidth(pageWidth),
       _knownNodes = knownNodes,
       _resolvePaths = resolvePaths,
       _lensRegistries = lensRegistries,
       _pointerConsts = pointerConsts;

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

    // A concrete intent's `==` checks identity first. A payload field named
    // `identical` would shadow the top-level function inside the generated
    // class (`String get identical` is a legal field), so the check goes
    // through a private helper no field parameter can shadow — the same
    // reason the carriers route through `_zorphyCopyWithIdentical`.
    final emitsEquality = ir.roots.any(
      (root) =>
          root.archetype == ArchetypeKind.intent &&
          (root.isConcreteLeaf || root.allConcreteLeaves.isNotEmpty),
    );
    if (emitsEquality) specs.add(_identicalHelper());

    final library = Library((b) => b.body.addAll(specs));
    return _emitter.emit(library);
  }

  /// The library-private identity test the emitted `==` calls.
  ///
  /// Top-level, so no intent field or parameter can shadow it.
  Method _identicalHelper() {
    Parameter objectParam(String name) => Parameter(
      (p) => p
        ..name = name
        ..type = refer('Object?'),
    );
    return Method((m) {
      m
        ..name = '_zorphyIntentIdentical'
        ..returns = refer('bool')
        ..requiredParameters.addAll([objectParam('a'), objectParam('b')])
        ..body = const Code('return identical(a, b);');
    });
  }

  /// One root and its whole subtree, roots first so a leaf's `implements`
  /// clause names an already-emitted type.
  ///
  /// A [ListQueue] with a `seen` set drains in O(n) and emits each node once,
  /// so a node reachable from two roots is declared once (not twice).
  Iterable<Spec> _hierarchySpecs(ZorphyNodeIr root) sync* {
    for (final node in _walk(root)) {
      yield _classSpec(node);
      // A concrete intent's `copyWith` getter names its carrier pair, so the
      // pair is emitted right after the class (issue #1137, mirroring #432).
      if (node.isConcreteLeaf) {
        yield* _copyWithCarrierSpecs(node, _payloadFields(node));
      }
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
}
