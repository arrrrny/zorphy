/// Emits trust-boundary wire codecs for polymorphic hierarchies
/// (ISSUE-013, #188).
///
/// A resolved [ZorphyNodeIr] names a node of a hierarchy and the wire tag it
/// answers to; the field declarations arrive beside it as
/// `Map<String, List<BoundaryField>>` keyed by the node's `$`-prefixed class
/// name, because the IR deliberately carries no field data (a field belongs to
/// the analyzer element the resolver does not expose). Emission is
/// `package:code_builder` specs only — no `StringBuffer`, no `generate*`
/// toggle, no preset.
///
/// ## What is emitted
///
/// Every node gets two members:
///
/// ```dart
/// static ZorphyBoundaryResult<OrderNotification> fromWire(Map<String, Object?> raw);
/// Map<String, Object?> toWire();
/// ```
///
/// * A **dispatch node** (a sealed root or an abstract intermediate) resolves
///   `raw[discriminatorKey]` against the tags of the concrete leaves BELOW it
///   and delegates to the matching leaf's `fromWire`. A missing or unknown tag
///   answers a `BoundaryErr` carrying one structured violation at
///   `/<discriminatorKey>` — never a thrown `UnsupportedError`.
/// * A **leaf** decodes its own fields into the trusted constructor
///   ([trustedConstructor], `fromTrusted` by default), and its `toWire`
///   injects `discriminatorKey: discriminatorValue` automatically.
///
/// ## Why the errors are collected, not thrown
///
/// Every read is an `is` test on the `Object?` the wire handed over, so a
/// corrupt payload can never reach a `TypeError` or `CastError`: a value of
/// the wrong shape becomes a `FieldViolation` and decoding continues, which is
/// what lets one `BoundaryErr` describe every bad field at once. Nested
/// objects and list elements are decoded recursively and their violations are
/// re-pathed under the parent's pointer, so a bad contract id inside the
/// second element of `children` reports `/children[1]/contractId`.
///
/// ## What this emitter does NOT do
///
/// It emits no `fromJson`/`toJson` and no `fromTrusted` body: class shape and
/// the trusted constructor are ISSUE-003 (#178)'s `PolymorphicClassEmitter`.
/// The v3 archetype surface has exactly one wire entry point per direction, so
/// nothing legacy is emitted for it — the retirement of the v2 `@Zorphy`
/// JSON surface is the v3 migration's job (#194), not a growth here.
///
/// The generated library must import
/// `package:zorphy_annotation/zorphy_annotation.dart` (that is where
/// `ZorphyBoundaryResult`, `BoundaryOk`, `BoundaryErr` and `FieldViolation`
/// live) and [helperSpecs] must be emitted ONCE per library.
library;

import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';
import 'wire_emission_helpers.dart';
import '../utils/string_utils.dart';
import 'polymorphic_class_emitter.dart';
import 'construct_mode.dart';
import 'wire_kind.dart';

part 'boundary_codec_emitter/boundary_field.dart';
part 'boundary_codec_emitter/emit_stage.dart';
part 'boundary_codec_emitter/fromwire_body.dart';
part 'boundary_codec_emitter/read_field.dart';
part 'boundary_codec_emitter/decode.dart';
part 'boundary_codec_emitter/decode_collections.dart';
part 'boundary_codec_emitter/towire_body.dart';
part 'boundary_codec_emitter/encode.dart';
part 'boundary_codec_emitter/encode_typeparams.dart';
part 'boundary_codec_emitter/classify.dart';
part 'boundary_codec_emitter/private_helpers.dart';
part 'boundary_codec_emitter/helper_specs.dart';

/// One field a codec must read off the wire and write back onto it.
///
/// [type] is the DECLARED Dart type as source spells it, `?` included, so a
/// caller can lift it off an analyzer `FieldElement` or a `ClassMetadata`
/// field without re-deriving nullability.
class BoundaryCodecEmitter {
  /// The field kinds this emitter's `_Shape` classifier branches handle.
  ///
  /// Exposed so the wire-capability matrix's drift gate can derive its
  /// expected kind set from the emitters instead of a duplicate literal.
  /// Adding a classifier branch MUST add its [WireKind] here.
  static Set<WireKind> get classifiedKinds => boundaryClassifiedKinds;

