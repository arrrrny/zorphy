/// Nested-seed helpers: contract detection, argument splitting and parameters.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

/// Whether [type] names a contract whose `MockData` this run emits, so the
/// field can seed by recursion into it.
///
/// Two shapes qualify: a BARE `$`-declared contract reference (`$Child`),
/// and a CONCRETE generated class of this hierarchy (a union root's sealed
/// class, `BrowserLoadPhase`) recorded in [_knownContracts] (zorphy#1073).
/// The latter is the field's declared type when the author writes the
/// generated class instead of the `$` contract, and its `<Name>MockData` is
/// emitted by the same call, so naming it always compiles.
///
/// `$Box<int>` is excluded on purpose: a node whose declaration carries type
/// parameters is skipped by [emit]/[emitForNode], so naming `BoxMockData`
/// would reference a class that does not exist — source that does not
/// compile, which is exactly what the `null` rule exists to prevent.
///
/// `$Child Function()` is excluded for the same reason: it STARTS with `$`
/// but is a callback type, not a contract reference, and interpolating it
/// yields `Child Function()MockData` — not Dart. Only an identifier after
/// the marker is a contract.

/// A `$` marker followed by exactly one Dart identifier: `$Child`, `$_Node`.
final RegExp _bareContractReference = RegExp(r'^\$[A-Za-z_][A-Za-z0-9_]*$');

/// The index of the first top-level comma in a type-argument list, or `-1`.
int _topLevelComma(String args) {
  var depth = 0;
  for (var i = 0; i < args.length; i++) {
    final char = args[i];
    if (char == '<') depth++;
    if (char == '>') depth--;
    if (char == ',' && depth == 0) return i;
  }
  return -1;
}

/// Wraps already-rendered Dart source as a code_builder expression.
///
/// The one seam where this emitter hands pre-rendered text to the pipeline:
/// an arithmetic seed is an operator tree over both a caller-supplied
/// [Expression] and a generated constant, and rendering that tree as source
/// keeps ONE formatting authority (the [ZorphyEmitter] that formats the whole
/// method body) instead of building a parallel AST per operator.
Expression _code(String source) => CodeExpression(Code(source));

/// [expression] as Dart source, through code_builder's own emitter.
String _render(Expression expression) =>
    expression.accept(DartEmitter()).toString();

/// `{int seed = 0}` — the one parameter `validMap` takes.
Parameter _seedParameter() => Parameter((p) {
  p
    ..name = 'seed'
    ..named = true
    ..type = referType('int')
    ..defaultTo = const Code('0');
});

/// `{int depth = 0}` — the internal nesting counter `single`/`maybeSingle`
/// carry so a cyclic contract graph terminates ([_depthGuard]).
Parameter _depthParameter() => Parameter((p) {
  p
    ..name = 'depth'
    ..named = true
    ..type = referType('int')
    ..defaultTo = const Code('0');
});

/// The generated composite key type of [node]'s hierarchy, or `null` for a
/// scalar identity (zorphy#997).
String? _compositeKeyType(ZorphyNodeIr node) =>
    node.principalKeyFields.length > 1
    ? '${(node.root ?? node).cleanName}Key'
    : null;

/// `{ListingKey? key}` — pins the whole identity of a seeded composite-key
/// entity, so a test can construct one with an exact key instead of
/// guessing which seed produced it.
Parameter _keyParameter(String keyType) => Parameter((p) {
  p
    ..name = 'key'
    ..named = true
    ..type = referType('$keyType?');
});

/// How many nested `<Clean>MockData.single` calls one seed may chain.
///
/// A number, not a graph analysis: the per-field seeder sees a
/// [ZorphyFieldIr] and nothing else, and the node a field names may live in a
/// hierarchy [emit] never walked, so a cycle cannot be detected where the
/// seed is rendered. The cap is the local answer — deep enough that no honest
/// contract graph (a versioned aggregate of value objects) reaches it, and
/// reached by every cyclic one.
const int _maxNestedSeedDepth = 8;

