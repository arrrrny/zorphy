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
import 'polymorphic_class_emitter.dart';
import 'wire_kind.dart';

/// One field a codec must read off the wire and write back onto it.
///
/// [type] is the DECLARED Dart type as source spells it, `?` included, so a
/// caller can lift it off an analyzer `FieldElement` or a `ClassMetadata`
/// field without re-deriving nullability.
final class BoundaryField {
  /// The Dart field name (the getter the codec reads).
  final String name;

  /// The declared type, e.g. `String`, `DateTime?`, `List<OrderLine>`.
  final String type;

  /// Whether the declared type is an `enum` (issue #313).
  ///
  /// An enum field encodes as its `.name` and decodes by name (mirroring the
  /// patch wire path's `ZorphyPatchWire.enumByName`), instead of the plain
  /// scalar reified `is` test that records a TYPE violation for a wire string.
  final bool isEnum;

  /// The names of enum types used as elements/values of this field's
  /// collection type (`{'AccountTier'}` for `List<AccountTier>`), from the
  /// analyzer-resolved IR (issue #313 review). A collection's element is a
  /// different type from the field, so [isEnum] cannot describe it; the codec
  /// consults this set when classifying collection elements.
  final Set<String> enumElementTypes;

  /// The declared constructor default for this field, already lowered into
  /// generated-library scope, or `null` when the spec declares none (or the
  /// generated class cannot resolve it).
  ///
  /// An ABSENT wire key decodes to this value instead of a violation; a key
  /// that is present but ill-typed still records its [FieldViolation]. The
  /// trusted constructor carries the same default, so the fallback and the
  /// constructor agree by construction.
  final String? defaultValue;

  /// The names of types appearing in this field's type (itself or as a type
  /// argument) that are Zorphy wire types of their own: decoded through their
  /// own `fromWire`, never a reified `is` test (arrrrny/zorphy#1035).
  final Set<String> wireElementTypes;

  /// The declared WIRE key (`@ZorphyField(wireName: …)` / `@JsonKey(name: …)`),
  /// or `null` when the wire key is [name] (zorphy#1025).
  final String? wireName;

  /// Whether the field is excluded from the wire surface
  /// (`@ZorphyField(ignore: true)`): `toWire` never writes it and `fromWire`
  /// never reads it (zorphy#1025).
  final bool ignore;

  const BoundaryField({
    required this.name,
    required this.type,
    this.isEnum = false,
    this.enumElementTypes = const {},
    this.wireElementTypes = const {},
    this.defaultValue,
    this.wireName,
    this.ignore = false,
  });

  /// The key this field takes on the wire: the declared override, else [name].
  String get wireKey => wireName ?? name;

  /// Whether the declaration is nullable (`String?`).
  bool get isNullable => type.trim().endsWith('?');

  /// [type] with any trailing `?` and the `$`/`$$` declaration prefixes
  /// stripped, so the value is a legal Dart type reference.
  String get baseType {
    final trimmed = type.trim();
    final withoutNull = trimmed.endsWith('?')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    return withoutNull.replaceAll(r'$', '');
  }

  @override
  String toString() => '$type $name';
}

/// How a declared field type maps onto the wire.
enum _Shape {
  /// A `DateTime`, decoded from an ISO-8601 string and emitted back as one.
  dateTime,

  /// A `double`/`num`, which a JSON payload may deliver as an `int`.
  number,

  /// A `List<T>` — decoded element-wise, because a decoded `List<dynamic>` is
  /// never a `List<T>` whatever its elements are.
  list,

  /// A `Map<String, V>` — decoded entry-wise for the same reason.
  map,

  /// A `Set<T>` (issue #1024) — decoded element-wise from its wire `List`,
  /// rejecting a duplicate element in [ZorphyWireMode.strict] and dedup'ing it
  /// in [ZorphyWireMode.tolerant]; encoded back as a non-growable
  /// `List<Object?>` (a raw `Set` is not JSON-encodable), sorted for
  /// primitive/enum elements so the canonical digest is host-independent.
  set,

  /// Another node of the hierarchy: recurse through its own
  /// `fromWire`/`toWire` and re-path its violations.
  node,

  /// A type parameter of the enclosing generic class (`T`, `List<T>`,
  /// `Map<String, T>`): routed through the codec parameter the emitter
  /// declares for it (`encodeT` / `decodeT`) instead of a reified `is` test.
  typeParam,

  /// Anything else (`String`, `int`, `bool`, enums, `Duration`, …): one
  /// reified `is` test against the declared type, which is total for every
  /// type and throws for none.
  scalar,

  /// An `enum` field (issue #313): encoded as its `.name` and decoded by name
  /// through `ZorphyPatchWire.enumByName`, mirroring the patch wire path so a
  /// wire string resolves to the enum constant (a `FieldViolation` at the
  /// field pointer when no name matches) instead of a TYPE violation.
  enumValue,

  /// A `ZorphyPatch<T>` field (issue #600): a partial aggregate mutation.
  /// Encoded through the patch's own `toWire()` and decoded through the
  /// concrete `<T>Patch.fromWire`, re-pathing its violations — the patch's
  /// `toWire()`/`fromWire(raw)` signatures carry no recursion arguments, so
  /// this is a distinct shape from [node] rather than a node reuse.
  patch,
}