  /// The trusted constructor each leaf's `fromWire` calls, `fromTrusted` by
  /// default (ISSUE-003/#178 emits it).
  ///
  /// `null` names NO constructor: the leaf decode then constructs through the
  /// class's plain (unnamed) generative constructor — the shape the intent
  /// surface emits (`IntentEmitter`), which carries no `fromTrusted` (#232).
  final String? trustedConstructor;

  /// Whether a `num` field widens to `double` on decode.
  ///
  /// The entity/value codec widens: a JSON hop spells `1.0` as `1`, so encode
  /// and decode must agree on `double` or the round trip truncates. An intent
  /// codec must NOT: `ZorphyIntentDigest` keeps the int `2` and the double
  /// `2.0` distinct by contract, so widening an int into a double would change
  /// the digest across `fromWire(intent.toWire())` — and #232's acceptance
  /// gate pins digest stability across exactly that round trip. A `double`
  /// field still widens (only a JSON hop delivers an `int` where a `double`
  /// was written, and widening restores the written value).
  final bool widenNumbers;

  /// The recursion bound the emitted `toWire` carries, or `null` for the
  /// pre-#384 unbounded encode (issue #384).
  ///
  /// A codec that decodes untrusted input with a bound must encode with the
  /// SAME bound, or a deep value graph still overflows on the way out. The
  /// generators that build a codec for a hierarchy set this once, so every
  /// member of the hierarchy agrees on one number; `null` emits no `maxDepth`
  /// parameter at all, which is what keeps every existing `toWire()` call site
  /// source-compatible.
  final int? maxDepth;

  /// Optional fallback upcaster when a node does not carry its own
  /// `node.migrateWire`.
  final Map<String, Object?> Function(
    Map<String, Object?> raw,
    int fromVersion,
  )?
  migrateWire;

  /// The JSON-Pointer constant each payload field's pointer was allocated,
  /// keyed by `className` then field name — the same allocation the entity
  /// class DECLARES as `static const String <field>Pointer = '/<field>';`
  /// (review finding on arrrrny/zorphy#803).
  ///
  /// The decode side lives on the same class as those constants, so it
  /// references the allocated name instead of re-emitting the literal: one
  /// field then owns ONE `'/field'` in the generated library instead of two
  /// independent `builtin.arith.div` pointer mutants. A node the map does not
  /// name — a generic node, an intent — receives no constants, so it keeps the
  /// literal (the pre-#802 form); an empty map is the whole pre-#802 behaviour.
  final Map<String, Map<String, String>> pointerConstNames;

  /// The locally-declared node qualified names, or null for no filter (#1383).
  /// The fromWire/toWire dispatch arms reference only these leaves; a
  /// cross-library leaf is left to the unknown-tag error path (its part does
  /// not declare it).
  final Set<String>? localQualNames;

  const BoundaryCodecEmitter({
    this.trustedConstructor = 'fromTrusted',
    this.widenNumbers = true,
    this.maxDepth,
    this.migrateWire,
    this.pointerConstNames = const {},
    this.localQualNames,
  });

  // ── Public API ────────────────────────────────────────────────────

  /// The fields for [node], keyed by `qualifiedName` when present (the #1447
  /// composer keys node maps by qualifiedName) with a `className` fallback for
  /// maps still keyed by class name. Prefers the qualifiedName key so a
  /// cross-library className collision cannot resolve to the wrong node.
  static List<BoundaryField> _fieldsFor(
    Map<String, List<BoundaryField>> fields,
    ZorphyNodeIr node,
  ) =>
      fields[nodeMapKey(node)] ??
      fields[node.className] ??
      const <BoundaryField>[];