/// The first statement of every `single()` that can recurse: the nesting cap.
///
/// Refusing here is what turns a cyclic graph's `StackOverflowError` — which
/// no assertion can record, and which `list()`, `validMap()` and
/// `corruptMaps()` all inherit — into a documented [UnsupportedError]. The
/// wording is deliberately NOT the unseedable-field one: this is a cycle, not
/// a type outside the surface, and a golden that reads the emitted source for
/// the latter must not see it here.
Code _depthGuard(ZorphyNodeIr node) => Code(
  'if (depth > $_maxNestedSeedDepth) { '
  "throw UnsupportedError('${MockFixtureEmitter.mockDataName(node)} cannot seed a cyclic "
  'contract graph: the nested chain is deeper than '
  "$_maxNestedSeedDepth levels'); }",
);

/// Whether [node]'s `single()` can recurse into a sibling `MockData`, and so
/// needs [_depthGuard] at all.
///
/// A node with no `$`-contract in its payload constructs a finite value, so a
/// guard there would be dead code — and it would put the cap's message into
/// source that can never reach it. Every node ON a cycle has a nested carrier
/// by definition, so leaving the guard off the others still terminates every
/// cycle: the chain cannot advance without passing through one.
bool _seedsNested(MockFixtureEmitter emitter, ZorphyNodeIr node) =>
    MockFixtureEmitter.payloadFields(node).any(
      (field) =>
          _namesZorphyType(field.type) ||
          _namesKnownContract(emitter, field.type),
    );

/// Whether [type] names a node this run emits (beside a `$` marker), so a
/// self-reference through it still needs the depth guard.
bool _namesKnownContract(MockFixtureEmitter emitter, String type) {
  for (final match in RegExp('[A-Za-z_][A-Za-z0-9_]*').allMatches(type)) {
    final name = match.group(0);
    if (emitter._knownContracts.contains(name) ||
        emitter._interfaceContracts.containsKey(name)) {
      return true;
    }
  }
  return false;
}

extension _MockSeedHelpers on MockFixtureEmitter {
  /// The CONCRETE class whose `<Name>MockData` seeds [type], or `null` when
  /// [type] is not seedable by recursion.
  ///
  /// Three names resolve: a BARE `$` contract (`$Child` → `Child`), a
  /// generated class of this run ([_knownContracts]), and a directly
  /// implemented interface registered by the composer
  /// ([_interfaceContracts], arrrrny/zorphy#1238) → its union root. The
  /// interface's seed is the ROOT's, because `<Interface>MockData` does not
  /// exist and the root's MockData is assignable to the interface the root
  /// implements.
  String? _contractSeedType(String type) {
    if (_bareContractReference.hasMatch(type)) return concreteTypeName(type);
    if (_knownContracts.contains(type)) return type;
    return _interfaceContracts[type];
  }

  bool _isSeedableContract(String type) => _contractSeedType(type) != null;

  /// Whether [type] is an enum the resolver recorded as a collection element
  /// or value of [field].
  ///
  /// A collection element's IR is synthesized from the type argument, so
  /// [ZorphyFieldIr.isEnum] is false there and
  /// [ZorphyFieldIr.enumElementTypes] is the only place the fact is recorded.
  /// It must win over name-based contract matching for the same reason the
  /// field-level enum check does: a shared clean name would otherwise emit
  /// `<Name>MockData` where `values[...]` is the only correct seed.
  bool _isEnumElement(ZorphyFieldIr field, String type) =>
      field.enumElementTypes.contains(_bareType(type));

  /// `'<Child>MockData.single(seed: …, depth: depth + 1)'` — the nested seed for
  /// a REQUIRED carrier, which cannot express the refusal as a `null`.
  String _nestedSingleCall(
    String bare,
    Expression seed,
    String depthExpression,
  ) =>
      '${concreteTypeName(_contractSeedType(bare) ?? bare)}MockData.single'
      '(seed: ${_render(seed)}, depth: $depthExpression)';

  /// `'<Child>MockData.maybeSingle(seed: …, depth: depth + 1)'` — the nested seed
  /// for a carrier that can express the refusal as a `null` (a nullable field,
  /// a collection element or value).
  String _nestedMaybeCall(
    String bare,
    Expression seed,
    String depthExpression,
  ) =>
      '${concreteTypeName(_contractSeedType(bare) ?? bare)}MockData.maybeSingle'
      '(seed: ${_render(seed)}, depth: $depthExpression)';
}