/// Emits `fromWire` / `toWire` members for the nodes of a polymorphic
/// hierarchy.
///
/// [trustedConstructor] names the zero-copy constructor a leaf decode calls
/// (ISSUE-003/#178 emits `fromTrusted`); a test or an alternative class shape
/// can pin its own and keep the codec unchanged.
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

  const BoundaryCodecEmitter({
    this.trustedConstructor = 'fromTrusted',
    this.widenNumbers = true,
    this.maxDepth,
    this.migrateWire,
    this.pointerConstNames = const {},
  });

  // ── Public API ────────────────────────────────────────────────────

  /// The wire-decoding member for [node].
  ///
  /// [additionalNodes] names further classes in the same library that a field
  /// may reference as a nested hierarchy node — a leaf cannot reach its
  /// siblings through `directSubTypes`, so a `List<Sibling>` field only
  /// resolves once the sibling's name is known here.
  Method fromWire(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) {
    // Every generic node emits a codec-parameterized `fromWire` (ZRP-009,
    // #272; generalized to dispatch nodes by #1060): a static member cannot
    // see the class type parameters, so they are RE-DECLARED on the method and
    // one decoder is taken per parameter. A dispatch node forwards those
    // decoders positionally to the generic leaf it routes to.
    final generic = node.typeParameters.isNotEmpty;
    final typeParams = generic ? _bareNames(node.typeParameters) : <String>[];
    return Method((m) {
      m
        ..name = 'fromWire'
        ..static = true
        ..returns = referType(
          'ZorphyBoundaryResult<${_resultType(node, typeParams)}>',
        );
      // A static member cannot reference the class type parameters, so a
      // generic `fromWire` RE-DECLARES them on the method itself — WITH their
      // bounds (`T extends num`), or the re-declared `T` would not satisfy the
      // class's own bound and the return type would not type-check.
      for (final parameter in node.typeParameters) {
        if (generic) m.types.add(_genericParameterSpec(parameter));
      }
      m.requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );
      // Schema-evolution policy and recursion guard (issue #384). Both are
      // OPTIONAL with the pre-#384 defaults (`tolerant`, `maxDepth: 64`), so
      // every existing call site and the `fromJson` alias keep type-checking.
      // The bound is the codec's own `maxDepth` when it was configured with
      // one (the generators that build a bounded hierarchy set it once), so
      // decode and encode agree on the SAME number instead of a second
      // hardcoded 64 that a caller could not observe or change.
      m.optionalParameters.addAll([
        Parameter((p) {
          p
            ..name = 'mode'
            ..named = true
            ..type = referType('ZorphyWireMode')
            ..defaultTo = const Code('ZorphyWireMode.tolerant');
        }),
        Parameter((p) {
          p
            ..name = 'depth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = const Code('0');
        }),
        Parameter((p) {
          p
            ..name = 'maxDepth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = Code('${maxDepth ?? 64}');
        }),
      ]);
      // One decoder per type parameter, in declaration order. Each consumes
      // the field's raw map (so `Product.fromWire` can be passed directly)
      // and its violations merge with the wrapper field violations.
      //
      // The recursion policy is part of the decoder's CONTRACT, not something
      // the wrapper re-applies: a parameter's decoder is an arbitrary function
      // the caller supplies, so it receives `mode`, `depth` and `maxDepth` and
      // is responsible for forwarding them into the type argument's own
      // `fromWire`. A decoder typed `raw`-only would re-enter at `depth: 0`
      // and in tolerant mode, silently discarding the guard for every generic
      // recursion (a 20 000-level `Box` still overflowed with `maxDepth: 2`).
      for (final parameter in typeParams) {
        m.requiredParameters.add(
          Parameter((p) {
            p
              ..name = _decoderName(parameter)
              // A function type is stored verbatim in the symbol (the same
              // escape-free trick `referType` uses for nullable types):
              // code_builder's `FunctionType` carries no parameter names.
              ..type = TypeReference(
                (t) => t
                  ..symbol =
                      'ZorphyBoundaryResult<$parameter> Function(Map<String, Object?> raw, {ZorphyWireMode mode, int depth, int maxDepth})',
              );
          }),
        );
      }
      final upcaster = node.migrateWire ?? migrateWire;
      if (upcaster != null && node.migrateWireName == null) {
        m.optionalParameters.add(
          Parameter((p) {
            p
              ..name = 'migrateWire'
              ..named = true
              ..type = TypeReference(
                (t) => t..symbol = 'Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?',
              )
              ..defaultTo = const Code('null');
          }),
        );
      }
      m.body = Block.of(
        node.isConcreteLeaf
            ? _leafFromWireBody(
                node,
                fields,
                _known(node, additionalNodes),
                typeParams,
              )
            : _dispatchFromWireBody(node, typeParams),
      );
    });
  }

  /// The wire-encoding member for [node].
  ///
  /// A dispatch node delegates to the matching leaf; a leaf writes its own
  /// fields and its discriminator. A generic node takes one encoder per type
  /// parameter, in declaration order; a field that mentions a parameter routes
  /// through that parameter's encoder.
  ///
  /// [maxDepth] bounds the encoding recursion the same way the decode side is
  /// bounded (issue #384): a self-referencing value graph would otherwise
  /// recurse until the isolate overflows. The default is `null` — unbounded,
  /// the pre-#384 behaviour — so every existing call site keeps compiling and
  /// a caller that decodes untrusted input can pass the SAME bound to both
  /// directions.
  Method toWire(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
    int? maxDepth,
    List<String>? encoderParameters,
  }) {
    // Mirror `fromWire`: every generic node gets the codec-parameterized
    // surface (ZRP-009, #272; generalized to dispatch nodes by #1060).
    final generic = node.typeParameters.isNotEmpty;
    final typeParams = generic ? _bareNames(node.typeParameters) : <String>[];
    // `encoderParameters: const []` emits the same body WITHOUT the
    // per-type-parameter encoder parameters. It exists for a generic node
    // whose hierarchy has no codec at all (its root is a generic dispatch
    // node): the class still declares `ZorphyBoundedWireEncodable`, so it must
    // declare `toWire()`, and with no encoder to forward a `T` value falls
    // back to the runtime capability guard. `null` (the default)
    // declares one encoder per type parameter.
    final encoders = encoderParameters ?? typeParams;
    // The emitted PARAMETER names, anchored at the hierarchy root so an
    // override keeps them (see [_encoderAnchoredNames]); the TYPE of each one
    // still carries this node's own spelling.
    final anchored = _encoderAnchoredNames(node);
    final encoderNames = <String>[
      for (var i = 0; i < encoders.length; i++)
        i < anchored.length ? anchored[i] : encoders[i],
    ];
    // Local type-parameter name -> the encoder PARAMETER name it is emitted as,
    // so the body reads the parameter that actually exists.
    final encoderNameFor = <String, String>{
      for (var i = 0; i < encoders.length; i++)
        encoders[i]: _encoderName(encoderNames[i]),
    };
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = referType('Map<String, Object?>');
      // The depth guard's knobs, named and optional. `depth` lets a nested
      // encode continue the parent's count instead of restarting at zero.
      m.optionalParameters.addAll([
        Parameter((p) {
          p
            ..name = 'depth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = const Code('0');
        }),
        if (maxDepth != null)
          Parameter((p) {
            p
              ..name = 'maxDepth'
              ..named = true
              ..type = referType('int')
              ..defaultTo = Code('$maxDepth');
          }),
      ]);
      // One encoder per type parameter, in declaration order.
      //
      // NAMED and OPTIONAL, not required positional: the generated class
      // implements `ZorphyBoundedWireEncodable`, whose `toWire()` declares the
      // recursion knobs as optional named parameters, so every added
      // parameter must be optional or the override is invalid (`GMBox.toWire
      // has more required arguments than those of overridden method`). A
      // caller that needs an exact codec for `T` still
      // passes it; the no-argument interface call falls back to the runtime
      // guard in `_encodeTypeParameter`.
      for (var i = 0; i < encoders.length; i++) {
        m.optionalParameters.add(
          Parameter((p) {
            p
              ..name = _encoderName(encoderNames[i])
              ..named = true
              // Stored verbatim in the symbol for the same reason as the
              // decoder: a function type carries its parameter name `value`.
              // The recursion knobs are part of the contract, exactly as on
              // the decode side, so a recursive generic encode cannot reset
              // the bound.
              ..type = TypeReference(
                (t) => t
                  ..symbol =
                      'Map<String, Object?> Function(${encoders[i]} value, {int depth, int maxDepth})?',
              );
          }),
        );
      }
      // A sealed union root's dispatch body is unreachable dead code (#560):
      // the union is `sealed` and every concrete leaf overrides `toWire`, so
      // dynamic dispatch always selects a leaf implementation. A concrete body
      // here leaves an unkillable `maxDepth = 64` mutant at the root (the
      // default can never be read). Emit an abstract declaration (no body)
      // instead; the leaves keep their concrete, fully-mutable bodies.
      final abstractRoot =
          node.isUnion && node.isSealedRoot && !node.isConcreteLeaf;
      if (!abstractRoot) {
        m.body = Block.of(
          node.isConcreteLeaf
              ? _leafToWireBody(
                  node,
                  fields,
                  _known(node, additionalNodes),
                  typeParams,
                  encoders: encoders,
                  encoderNames: encoderNameFor,
                )
              : _dispatchToWireBody(node, encoders),
        );
      }
    });
  }

  /// Both members for [node], in injection order (`fromWire`, `toWire`).
  List<Method> emitCodec(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) => [
    fromWire(node, fields, additionalNodes: additionalNodes),
    toWire(node, fields, additionalNodes: additionalNodes, maxDepth: maxDepth),
    ..._defaultMethods(node, fields[node.className] ?? const <BoundaryField>[]),
  ];

  /// The `dart:convert` / ecosystem-compat `toJson` alias over [toWire] (#310).
  ///
  /// Emitted ONLY where a zero-arg `toJson() => toWire()` typechecks: a
  /// non-generic node, whose [toWire] takes no codec parameter. A generic node's
  /// [toWire] is codec-parameterized (ZRP-009, #272), so a zero-arg `toJson`
  /// would not compile — there the alias is skipped and this returns `null`.
  ///
  /// The alias is pure compat sugar: it projects the boundary codec, it does
  /// not move serialization policy onto the entity.
  Method? toJson(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) {
    if (node.typeParameters.isNotEmpty) return null;
    return Method((m) {
      m
        ..name = 'toJson'
        ..returns = referType('Map<String, dynamic>')
        ..body = const Code('return toWire();');
    });
  }

  /// The `dart:convert` / ecosystem-compat `fromJson` alias over [fromWire]
  /// (#310).
  ///
  /// Emitted ONLY where the zero-arg shape typechecks (a non-generic node); a
  /// generic node's [fromWire] re-declares its type parameters and takes a
  /// decoder per parameter, so the alias is skipped and this returns `null`.
  ///
  /// It aliases the STRICT validating [fromWire], never `fromTrusted`: the
  /// trust boundary is unchanged, this is only the ecosystem-compat name.
  Method? fromJson(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) {
    if (node.typeParameters.isNotEmpty) return null;
    return Method((m) {
      m
        ..name = 'fromJson'
        ..static = true
        ..returns = referType(
          'ZorphyBoundaryResult<${_resultType(node, const [])}>',
        )
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'json'
              ..type = referType('Map<String, dynamic>');
          }),
        )
        ..body = Code('return ${node.cleanName}.fromWire(json);');
    });
  }

  /// The codec members for [node] WITH the #310 compat aliases appended when
  /// they typecheck: `fromWire`, `toWire`, then `fromJson`, `toJson` for a
  /// non-generic node, or just `fromWire`, `toWire` for a generic one.
  List<Method> emitJsonAliases(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) => [
    ...emitCodec(node, fields, additionalNodes: additionalNodes),
    if (fromJson(node, fields, additionalNodes: additionalNodes) case final f?)
      f,
    if (toJson(node, fields, additionalNodes: additionalNodes) case final t?) t,
  ];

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
    var hasDispatch = false;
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
        hasDispatch = true;
        continue;
      }
      hasLeaf = true;
      final activeEmitter = noWidenClassNames.contains(node.className)
          ? noWidenEmitter
          : emitter;
      final known = activeEmitter._known(node, additionalNodes);
      final typeParams = _bareNames(node.typeParameters).toSet();
      for (final field in fields[node.className] ?? const <BoundaryField>[]) {
        final type = activeEmitter._classify(field, known, typeParams);
        shapes.add(type.shape);
        // `elementShape` defaults to scalar for a non-collection field, so it
        // only names a real decode path for a list/map/set.
        if (type.shape == _Shape.list ||
            type.shape == _Shape.map ||
            type.shape == _Shape.set) {
          elementShapes.add(type.elementShape);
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
      // Every typed helper reports a mismatch through `_boundaryDescribe`, a
      // dispatch node's unknown-tag error does too, and every concrete leaf's
      // schemaVersion envelope check calls it — so any node with a codec uses it.
      if (shapes.isNotEmpty || hasDispatch || hasLeaf) _describeHelper(),
      if (uses(_Shape.node) || uses(_Shape.patch) || usesTypeParam)
        _prefixHelper(),
      // A nested collection element decodes through the reified `is` test,
      // exactly like a scalar field.
      if (uses(_Shape.scalar) ||
          elementShapes.contains(_Shape.list) ||
          elementShapes.contains(_Shape.map) ||
          elementShapes.contains(_Shape.set))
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

  List<Code> _dispatchFromWireBody(ZorphyNodeIr node, List<String> typeParams) {
    // ASSUMPTION (explicit, by design): the dispatch switches over
    // `leavesOf(node)` — the CONCRETE leaves only. An abstract intermediate
    // node between [node] and a leaf carries no discriminator of its own in
    // the current IR, so it is never a `case`; a wire tag that would match an
    // intermediate's value falls through to the `BoundaryErr` below. This is
    // correct for the v3 IR shape (only leaves are tagged). If a future IR
    // gives intermediates their own tags, this dispatch must recurse into the
    // intermediate's own dispatch rather than enumerating only leaves.
    final key = node.discriminatorKey;
    // A generic leaf is routed only when this dispatch is itself generic: a
    // non-generic root's static has no decoders to forward to the leaf's
    // re-declared `fromWire<T>` (#1060), so it is left to the descriptor path
    // exactly as before.
    final leaves = [
      for (final leaf in leavesOf(node))
        if ((leaf.typeParameters.isEmpty || typeParams.isNotEmpty) &&
            _canNameAt(node, leaf))
          leaf,
    ];
    final tags = leaves.map((leaf) => leaf.discriminatorValue).join(', ');
    final resultType = _resultType(node, typeParams);
    final body = <Code>[
      Code('final Object? tag = raw[${_literal(key)}];'),
      Code('if (tag is String) {'),
      Code('  switch (tag) {'),
    ];
    for (final leaf in leaves) {
      body.add(Code('    case ${_literal(leaf.discriminatorValue)}:'));
      // The leaf's own result is re-typed onto the ROOT's contract: a
      // caller holding `BoundaryOk<Notification>` must be able to own an
      // `OrderNotification` without knowing which leaf answered.
      body
        ..add(
          Code(
            // Dispatch is NOT a recursive field reference: entering a leaf
            // traverses no field, list element or map value, so it must not
            // consume structural depth. Charging it a level halved the usable
            // budget (a 40-edge tree failed `maxDepth: 64`) and made a flat
            // polymorphic payload fail `maxDepth: 0` outright.
            //
            // A generic leaf re-declares the type parameters on its static
            // `fromWire` (#1060), so the root's own decoders are forwarded
            // POSITIONALLY as its type arguments and decoder arguments. The
            // instantiated decoder type then matches exactly, with no cast.
            '      return ${leaf.cleanName}.fromWire'
            '${typeParams.isEmpty || leaf.typeParameters.isEmpty ? '' : '<${typeParams.join(', ')}>'}'
            '(raw, '
            '${typeParams.isEmpty || leaf.typeParameters.isEmpty ? '' : '${typeParams.map(_decoderName).join(', ')}, '}'
            'mode: mode, depth: depth, maxDepth: maxDepth).fold'
            '<ZorphyBoundaryResult<$resultType>>(',
          ),
        )
        ..add(Code('        (value) => BoundaryOk<$resultType>(value),'))
        ..add(
          Code(
            '        (error) => BoundaryErr<$resultType>('
            'targetType: error.targetType, violations: error.violations),',
          ),
        )
        ..add(const Code('      );'));
    }
    // A missing tag and an unknown tag share one path so a caller reads the
    // same pointer either way; the expectation names the tags that WOULD
    // have been accepted.
    body
      ..add(const Code('  }'))
      ..add(const Code('}'))
      ..add(
        Code(
          'return BoundaryErr<$resultType>('
          'targetType: ${_literal(node.cleanName)},'
          ' violations: <FieldViolation>[FieldViolation('
          'path: ${_literal('/$key')},'
          ' expected: ${_literal('String (one of: $tags)')},'
          ' actual: _boundaryDescribe(tag))]);',
        ),
      );
    return body;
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
  static bool _canNameAt(ZorphyNodeIr node, ZorphyNodeIr leaf) {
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

  List<Code> _dispatchToWireBody(ZorphyNodeIr node, List<String> encoders) {
    final leaves = [
      for (final leaf in leavesOf(node))
        if ((leaf.typeParameters.isEmpty || encoders.isNotEmpty) &&
            _canNameAt(node, leaf))
          leaf,
    ];
    final key = node.discriminatorKey;
    final body = <Code>[const Code('final value = this;')];
    // `is` promotion, not an `as` cast: the dispatch is total and the
    // promotion is what hands the leaf's own `toWire` the call.
    // Dispatch forwards the policy UNCHANGED, exactly as the decode side does:
    // selecting a leaf traverses no field, so it must not consume a depth
    // level — and dropping `maxDepth` here would re-open the unbounded encode
    // the leaf's own guard just closed.
    final recursion = maxDepth == null
        ? 'depth: depth'
        : 'depth: depth, maxDepth: maxDepth';
    // The names THIS node emitted its own encoders under
    // ([_encoderAnchoredNames]): a dispatch node's parameter list is anchored
    // at the hierarchy root, so its local spellings may differ.
    final ownAnchored = _encoderAnchoredNames(node);
    for (final leaf in leaves) {
      // A generic leaf is tested at the ROOT's instantiation and handed the
      // root's encoders positionally (#1060). Both parameter names are
      // anchored at the hierarchy root — the NAME a leaf's overriding `toWire`
      // must keep, whatever it calls its own type parameter, and the name this
      // dispatch node emitted — while `encoders` (this node's own spellings)
      // are what instantiate the type test.
      final leafParams = _bareNames(leaf.typeParameters);
      final leafAnchored = _encoderAnchoredNames(leaf);
      final genericLeaf = encoders.isNotEmpty && leafParams.isNotEmpty;
      final typeTest = genericLeaf
          ? '${leaf.cleanName}<${encoders.join(', ')}>'
          : leaf.cleanName;
      final encoderArgs = genericLeaf
          ? ', ${[for (var i = 0; i < leafParams.length; i++) '${_encoderName(i < leafAnchored.length ? leafAnchored[i] : leafParams[i])}'
                  ': ${_encoderName(i < ownAnchored.length ? ownAnchored[i] : encoders[i])}'].join(', ')}'
          : '';
      body.add(
        Code(
          'if (value is $typeTest) '
          'return value.toWire($recursion$encoderArgs);',
        ),
      );
    }
    // The boundary is symmetric with `fromWire`: an unknown subtype (e.g. a
    // plugin extending a sealed hierarchy at runtime) is ENCODED, never thrown
    // — `toWire` keeps the same "never a thrown UnsupportedError" promise
    // `fromWire` makes. The runtime type under the discriminator key is the
    // most informative map a codec can produce for a value it cannot dispatch,
    // and `_boundaryDescribe`-style diagnostics stay on the decode side.
    body.add(
      Code("return <String, Object?>{${_literal(key)}: '\$runtimeType'};"),
    );
    return body;
  }

  // ── Leaves ────────────────────────────────────────────────────────

  List<Code> _leafFromWireBody(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields,
    Set<String> known,
    List<String> typeParams,
  ) {
    final own = fields[node.className] ?? const <BoundaryField>[];
    final clean = node.cleanName;
    // A generic class's boundary result is parameterized by its type
    // parameters (`BoundaryOk<CreateParams<T>>`), so the success/error types
    // and the `fromWire` return type agree.
    final resultType = _resultType(node, typeParams);
    final paramSet = typeParams.toSet();
    final upcaster = node.migrateWire ?? migrateWire;
    final upcasterName = node.migrateWireName;
    final upcasterCall = upcasterName != null
        ? '$upcasterName(rawMap, persistedVersion)'
        : upcaster != null
        ? 'migrateWire?.call(rawMap, persistedVersion) ?? rawMap'
        : 'rawMap';
    // The `schemaVersion` envelope is a RESERVED wire key, so a type that
    // declares a field of that name must not also carry the envelope: the guard
    // would reject the field's own value (`persistedVersion > ${node.schemaVersion}`)
    // and then delete the key the field decodes from, making a round trip
    // impossible for any value but the version. The declared field wins.
    final declaresSchemaVersionField = own.any(
      (BoundaryField field) => field.wireKey == 'schemaVersion',
    );
    final body = <Code>[
      const Code('final violations = <FieldViolation>[];'),
      if (!declaresSchemaVersionField)
        Code(
          'var rawMap = raw;\n'
          "final persistedVersion = rawMap['schemaVersion'] ?? 1;\n"
          'if (persistedVersion is! int) {\n'
          "  violations.add(FieldViolation(path: '/schemaVersion', "
          "expected: 'int', actual: _boundaryDescribe(persistedVersion)));\n"
          '} else if (persistedVersion > ${node.schemaVersion}) {\n'
          "  violations.add(FieldViolation(path: '/schemaVersion', "
          "expected: 'int <= ${node.schemaVersion}', "
          'actual: _boundaryDescribe(persistedVersion)));\n'
          '} else if (persistedVersion < ${node.schemaVersion}) {\n'
          '  rawMap = $upcasterCall;\n'
          '}\n'
          "if (rawMap.containsKey('schemaVersion')) {\n"
          '  rawMap = Map<String, Object?>.of(rawMap)..remove(\'schemaVersion\');\n'
          '}',
        )
      else
        const Code('var rawMap = raw;'),
      // Recursion guard (issue #384): a self-referencing tree decoded without a
      // depth bound would recurse until the isolate overflows. Bail with a
      // structured `max_depth_exceeded` violation BEFORE reading any field,
      // so a 100-level tree with `maxDepth: 64` returns a `BoundaryErr` instead
      // of crashing.
      Code(
        'if (depth > maxDepth) { return BoundaryErr<$resultType>('
        'targetType: ${_literal(clean)}, violations: <FieldViolation>['
        'FieldViolation(path: \'\', expected: \'depth <= \$maxDepth\', '
        'actual: \'depth \$depth\', code: \'max_depth_exceeded\')]); }',
      ),
      // A hierarchy intent leaf's `toWire` always stamps its own tag
      // (IntentEmitter), so a direct `fromWire` must accept only that tag: a
      // payload labelled as a sibling variant would otherwise decode into the
      // wrong command (#1095). The dispatch root already validates the tag;
      // this closes the direct-leaf path.
      if (node.archetype == ArchetypeKind.intent && node.superTypes.isNotEmpty)
        Code(
          'final Object? tag = rawMap[${_literal(node.discriminatorKey)}];\n'
          'if (tag != ${_literal(node.discriminatorValue)}) {\n'
          '  violations.add(FieldViolation('
          'path: ${_literal('/${node.discriminatorKey}')}, '
          'expected: ${_literal(node.discriminatorValue)}, '
          'actual: _boundaryDescribe(tag)));\n'
          '}',
        ),
    ];

    // Strict mode (issue #384): reject any key the type does not declare with
    // an `unknown_field` violation. Tolerant mode (the default) ignores
    // additive keys from a newer server schema. The declared set includes the
    // discriminator whenever the ENCODE side stamps it, since `toWire` writes
    // it and a round trip must accept it back: a leaf that sits in a hierarchy
    // (`_leafToWireBody` stamps it for `superTypes.isNotEmpty`), and EVERY
    // intent node — `IntentEmitter.toWire` stamps the discriminator
    // unconditionally, standalone or not, so excluding it here made a
    // standalone intent refuse its own wire in strict mode (zorphy#956).
    final stampsDiscriminator =
        node.superTypes.isNotEmpty || node.archetype == ArchetypeKind.intent;
    final declaredNames = <String>[
      for (final field in own)
        if (!field.ignore) field.wireKey,
      if (stampsDiscriminator) node.discriminatorKey,
    ];
    body.add(Code('if (mode == ZorphyWireMode.strict) {'));
    body.add(Code('  for (final key in rawMap.keys) {'));
    body.add(Code('    if (!${_literalSet(declaredNames)}.contains(key)) {'));
    body.add(
      Code(
        // RFC 6901: a key holding `/` or `~` must be escaped, or `a/b` reads
        // as two pointer segments and `~1` collides with `a/b` (#215's lesson
        // on the patch path, applied here).
        '      violations.add(FieldViolation('
        "path: '/\${ZorphyPatchWire.pointerToken(key)}', "
        'expected: \'a declared field\', actual: \'unknown key\', '
        'code: \'unknown_field\')); }',
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(const Code('}'));

    for (final field in own) {
      if (field.ignore) {
        if (field.defaultValue == null && !field.isNullable) {
          body.add(
            Code(
              "violations.add(FieldViolation(path: '/${field.wireKey}', "
              "expected: 'an ignored field needs a constructor default or a "
              "nullable type', actual: 'none', code: 'ignored_field'));",
            ),
          );
        }
        continue;
      }
      body.addAll(
        _readField(field, known, paramSet, pointerConstNames[node.className]),
      );
    }

    // Bail BEFORE construction: every local below is nullable, and the `!`
    // at the argument site is unreachable while a violation was recorded —
    // a null check, never a cast.
    body.add(
      Code(
        'if (violations.isNotEmpty) {'
        ' return BoundaryErr<$resultType>('
        'targetType: ${_literal(clean)}, violations: violations); }',
      ),
    );
    // The declared default is evaluated by a zero-argument static, never
    // spliced here: this body's parameters and locals (`depth`, `mode`, `i`,
    // `_<field>`, …) shadow a library-level name the default may reference, so
    // `this.count = depth` (library `const depth = 5`) decoded to the
    // decoder's `depth` (0) (review finding on #1022).
    final defaultMethods = _defaultMethodNames(own);
    final arguments = own
        .map((field) {
          final local = _local(field);
          final helper = field.defaultValue == null
              ? null
              : defaultMethods[field.name]!;
          final typeArgs = [
            for (final parameter in typeParams)
              if (_mentionsName(field.baseType, parameter)) parameter,
          ];
          final call = helper == null
              ? null
              : '$helper${typeArgs.isEmpty ? '' : '<${typeArgs.join(', ')}>'}()';
          // An ignored field is never read: it takes its declared default, or
          // null (with a violation already recorded when it is non-nullable
          // and has no default).
          if (field.ignore) {
            if (call != null) return '${field.name}: $call';
            return '${field.name}: ${field.isNullable ? 'null' : 'null!'}';
          }
          if (call != null) {
            // Presence, not decoded nullness: a PRESENT null is a value (legal
            // for a nullable field, a violation for a non-nullable one, which
            // bailed above), while only an ABSENT key takes the default.
            final value = field.isNullable ? local : '$local!';
            return '${field.name}: '
                'rawMap.containsKey(${_literal(field.wireKey)}) ? $value : $call';
          }
          return '${field.name}: ${field.isNullable ? local : '$local!'}';
        })
        .join(', ');
    body.add(
      Code(
        'return BoundaryOk<$resultType>('
        '${_constructorCall(clean, arguments)});',
      ),
    );
    return body;
  }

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
    final path = pointerConsts?[field.name] ?? _literal('/${field.wireKey}');
    final out = <Code>[
      Code('final Object? $rawVar = rawMap[${_literal(field.wireKey)}];'),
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
        ..add(Code('if (rawMap.containsKey(${_literal(field.wireKey)})) {'))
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

  /// The decode expression (no trailing `;`) for a simple-shape field.
  String _simpleDecodeExpr(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String path,
  ) {
    final base = field.baseType;
    switch (type.shape) {
      case _Shape.dateTime:
        return '_boundaryDateTime($rawVar, $path, violations)';
      case _Shape.number:
        return '_boundaryDouble($rawVar, $path, violations)';
      case _Shape.scalar:
        return '_boundaryAs<$base>($rawVar, $path, violations)';
      case _Shape.enumValue:
        // Decode by NAME (mirrors the patch wire path), recording a
        // `FieldViolation` at the field pointer when no constant matches.
        return 'ZorphyPatchWire.enumByName<$base>('
            '$base.values, $rawVar, $path, violations)';
      case _Shape.typeParam:
      case _Shape.node:
      case _Shape.patch:
      case _Shape.list:
      case _Shape.map:
      case _Shape.set:
        throw StateError('not a simple shape: ${type.shape}');
    }
  }

  /// The assignment statements that decode [rawVar] into [local].
  List<Code> _decode(
    BoundaryField field,
    Set<String> known,
    Set<String> typeParams,
    String rawVar,
    String local,
    String path,
  ) {
    final base = field.baseType;
    final type = _classify(field, known, typeParams);

    switch (type.shape) {
      case _Shape.dateTime:
      case _Shape.number:
      case _Shape.scalar:
      case _Shape.enumValue:
        return [
          Code('$local = ${_simpleDecodeExpr(field, type, rawVar, path)};'),
        ];

      case _Shape.typeParam:
        // A field that mentions a type parameter decodes through that
        // parameter's decoder, which consumes the field's raw map and whose
        // violations merge under the field pointer. The recursion policy is
        // FORWARDED, never re-applied: the decoder is the caller's function
        // and the only place that knows how to reach the type argument's own
        // `fromWire`, so dropping `mode`/`depth`/`maxDepth` here is what let a
        // recursive generic codec re-enter at depth 0 in tolerant mode.
        final decoder = _decoderName(type.inner);
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  $decoder(map_${field.name}, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold('
            '(value) { $local = value; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.node:
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  $base.fromWire(map_${field.name}, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold('
            '(value) { $local = value; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.patch:
        // A patch's `fromWire(raw)` decodes its OWN ops map and takes no
        // recursion arguments (issue #600); the concrete `<T>Patch` is named
        // statically so no hierarchy lookup is needed.
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  ${type.inner}.fromWire(map_${field.name}).fold('
            '(value) { $local = value; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.list:
        return _decodeList(field, type, rawVar, local, path, known, typeParams);

      case _Shape.map:
        return _decodeMap(field, type, rawVar, local, path, known, typeParams);

      case _Shape.set:
        return _decodeSet(field, type, rawVar, local, path, known, typeParams);
    }
  }

  List<Code> _decodeList(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final elementType = type.inner;
    final suffix = field.name;
    final body = <Code>[
      Code('final list_$suffix = _boundaryList($rawVar, $path, violations);'),
      Code('if (list_$suffix != null) {'),
      Code('  final decoded_$suffix = <$elementType>[];'),
      Code('  for (var i = 0; i < list_$suffix.length; i++) {'),
      // The pointer the issue's acceptance example pins: `/children[1]/…`.
      Code("    final path_$suffix = $path + '[\$i]';"),
    ];
    body.addAll(
      _elementDecode(
        elementType: elementType,
        elementShape: type.elementShape,
        element: 'list_$suffix[i]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign: 'decoded_$suffix.add(element_$suffix);',
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(Code('  $local = decoded_$suffix;'))
      ..add(const Code('}'));
    return body;
  }

  /// The `Set<T>` decode: the wire is the same JSON array a `List<T>` uses, so
  /// the element loop is shared; the difference is the target literal
  /// (`<T>{}`) and the add, which goes through `_boundarySetAdd` so a duplicate
  /// wire element is a named `duplicateElement` violation under strict mode
  /// instead of a silent cardinality loss (issue #1024).
  List<Code> _decodeSet(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final elementType = type.inner;
    final suffix = field.name;
    final body = <Code>[
      Code('final list_$suffix = _boundaryList($rawVar, $path, violations);'),
      Code('if (list_$suffix != null) {'),
      Code('  final decoded_$suffix = <$elementType>{};'),
      Code('  for (var i = 0; i < list_$suffix.length; i++) {'),
      Code("    final path_$suffix = $path + '[\$i]';"),
    ];
    body.addAll(
      _elementDecode(
        elementType: elementType,
        elementShape: type.elementShape,
        element: 'list_$suffix[i]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign:
            '_boundarySetAdd(decoded_$suffix, element_$suffix, '
            'path_$suffix, violations, mode == ZorphyWireMode.strict);',
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(Code('  $local = decoded_$suffix;'))
      ..add(const Code('}'));
    return body;
  }

  List<Code> _decodeMap(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final valueType = type.inner;
    final suffix = field.name;
    final body = <Code>[
      Code('final map_$suffix = _boundaryObject($rawVar, $path, violations);'),
      Code('if (map_$suffix != null) {'),
      Code('  final decoded_$suffix = <String, $valueType>{};'),
      Code('  for (final entry in map_$suffix.entries) {'),
      Code(
        "    final path_$suffix = $path + '/' + "
        'ZorphyPatchWire.pointerToken(entry.key);',
      ),
    ];
    body.addAll(
      _elementDecode(
        elementType: valueType,
        elementShape: type.elementShape,
        element: 'map_$suffix[entry.key]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign: 'decoded_$suffix[entry.key] = element_$suffix;',
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(Code('  $local = decoded_$suffix;'))
      ..add(const Code('}'));
    return body;
  }

  /// The per-element decode statements shared by the list and map loops.
  ///
  /// [elementShape] is resolved by [_classify] with the hierarchy's known node
  /// names in hand, so a `List<Sibling>` recurses through the sibling's own
  /// `fromWire` rather than falling back to a plain `is` test.
  List<Code> _elementDecode({
    required String elementType,
    required _Shape elementShape,
    required String element,
    required String target,
    required String suffix,
    required String pathVar,
    required String assign,
    required Set<String> typeParams,
    Set<String> enumTypes = const {},
  }) {
    final variable = 'element_$suffix';
    // A nullable element (`List<T?>`) is a genuine `null` OR a `T`: the static
    // codec is named without the suffix (`T.fromWire`, never `T?.fromWire`,
    // which is not valid Dart), and the null branch below handles the null.
    final trimmedElement = elementType.trim();
    final staticElementType = trimmedElement.endsWith('?')
        ? trimmedElement.substring(0, trimmedElement.length - 1).trim()
        : trimmedElement;
    final List<Code> body;
    switch (elementShape) {
      case _Shape.typeParam:
        // A collection element that is a type parameter decodes through that
        // parameter's decoder, re-pathing its violations under the element
        // pointer — the same shape as a nested node element, but through the
        // codec parameter rather than a static `fromWire`. The recursion policy
        // travels with the call for the same reason as the scalar case.
        final paramAssign = assign
            .replaceAll(variable, 'value')
            .replaceFirst(RegExp(r';\s*$'), '');
        final decoder = _decoderName(elementType.trim());
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      $decoder($variable, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold'
            '((value) => $paramAssign, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.node:
        // The decoded node is the fold's success value, NOT the raw
        // `element_$suffix` map: substitute it into the assignment and drop
        // the trailing `;` (the assign is spliced into an arrow closure, not
        // a block). Without this the list/map element decode added the raw
        // JSON map and emitted `(value) => decoded.add(element);`, which does
        // not parse.
        final nodeAssign = assign
            .replaceAll(variable, 'value')
            .replaceFirst(RegExp(r';\s*$'), '');
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      $staticElementType.fromWire($variable, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold'
            '((value) => $nodeAssign, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.patch:
        // A patch element decodes through the concrete `<T>Patch.fromWire`,
        // which takes no recursion arguments (issue #600).
        final patchAssign = assign
            .replaceAll(variable, 'value')
            .replaceFirst(RegExp(r';\s*$'), '');
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      $elementType.fromWire($variable).fold'
            '((value) => $patchAssign, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.dateTime:
        body = [
          Code(
            '    final $variable = '
            '_boundaryDateTime($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.number:
        body = [
          Code(
            '    final $variable = '
            '_boundaryDouble($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.set:
        // A nested Set element decodes through the SAME loop the field-level
        // Set decode uses: accept the wire list (or an in-memory Set), build a
        // typed `Set`, and report a duplicate through `_boundarySetAdd` under
        // strict mode. `_boundaryAs<Set<T>>` could never succeed on a JSON
        // array, so `List<Set<T>>` and friends did not round-trip (review
        // findings on #1032).
        body = _nestedSetDecode(
          elementType: elementType,
          element: element,
          pathVar: pathVar,
          suffix: suffix,
          assign: assign,
          variable: variable,
          typeParams: typeParams,
          enumTypes: enumTypes,
        );
      case _Shape.list:
      case _Shape.map:
      case _Shape.scalar:
        // A nested collection or a plain scalar: the reified `is` test keeps
        // the read total (a mismatch is a violation, never a cast).
        body = [
          Code(
            '    final $variable = '
            '_boundaryAs<$elementType>($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.enumValue:
        // A collection element that is an enum decodes by name, mirroring the
        // scalar enum field (issue #313).
        body = [
          Code(
            '    final $variable = '
            'ZorphyPatchWire.enumByName<$elementType>('
            '$elementType.values, $element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
    }

    // A nullable element/value type accepts a wire `null` as a genuine
    // `null`, so the entry must be KEPT, not skipped by the decode guard
    // below (#242 review — `['a', null]` used to decode to `['a']`, changing
    // an intent's digest across `fromWire(intent.toWire())`). Short-circuit
    // BEFORE calling any helper so a legitimate null records no violation;
    // a wrong-typed NON-null value still takes the decode path and reports
    // one. Non-nullable element types keep the current violation for null.
    //
    // `dynamic` is treated the same way (#284): a `Map<String, dynamic>`
    // accepts every value INCLUDING null, so `{'clear': null}` must survive a
    // wire round trip instead of being dropped by the `!= null` guard.
    final bareElementType = elementType.trim();
    final keepsNull =
        bareElementType.endsWith('?') || bareElementType == 'dynamic';
    if (!keepsNull) return body;
    return [
      Code(
        '    if ($element == null) { ${assign.replaceAll(variable, 'null')} } else {',
      ),
      ...body,
      const Code('    }'),
    ];
  }

  /// The nested `Set<T>` element decode: the shared loop of [_decodeSet],
  /// applied to an element instead of a field.
  ///
  /// The wire carries a JSON array (or an in-memory `Set`), so the element is
  /// normalized to a list, each entry decoded to `T`, and added through
  /// `_boundarySetAdd` (tolerant dedup, strict `duplicateElement`). The
  /// enclosing [assign] is re-pointed at the decoded set.
  List<Code> _nestedSetDecode({
    required String elementType,
    required String element,
    required String pathVar,
    required String suffix,
    required String assign,
    required String variable,
    required Set<String> typeParams,
    required Set<String> enumTypes,
  }) {
    final trimmed = _strip(elementType);
    final bare = trimmed.endsWith('?')
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
    final inner = bare.startsWith('Set<') && bare.endsWith('>')
        ? _strip(bare.substring(4, bare.length - 1))
        : 'Object?';
    final nullable = inner.endsWith('?');
    final shape = _shapeOfType(
      inner,
      typeParams: typeParams,
      enumTypes: enumTypes,
    );
    final listVar = 'nestedList_$suffix';
    final sourceVar = 'nestedSource_$suffix';
    final setVar = 'nestedSet_$suffix';
    final indexVar = 'nestedIndex_$suffix';
    final pathVarI = 'nestedPath_$suffix';
    final valueVar = 'nestedValue_$suffix';
    final raw = '$listVar[$indexVar]';
    final decode = switch (shape) {
      _Shape.enumValue when !nullable =>
        'ZorphyPatchWire.enumByName<$inner>('
            '$inner.values, $raw, $pathVarI, violations)',
      _Shape.dateTime => '_boundaryDateTime($raw, $pathVarI, violations)',
      _Shape.number => '_boundaryDouble($raw, $pathVarI, violations)',
      _ => '_boundaryAs<$inner>($raw, $pathVarI, violations)',
    };
    final add =
        '_boundarySetAdd($setVar, $valueVar, $pathVarI, violations, '
        'mode == ZorphyWireMode.strict);';
    return [
      // An in-memory Set is accepted too: `fromWire` may be handed an
      // already-decoded value, and the field-level loop only ever sees lists.
      // The source is bound to a local first: `element` is an arbitrary
      // expression (a list index), and `is Set` does not promote one.
      Code('    final $sourceVar = $element;'),
      Code(
        '    final $listVar = $sourceVar is Set '
        '? List<Object?>.of($sourceVar, growable: false) '
        ': _boundaryList($sourceVar, $pathVar, violations);',
      ),
      Code('    if ($listVar != null) {'),
      Code('      final $setVar = <$inner>{};'),
      Code(
        '      for (var $indexVar = 0; '
        '$indexVar < $listVar.length; $indexVar++) {',
      ),
      Code("        final $pathVarI = $pathVar + '[\$$indexVar]';"),
      Code('        final $valueVar = $decode;'),
      if (nullable)
        Code('        if ($raw == null || $valueVar != null) { $add }')
      else
        Code('        if ($valueVar != null) { $add }'),
      const Code('      }'),
      Code('      ${assign.replaceAll(variable, setVar)}'),
      const Code('    }'),
    ];
  }

  List<Code> _leafToWireBody(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields,
    Set<String> known,
    List<String> typeParams, {
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
  }) {
    final own = fields[node.className] ?? const <BoundaryField>[];
    final paramSet = typeParams.toSet();
    final clean = node.cleanName;
    final body = <Code>[];

    // The encode side of the recursion guard (issue #384): the decode guard
    // alone left `toWire` unbounded, so a 20 000-node chain still overflowed
    // on the way OUT. The emitted signature carries `maxDepth` only when the
    // emitter was built with one, so this block is absent — not dead — for
    // every pre-#384 call site.
    if (maxDepth != null) {
      final reason =
          'max_depth_exceeded: depth \$depth > maxDepth \$maxDepth '
          'while encoding $clean';
      body.add(Code("if (depth > maxDepth) { throw StateError('$reason'); }"));
    }

    // A leaf that sits in a hierarchy ALWAYS stamps its own tag, so a
    // round-trip through `toWire` dispatches back to this same leaf.
    if (node.superTypes.isNotEmpty) {
      body.add(
        Code(
          'final map = <String, Object?>{'
          '${_literal(node.discriminatorKey)}: '
          '${_literal(node.discriminatorValue)}};',
        ),
      );
    } else {
      body.add(const Code('final map = <String, Object?>{};'));
    }

    // Same reservation rule as the decode side: a declared `schemaVersion`
    // field owns the key, so the envelope must not overwrite it.
    final declaresSchemaVersionField = own.any(
      (BoundaryField field) => field.wireKey == 'schemaVersion',
    );
    if (node.schemaVersion > 1 && !declaresSchemaVersionField) {
      body.add(Code("map['schemaVersion'] = ${node.schemaVersion};"));
    }

    for (final field in own) {
      if (field.ignore) continue;
      final type = _classify(field, known, paramSet);
      if (field.isNullable) {
        // Dart does not promote a public field after a null check, so an
        // encoding that calls a member on it (`toWire`, `toIso8601String`,
        // `toDouble`) would stay a call on the nullable type and fail to
        // compile. Bind it to a local, guard the local, encode the local.
        final local = _local(field);
        final value = _wireExpression(
          field,
          type,
          source: local,
          encoders: encoders,
          encoderNames: encoderNames,
        );
        // Read through `this`: a field named `map` would otherwise bind the
        // output `map` local declared above, feeding the map into itself and
        // losing the field's value.
        body.add(Code('final $local = this.${field.name};'));
        if (field.defaultValue != null) {
          // A nullable defaulted field must write its null: omission decodes
          // back to the default, so a null would not survive the round trip.
          body.add(
            Code(
              'map[${_literal(field.wireKey)}] = '
              '$local == null ? null : $value;',
            ),
          );
        } else {
          body.add(
            Code(
              'if ($local != null) { '
              'map[${_literal(field.wireKey)}] = $value; }',
            ),
          );
        }
      } else {
        final value = _wireExpression(
          field,
          type,
          encoders: encoders,
          encoderNames: encoderNames,
        );
        body.add(Code('map[${_literal(field.wireKey)}] = $value;'));
      }
    }

    body.add(const Code('return map;'));
    return body;
  }

  /// The wire expression for [field] read from `this.<field>` — the shared
  /// encode seam for emitters that build their own `toWire` map (the intent
  /// surface), so an enum writes its NAME there exactly as it does in the
  /// generated entity codec (issue #313 review: an intent with an enum field
  /// otherwise emitted the raw `Enum` and `jsonEncode` threw).
  ///
  /// [recursion] overrides the recursion arguments a nested encode forwards —
  /// the intent digest folds the same field map into a canonical JSON value, so
  /// it passes `''` (there is no `depth` local in `intentDigest`).
  String wireExpression(
    BoundaryField field, {
    String? recursion,
    Set<String> known = const {},
  }) {
    final type = _classify(field, known, const {});
    if (!field.isNullable) {
      return _wireExpression(field, type, recursion: recursion);
    }
    // A nullable field cannot have a member called on it without a guard, and
    // its `null` is a canonical wire value that must survive unchanged. A bare
    // `this.field == null ? … : this.field.map(…)` does NOT compile: a public
    // field is not promoted across the second read. Bind a local in an IIFE
    // (the same local promotion `_leafToWireBody` uses for entities) and render
    // the expression against it through `source`.
    final local = '_${field.name}';
    final expression = _wireExpression(
      field,
      type,
      source: local,
      recursion: recursion,
    );
    return '(() { final $local = this.${field.name}; '
        'return $local == null ? null : $expression; })()';
  }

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
        final element = _encodeElement(
          type.elementShape,
          type.inner,
          recursion: recursion,
          enumTypes: field.enumElementTypes,
          encoders: encoders,
          encoderNames: encoderNames,
        );
        return element == null ? name : '$name.map((e) => $element).toList()';
      case _Shape.map:
        final value = _encodeElement(
          type.elementShape,
          type.inner,
          recursion: recursion,
          enumTypes: field.enumElementTypes,
          encoders: encoders,
          encoderNames: encoderNames,
        );
        return value == null
            ? name
            : '$name.map((key, e) => MapEntry(key, $value))';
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
          encoders: encoders,
          encoderNames: encoderNames,
        );
        final mapped = element == null ? name : '$name.map((e) => $element)';
        final wire = 'List<Object?>.of($mapped, growable: false)';
        final comparator = _setSortComparator(type.inner, type.elementShape);
        // Parenthesized: a cascade binds looser than the conditional that
        // wraps a nullable field, so an unparenthesized `..sort()` would sort
        // the nullable result instead of the encoded list.
        final sorted = comparator == null
            ? wire
            : comparator.isEmpty
            ? '($wire..sort())'
            : '($wire..sort($comparator))';
        // A nullable Set element (`List<Set<String>?>`) is kept as a null
        // wire entry: `List.of` requires a non-nullable Iterable, so the
        // conversion must be guarded or the generated library does not
        // compile (review finding on #1032).
        return _strip(type.inner).endsWith('?')
            ? '$name == null ? null : $sorted'
            : sorted;
      case _Shape.dateTime:
        return '$name.toIso8601String()';
      case _Shape.number:
        // A `double` field already carries a double, so identity is correct.
        // A `num` field may hold an `int` that the decode side ALWAYS widens to
        // a `double` (`_boundaryDouble`); emitting it raw would silently
        // truncate on the round-trip, so encode it symmetrically with `.toDouble()`.
        return _strip(type.inner) == 'num' ? '$name.toDouble()' : name;
      case _Shape.scalar:
        return name;
      case _Shape.enumValue:
        // This shape is analyzer-proven; dynamic wire values use other paths.
        return '$name.name';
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
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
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
      case _Shape.enumValue:
        return 'e.name';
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
        final nestedShape = _shapeOfType(nestedInner, enumTypes: enumTypes);
        final conversion = switch (nestedShape) {
          _Shape.enumValue => nullable ? 'v?.name' : 'v.name',
          _Shape.dateTime =>
            nullable ? 'v?.toIso8601String()' : 'v.toIso8601String()',
          _Shape.number => nullable ? 'v?.toDouble()' : 'v.toDouble()',
          _ => null,
        };
        final source = conversion == null ? 'e' : 'e.map((v) => $conversion)';
        final list = 'List<Object?>.of($source, growable: false)';
        return setNullable ? 'e == null ? null : $list' : list;
      case _Shape.list:
      case _Shape.map:
      case _Shape.number:
      case _Shape.scalar:
        // No conversion: a nested collection, a `num`/`double` element and a
        // plain scalar are already wire values. Unchanged from before the
        // recursion guard, which used the same `_ => name` fallback.
        return null;
    }
  }

  /// The sort to apply to a `Set` field's wire list, or null when it keeps
  /// insertion order. A primitive has a total order on its wire form; an
  /// enum's wire form is its name, also ordered. `bool` is not `Comparable`,
  /// so it needs an explicit comparator. A nested node, a type parameter, a
  /// nullable element or any other scalar keeps insertion order (sorting it
  /// could throw or change the value) — `Uri` in particular is NOT
  /// `Comparable`, so it must never reach the default `..sort()` (review
  /// finding on #1032).
  String? _setSortComparator(String element, _Shape shape) {
    final base = _strip(element);
    if (base.endsWith('?')) return null;
    if (shape == _Shape.enumValue) return '';
    if (base == 'bool') {
      return '(a, b) => (a == true ? 1 : 0) - (b == true ? 1 : 0)';
    }
    return const {
          'String',
          'int',
          'double',
          'num',
          'DateTime',
          'Duration',
        }.contains(base)
        ? ''
        : null;
  }

  /// Encodes one value of type parameter [parameter] held in [value].
  ///
  /// The generated `toWire` overrides the
  /// `ZorphyBoundedWireEncodable.toWire()` contract, so its encoder parameter
  /// is optional. When the caller supplied
  /// one it is the authority; otherwise the value's own wire form is used when
  /// it is a Zorphy archetype, a known scalar is encoded, a collection is
  /// encoded element-wise (issue #1039), and anything else throws
  /// [ArgumentError]. The `is` check is what makes an UNBOUNDED `T`
  /// usable: `T` is not known to implement `toWire`, so `item.toWire()` alone
  /// does not compile.
  String _encodeTypeParameter(
    String value,
    String parameter,
    String args, {
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
  }) {
    final hasEncoder = encoders.contains(parameter);
    // The parameter was NAMED for the hierarchy root, not for this node's
    // spelling ([_encoderAnchoredNames]), so read the parameter name it was
    // emitted as (already `encode…`-prefixed by the caller).
    final encoder = encoderNames[parameter] ?? _encoderName(parameter);
    final forwarded = args.isEmpty ? '' : ', $args';
    // A generic hop must CONTINUE the parent's recursion count, not restart it
    // at zero: the nested archetype's own guard would otherwise never see the
    // enclosing chain, and a cyclic generic graph would recurse unbounded.
    //
    // The check runs on a widened `Object?` local: a type variable with a
    // non-null bound (`T extends num`) is not promotable to an unrelated
    // interface, so `item is ZorphyPolymorphicBase` on `T` would leave
    // `item.toWire` undefined. A fresh `Object?` local promotes normally.
    final bound = maxDepth == null ? '' : ', maxDepth: maxDepth';
    // The guard names the CAPABILITY, not the family marker: the marker
    // carries no wire member (#1041). The fallback's archetype arm below
    // encodes through the base-typed extension, which answers for a part
    // generated by 3.7.0 or later and throws the named UnsupportedError for
    // one generated before it (issue #1059) instead of silently placing a
    // non-JSON value in the map.
    final guard =
        'final Object? plain = item; '
        'if (plain is ZorphyBoundedWireEncodable) '
        'return plain.toWire(depth: depth + 1$bound);';
    // What a value with no encoder (and no archetype wire form) may become on
    // the wire: the known scalar kinds, encoded; a COLLECTION (issue #1039)
    // recurses element-wise so a `List<int>` / `Map<String, int>` payload under
    // an unbounded `T` encodes instead of throwing; anything else is a
    // programming error, never a non-JSON value silently placed in the map.
    // A collection element that is itself an archetype encodes through its own
    // wire form (the same runtime guard the top-level value uses) and a
    // collection element that is not encodable still throws, so the recursive
    // branch never weakens the fail-closed promise.
    //
    // The closure's `Object?` parameter is deliberate: a direct
    // `if (item == null)` on a NON-nullable `T` is an
    // `unnecessary_null_comparison` + dead code that `--fatal-infos` rejects,
    // while inside a function the analyzer cannot prove the argument is never
    // null, so a nullable element still encodes as `null`.
    final fallback =
        'return ((Object? v) { '
        'Object? encode(Object? e) { '
        'if (e == null) return null; '
        'if (e is DateTime) return e.toIso8601String(); '
        'if (e is Enum) return e.name; '
        'if (e is BigInt || e is Uri) return e.toString(); '
        'if (e is num || e is bool || e is String) return e; '
        'if (e is ZorphyPolymorphicBase) '
        'return e.toWire(depth: depth + 1$bound); '
        'if (e is Iterable) return e.map(encode).toList(); '
        'if (e is Map) return e.map((key, value) { '
        'if (key is! String) '
        'throw ArgumentError.value(key, "key", "Unsupported wire map key type"); '
        'return MapEntry(key, encode(value)); }); '
        'throw ArgumentError.value(e, "value", "Unsupported wire value type"); '
        '} '
        'return encode(v); '
        '})(plain);';
    if (!hasEncoder) {
      // No encoder was emitted (a generic node whose whole hierarchy is
      // fail-closed on codecs): the runtime type is the only information
      // available, so an archetype encodes through its own wire form and a
      // scalar is encoded explicitly.
      return '(() { final item = $value; $guard $fallback })()';
    }
    return '(() { final item = $value; final encoder = $encoder; '
        'if (encoder != null) return encoder(item$forwarded); '
        '$guard $fallback })()';
  }

  // ── Type classification ──────────────────────────────────────────

  /// The clean class names a field of [node] may reference as a nested node.
  Set<String> _known(ZorphyNodeIr node, Set<String> additional) {
    final names = <String>{...additional};
    void walk(ZorphyNodeIr current) {
      // A generic node's name must not classify a field as a nested node: a
      // dispatch cannot reach a generic leaf's codec (it cannot forward the
      // decoders), so a field naming one would emit a `fromWire` call the
      // dispatch never declares. A generic CONCRETE LEAF still carries its own
      // codec (ZRP-009, #272); it is only the nested-node classification that
      // stays fail-closed here.
      if (current.typeParameters.isNotEmpty) return;
      names.add(current.cleanName);
      for (final child in current.directSubTypes) {
        walk(child);
      }
    }

    // A leaf cannot see its siblings through `directSubTypes`; walking from
    // the hierarchy root is what makes a `List<Sibling>` field resolve. When
    // [node] IS the root (`node.root == null`, or a self-referential root),
    // the two walks would traverse the same subtree and double every name in
    // the set, so the second walk is guarded away.
    final root = node.root;
    if (root != null && root != node) walk(root);
    walk(node);
    return names;
  }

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
        elementShape: _shapeOfType(
          element,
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
          element,
          known: known,
          typeParams: typeParams,
          enumTypes: field.enumElementTypes,
        ),
      );
    }
    if (base.startsWith('Map<') && base.endsWith('>')) {
      final arguments = _splitArguments(base.substring(4, base.length - 1));
      final value = arguments.length == 2 ? _strip(arguments[1]) : 'Object?';
      return _FieldType(
        _Shape.map,
        inner: value,
        elementShape: _shapeOfType(
          value,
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
    return _Shape.scalar;
  }

  // ── Formatting helpers ───────────────────────────────────────────

  /// A single-quoted Dart string literal for [value].
  ///
  /// A field name may contain `$` (a legal identifier character, zorphy#534);
  /// escaped here so every wire key and pointer this emitter writes — field
  /// read (`raw['<name>']`), map write, set membership — stays one literal
  /// rather than an interpolation.
  static String _literal(String value) =>
      "'${value.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll(r'$', r'\$')}'";

  /// A Dart set literal `<String>{...}` of [values] as quoted strings, for the
  /// strict-mode declared-field membership test (issue #384).
  static String _literalSet(Iterable<String> values) =>
      '<String>{${values.map(_literal).join(', ')}}';

  static String _local(BoundaryField field) => '_${field.name}';

  /// The zero-argument static that evaluates each declared default of [own].
  ///
  /// Splitting the default out of `fromWire`'s body is what makes it
  /// collision-free: a static method has no decoder parameters and no decode
  /// locals, so an identifier in the default resolves exactly as the spec's
  /// library resolved it (review finding on #1022). The method is generic
  /// exactly over the field type's type parameters, so a `List<T>` default
  /// keeps its element type without a static referencing the class's `T`.
  List<Method> _defaultMethods(ZorphyNodeIr node, List<BoundaryField> own) {
    if (!node.isConcreteLeaf) return const [];
    final typeParams = node.typeParameters.isNotEmpty
        ? _bareNames(node.typeParameters)
        : const <String>[];
    final names = _defaultMethodNames(own);
    return [
      for (final field in own)
        if (field.defaultValue != null)
          Method((m) {
            m
              ..name = names[field.name]!
              ..static = true
              ..returns = referType(
                field.isNullable ? '${field.baseType}?' : field.baseType,
              )
              ..body = Code('return ${field.defaultValue};');
            for (final parameter in typeParams) {
              if (_mentionsName(field.baseType, parameter)) {
                m.types.add(refer(parameter));
              }
            }
          }),
    ];
  }

  /// The helper name per defaulted field of [own], unique among the class's
  /// generated names and never spelled inside a default expression (a
  /// self-reference would not resolve).
  static Map<String, String> _defaultMethodNames(List<BoundaryField> own) {
    final taken = <String>{for (final field in own) field.name};
    final names = <String, String>{};
    for (final field in own) {
      final defaultValue = field.defaultValue;
      if (defaultValue == null) continue;
      var name = '_zorphyDefault_${field.name}';
      while (taken.contains(name) || _mentionsName(defaultValue, name)) {
        name = '${name}_';
      }
      taken.add(name);
      names[field.name] = name;
    }
    return names;
  }

  /// Whether [source] spells [name] as one identifier token.
  static bool _mentionsName(String source, String name) =>
      RegExp('(^|[^A-Za-z0-9_\$])${RegExp.escape(name)}([^A-Za-z0-9_\$]|\$)')
          .hasMatch(source);

  /// The bare names of [typeParameters] (`T extends num` -> `T`), in order.
  static List<String> _bareNames(List<String> typeParameters) => [
    for (final parameter in typeParameters)
      parameter.split(' extends ').first.trim(),
  ];

  /// The [TypeReference] re-declaring one type parameter on a static method,
  /// carrying its bound (`T extends num`) so the re-declaration satisfies the
  /// class's own bound.
  static TypeReference _genericParameterSpec(String parameter) {
    final separator = parameter.indexOf(' extends ');
    if (separator == -1) {
      return TypeReference((t) => t..symbol = parameter.trim());
    }
    final name = parameter.substring(0, separator).trim();
    final bound = parameter.substring(separator + ' extends '.length).trim();
    return TypeReference((t) {
      t.symbol = name;
      t.bound = referType(bound);
    });
  }

  /// The parameterized type a generic node's boundary result carries
  /// (`CreateParams<T, U>`), or the bare [node] name for a non-generic one.
  static String _resultType(ZorphyNodeIr node, Iterable<String> typeParams) =>
      typeParams.isEmpty
      ? node.cleanName
      : '${node.cleanName}<${typeParams.join(', ')}>';

  /// The `toWire` encoder parameter name for type parameter [parameter].
  static String _encoderName(String parameter) => 'encode$parameter';

  /// The type-parameter names a node's `toWire` ENCODER parameters are named
  /// after, one per entry of `node.typeParameters`.
  ///
  /// `toWire` overrides the parent's `toWire`, and Dart requires an overriding
  /// method's NAMED optional parameters to keep the overridden method's names.
  /// A node may RENAME an inherited type parameter — `$Envelope<T>` with a
  /// `$Closed<U>` variant — so naming the encoder after the node's LOCAL
  /// spelling (`encodeU`) makes the override invalid:
  ///
  ///     'Closed.toWire' (... Function(U ...)? encodeU ...) isn't a valid
  ///     override of 'Envelope.toWire' (... Function(U ...)? encodeT ...)
  ///
  /// The name is therefore anchored at the hierarchy ROOT's declaration, which
  /// is also what `PolymorphicClassEmitter._superTypeName` reads for the
  /// `extends` clause (`Closed<U> extends Envelope<U>` — the bindings are
  /// positional), while the parameter's TYPE keeps the node's own spelling. A
  /// parameter the root does not declare (a node adding its own) keeps its
  /// local name: an overriding method MAY add optional named parameters.
  static List<String> _encoderAnchoredNames(ZorphyNodeIr node) {
    final own = _bareNames(node.typeParameters);
    final root = node.superTypes.isEmpty ? node : node.superTypes.last;
    final anchored = _bareNames(root.typeParameters);
    return [
      for (var i = 0; i < own.length; i++)
        i < anchored.length ? anchored[i] : own[i],
    ];
  }

  /// The `fromWire` decoder parameter name for type parameter [parameter].
  static String _decoderName(String parameter) => 'decode$parameter';

  /// `$`/`$$` are generator declaration prefixes, never Dart identifiers.
  static String _strip(String type) => type.trim().replaceAll(r'$', '');

  /// Splits `A, B<C, D>` into `['A', 'B<C, D>']` on top-level commas.
  static List<String> _splitArguments(String input) {
    final out = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      if (char == '<' || char == '(' || char == '[') depth++;
      if (char == '>' || char == ')' || char == ']') depth--;
      if (char == ',' && depth == 0) {
        out.add(input.substring(start, i));
        start = i + 1;
      }
    }
    if (start < input.length) out.add(input.substring(start));
    return out;
  }

  // ── Helper specs ─────────────────────────────────────────────────

  static Method _describeHelper() => Method((m) {
    m
      ..name = '_boundaryDescribe'
      ..returns = refer('String')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..body = Code('''
if (value == null) return 'null';
final text = value.toString();
final clipped = text.length > 60 ? '\${text.substring(0, 60)}…' : text;
return '\${value.runtimeType} ("\$clipped")';''');
  });

  static Method _prefixHelper() => Method((m) {
    m
      ..name = '_boundaryPrefix'
      ..returns = refer('List<FieldViolation>')
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      ..requiredParameters.add(_param('path', 'String'))
      ..body = Code('''
return violations
    .map(
      (violation) => FieldViolation(
        path: path + violation.path,
        expected: violation.expected,
        actual: violation.actual,
        code: violation.code,
      ),
    )
    .toList();''');
  });

  static Method _asHelper() => Method((m) {
    m
      ..name = '_boundaryAs'
      ..types.add(refer('T'))
      ..returns = refer('T?')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..requiredParameters.add(_param('path', 'String'))
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      ..body = Code('''
if (value is T) return value;
violations.add(
  FieldViolation(
    path: path,
    expected: '\$T',
    actual: _boundaryDescribe(value),
  ),
);
return null;''');
  });

  static Method _objectHelper() => Method((m) {
    m
      ..name = '_boundaryObject'
      ..returns = refer('Map<String, Object?>?')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..requiredParameters.add(_param('path', 'String'))
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      // Only a genuine `Map<String, Object?>` is accepted. A map with non-String
      // keys (`{1: 'a'}`) is NOT coerced via `'$key'` — that silently invents
      // string keys and hides corruption — it becomes a `FieldViolation`, the
      // same way `_boundaryAs` reports a scalar type mismatch.
      ..body = Code('''
if (value is Map<String, Object?>) return value;
violations.add(
  FieldViolation(
    path: path,
    expected: 'Map<String, Object?>',
    actual: _boundaryDescribe(value),
  ),
);
return null;''');
  });

  static Method _listHelper() => Method((m) {
    m
      ..name = '_boundaryList'
      ..returns = refer('List<Object?>?')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..requiredParameters.add(_param('path', 'String'))
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      ..body = Code('''
if (value is List<Object?>) return value;
if (value is List) return List<Object?>.of(value);
violations.add(
  FieldViolation(
    path: path,
    expected: 'List<Object?>',
    actual: _boundaryDescribe(value),
  ),
);
return null;''');
  });

  /// Adds one decoded element to a `Set`, making a duplicate a NAMED violation
  /// under strict mode (issue #1024) instead of a silent cardinality loss.
  ///
  /// `Set.add` returns `false` exactly when the value was already present, so
  /// the check needs no second lookup. Tolerant mode keeps the dedup
  /// semantics the wire always had: the duplicate is dropped, not an error.
  static Method _setAddHelper() => Method((m) {
    m
      ..name = '_boundarySetAdd'
      ..types.add(refer('T'))
      ..returns = refer('void')
      ..requiredParameters.addAll([
        _param('target', 'Set<T>'),
        _param('value', 'T'),
        _param('path', 'String'),
        _param('violations', 'List<FieldViolation>'),
        _param('strict', 'bool'),
      ])
      ..body = Code('''
if (target.add(value)) return;
if (!strict) return;
violations.add(
  FieldViolation(
    path: path,
    expected: 'unique Set<T> element',
    actual: _boundaryDescribe(value),
    code: 'duplicateElement',
  ),
);''');
  });

  static Method _doubleHelper() => Method((m) {
    m
      ..name = '_boundaryDouble'
      ..returns = refer('double?')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..requiredParameters.add(_param('path', 'String'))
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      // A JSON payload spells 1.0 as `1`, so an `int` IS a legal double.
      ..body = Code('''
if (value is double) return value;
if (value is num) return value.toDouble();
violations.add(
  FieldViolation(
    path: path,
    expected: 'double',
    actual: _boundaryDescribe(value),
  ),
);
return null;''');
  });

  static Method _dateTimeHelper() => Method((m) {
    m
      ..name = '_boundaryDateTime'
      ..returns = refer('DateTime?')
      ..requiredParameters.add(_param('value', 'Object?'))
      ..requiredParameters.add(_param('path', 'String'))
      ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
      ..body = Code('''
if (value is DateTime) return value;
if (value is String) {
  final parsed = DateTime.tryParse(value);
  if (parsed != null) return parsed;
}
violations.add(
  FieldViolation(
    path: path,
    expected: 'DateTime (ISO-8601 String)',
    actual: _boundaryDescribe(value),
  ),
);
return null;''');
  });

  static Parameter _param(String name, String type) => Parameter((p) {
    p
      ..name = name
      ..type = referType(type);
  });
}

/// The classification of one declared field type.
final class _FieldType {
  final _Shape shape;

  /// The element value type for `list`/`map`, the base type otherwise.
  final String inner;

  /// For `list`/`map`: the shape of the element, resolved against the
  /// hierarchy's known node names so a `List<Sibling>` recurses.
  final _Shape elementShape;

  const _FieldType(
    this.shape, {
    this.inner = '',
    this.elementShape = _Shape.scalar,
  });
}