  /// The per-field JSON-pointer constant names for [node], same key fallback
  /// as [_fieldsFor].
  static Map<String, String> _pointerConstNamesFor(
    Map<String, Map<String, String>> pointerConstNames,
    ZorphyNodeIr node,
  ) =>
      pointerConstNames[nodeMapKey(node)] ??
      pointerConstNames[node.className] ??
      const <String, String>{};

  /// The library-level helpers every emitted codec calls.
  ///
  /// Emit these ONCE per library — they are shared by every hierarchy in it
  /// and a second copy is a duplicate-definition error. Each is total: a value
  /// of the wrong shape yields a `FieldViolation` (or `null`), never a thrown
  /// cast, which is what keeps `fromWire`'s "zero uncaught TypeError" promise.
  static List<Method> helperSpecs() => [
    _describeHelper(),
    _prefixHelper(),
    _asHelper(),
    _objectHelper(),
    _listHelper(),
    _setAddHelper(),
    _doubleHelper(),
    _dateTimeHelper(),
    _uriHelper(),
    _entriesHelper(),
    _boundaryEnumFromWireHelper(),
  ];

  /// The subset of [helperSpecs] the codecs of [nodes] actually call.
  ///
  /// An unreferenced helper is an `unused_element` warning in the consuming
  /// library's analysis, so the composition (#223) emits exactly the used
  /// set — computed with the same classification the codecs were built with,
  /// so the two can never drift apart. [helperSpecs] stays the full set for a
  /// caller that composes its own library by hand.
  static List<Method> usedHelperSpecs(
    Iterable<ZorphyNodeIr> nodes,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},

