part of '../intent_emitter.dart';

/// The encode-side recursion guard, as emitted source (issue #384).
const String _depthGuard =
    "if (depth > maxDepth) { throw StateError('max_depth_exceeded: "
    "depth \$depth > maxDepth \$maxDepth while encoding \$intentName'); }";

extension _IntentPayloadHelpers on IntentEmitter {
  /// The `toWire` payload entries after the discriminator: each field goes
  /// through the codec's shared encode seam so an enum writes its NAME (and a
  /// collection of enums maps each element to its name) instead of leaving a
  /// raw `Enum` for `jsonEncode` to choke on.
  ///
  /// [typeParams] are the node's type parameters: a `T` payload field routes
  /// through the caller's `encodeT` callback (criterion 3 of #1115), exactly
  /// as the generated boundary codec does. [encoderNames] maps each local
  /// parameter name to the name its encoder was EMITTED under (anchored at the
  /// hierarchy root, see `_encoderAnchoredNames`) so the forwarding reads the
  /// parameter that actually exists.
  String _payloadEntries(
    List<ZorphyFieldIr> payload,
    List<String> typeParams,
    Map<String, String> encoderNames,
  ) => payload.where((field) => !field.isIgnored).map((field) {
    final wireExpr = _codec.wireExpression(
      _boundaryField(field),
      known: _knownNodes,
      typeParams: typeParams.toSet(),
      encoders: typeParams,
      encoderNames: encoderNames,
    );
    final key = dartStringLiteral(field.wireName ?? field.name);
    // #1451: honor `@ZorphyField(includeIfNull: false)` — omit the key
    // when a nullable field is null instead of emitting `null` as the
    // value (issue #1451: the emitter ignored the flag and leaked a null
    // key into the wire map).
    if (field.includeIfNull == false && field.isNullable) {
      return ', if (this.${field.name} != null) $key: $wireExpr';
    }
    return ', $key: $wireExpr';
  }).join();

  /// The `intentDigest` field map body (`{...}`) — the [toWireMethod] payload
  /// minus the discriminator, restricted to the fields that make up the
  /// intent's durable IDENTITY (zorphy#1273): [ZorphyNodeIr.digests] drops
  /// ignored fields, `@ZorphyField(includeInDigest: false)` fields and any
  /// field outside a declared `@ZorphyIntent(identity: […])`. The wire payload
  /// is deliberately NOT narrowed: an excluded field still round-trips for
  /// crash recovery. Each key is escaped through [dartStringLiteral] so a
  /// `$`-bearing name stays one literal (zorphy#534).
  ///
  /// No caller encoder exists on this path (`intentDigest()` takes no
  /// arguments), so a type-parameter field contributes its
  /// encoder-independent wire form; see `_intentDigestMethod`'s contract.
  String _digestEntries(ZorphyNodeIr node, List<ZorphyFieldIr> payload) =>
      '{${payload.where(node.digests).map((field) => '${dartStringLiteral(field.wireName ?? field.name)}: '
          '${_codec.wireExpression(_boundaryField(field), recursion: '', known: _knownNodes)}').join(', ')}}';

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

  /// The snapshot expression for a declared collection field
  /// (`List<String>.unmodifiable`, `Map<String, int>.unmodifiable`, …), or
  /// `null` when [field] is not a `List`/`Set`/`Map`.
  ///
  /// The same policy `polymorphic_class_emitter/class_field_helpers.dart`
  /// applies to every other archetype's `fromTrusted` (#1040, #1137): the outer
  /// nullable suffix is dropped (an inner `?` belongs to the element type and
  /// must survive), the element arguments are kept verbatim, and the
  /// `$`-prefix is already lowered by [_dartType]. An intent has its own
  /// constructor seam, so it restates the rule rather than reaching into the
  /// other emitter's private helper.
  String? _intentCollectionSnapshot(ZorphyFieldIr field) {
    final bare = _stripQuestionMark(_dartType(field)).trim();
    if (bare.startsWith('List<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    if (bare.startsWith('Set<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    if (bare.startsWith('Map<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    return null;
  }

  /// Strips the `$`/`$$` generator prefix from a type's source [text]
  /// (issue #600) wherever it introduces a generated class reference — at the
  /// start of the type or of any type argument — while leaving a `$` that is a
  /// genuine identifier character inside a name untouched (issue #606 review).
  String _stripGeneratorPrefix(String text) {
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