    /// Class names whose decoder disables numeric widening (intents, #232).
    ///
    /// An intent's `num` decodes value-exact via `_boundaryAs<num>` while an
    /// entity/value `num` widens via `_boundaryDouble`; helper selection must
    /// use the SAME configuration as the decoder that calls it, or a
    /// standalone numeric intent references a `_boundaryAs` that was never
    /// emitted (#242 review).
    Set<String> noWidenClassNames = const {},
  }) {
    const emitter = BoundaryCodecEmitter();
    const noWidenEmitter = BoundaryCodecEmitter(widenNumbers: false);
    final shapes = <_Shape>{};
    final elementShapes = <_Shape>{};
    var hasNonStringKeyMap = false;
    // An interface-delegated wire value is cast back tolerantly through
    // `_boundaryAs`, whatever shape carries it (a node field or a collection
    // element).
    var hasWireInterfaceCast = false;
    // An enum with a wire codec (fromWire + toWire, #1719) decodes through
    // `_boundaryEnumFromWire`, so that helper is emitted when any field carries
    // one — the same fields the codecs were built from, so the two cannot drift.
    var hasWireEnum = false;
    // Every concrete leaf's `fromWire` emits the schemaVersion envelope check,
    // which reports a non-int / future version through `_boundaryDescribe`, so a
    // leaf references the helper even with no typed field shapes (#542).
    var hasLeaf = false;
    for (final node in nodes) {
      if (!node.isConcreteLeaf) {
        // A dispatch node only reads the tag and forwards (or declares the
        // abstract root `toWire`): it decodes no payload field, so its fields
        // must not select a helper. Counting them emitted `_boundaryAs` for a
        // hierarchy whose only stored field is computed by its leaf, where no
        // leaf references it (issue #972).
        continue;
      }
      hasLeaf = true;
      final activeEmitter = noWidenClassNames.contains(node.className)
          ? noWidenEmitter
          : emitter;
      final known = activeEmitter._known(node, additionalNodes);
      final typeParams = _bareNames(node.typeParameters).toSet();
      for (final field in _fieldsFor(fields, node)) {
        if (field.enumWireTypes.isNotEmpty) hasWireEnum = true;
        final type = activeEmitter._classify(field, known, typeParams);
        shapes.add(type.shape);
        if (type.shape == _Shape.map && type.keyType != 'String') {
          hasNonStringKeyMap = true;
        }
        // `elementShape` defaults to scalar for a non-collection field, so it
        // only names a real decode path for a list/map/set.
        if (type.shape == _Shape.list ||
            type.shape == _Shape.map ||
            type.shape == _Shape.set) {
          elementShapes.add(type.elementShape);
        }
        final castType = switch (type.shape) {
          _Shape.node => field.baseType,
          _Shape.list || _Shape.map || _Shape.set => _stripNullable(type.inner),
          _ => null,
        };
        if (castType != null &&
            field.wireInterfaceCodecs.containsKey(castType)) {
          hasWireInterfaceCast = true;
        }
      }
    }

    bool uses(_Shape shape) =>
        shapes.contains(shape) || elementShapes.contains(shape);

    // A type-parameter field decodes through `_boundaryObject` + the
    // parameter's decoder, re-pathing with `_boundaryPrefix` — the same helper
    // set a nested node field selects.
    final usesTypeParam = uses(_Shape.typeParam);

    return [
      // Every typed helper reports a mismatch through `_boundaryDescribe`, and
      // every concrete leaf's schemaVersion envelope check calls it (#542) — so
      // the helper is emitted when a typed field shape or a local concrete leaf
      // exists. A leafless abstract root/intermediate throws (or forwards) and
      // never references it, so it must not be emitted for them (unused_element,
      // #1415).
      if (shapes.isNotEmpty || hasLeaf) _describeHelper(),
      if (uses(_Shape.node) || uses(_Shape.patch) || usesTypeParam)
        _prefixHelper(),
      // A nested collection element decodes through the reified `is` test,
      // exactly like a scalar field.
      if (uses(_Shape.scalar) ||
          elementShapes.contains(_Shape.list) ||
          elementShapes.contains(_Shape.map) ||
          elementShapes.contains(_Shape.set) ||
          hasWireInterfaceCast)
        _asHelper(),
      if (shapes.contains(_Shape.map) ||
          uses(_Shape.node) ||
          uses(_Shape.patch) ||
          usesTypeParam)
        _objectHelper(),
      if (shapes.contains(_Shape.list) || shapes.contains(_Shape.set))
        _listHelper(),
      if (shapes.contains(_Shape.set)) _setAddHelper(),
      if (uses(_Shape.number)) _doubleHelper(),
      if (uses(_Shape.dateTime)) _dateTimeHelper(),
      if (uses(_Shape.uri)) _uriHelper(),
      if (hasNonStringKeyMap) _entriesHelper(),
      if (hasWireEnum) _boundaryEnumFromWireHelper(),
    ];
  }

  /// Every emittable concrete leaf at or below [node], depth-first.
  ///
  /// A generic node (and everything below it) is pruned from the DISPATCH
  /// enumeration: a dispatch `fromWire` would have to forward the type
  /// parameters' decoders to the leaf's own re-declared static, which the IR
  /// cannot express. A generic CONCRETE LEAF still carries its own codec
  /// (ZRP-009, #272) — it is only the dispatch arm that is withheld. The same
  /// fail-closed rule the class-emission walk applies.
  static List<ZorphyNodeIr> leavesOf(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      if (current.isConcreteLeaf) {
        out.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        walk(child);
      }
    }

    walk(node);
    return out;
  }

  // ── Dispatch nodes ────────────────────────────────────────────────
}

final class _FieldType {
  final _Shape shape;

  /// The element value type for `list`/`map`, the base type otherwise.
  final String inner;

  /// For `list`/`map`: the shape of the element, resolved against the
  /// hierarchy's known node names so a `List<Sibling>` recurses.
  final _Shape elementShape;

  /// For `map`: the declared key type (`String` unless the field spells
  /// otherwise), so a `Map<int, V>` decodes its keys back from the string
  /// form a JSON transport forces on them.
  final String keyType;

  const _FieldType(
    this.shape, {
    this.inner = '',
    this.elementShape = _Shape.scalar,
    this.keyType = 'String',
  });
}
