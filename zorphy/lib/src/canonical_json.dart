/// The canonical JSON type allowlist (L0-002), shared by every consumer.
///
/// Both the Layer 0 [ZorphyArchetypeValidator] (`lib/validator.dart`) and the
/// generation-time `HierarchyResolver` (`lib/src/parser/hierarchy_resolver.dart`)
/// must agree on which `@ZorphyIntent` field types have a canonical JSON form —
/// the whole point of Layer 0 is that it matches the generator. Keeping the set
/// and its predicate here, in one place, is what stops the two copies from
/// drifting the moment either side edits.
library;

/// The canonical JSON scalar type names an `@ZorphyIntent` field may carry.
///
/// Containers are decided structurally by [hasCanonicalJsonForm] (a `Map` must
/// have a `String` key, a `List`/`Iterable` exactly one argument), and
/// `Object?` is the JSON value type: legal as a type argument, never as the
/// field's own type.
const canonicalJsonTypeNames = <String>{
  'bool',
  'int',
  'double',
  'num',
  'String',
  // #1435: `Duration` (int microseconds) and `Uri` (String) carry canonical
  // boundary wire codecs (#1115), so they are encodable intent-field types
  // like the scalar types above. Kept in lockstep with `_intentEncodability`
  // in the hierarchy resolver so every ZORPHY_E004 path agrees.
  'Duration',
  'Uri',
  // `DateTime` has an ISO-8601 boundary codec, so it is canonical like the
  // other scalars — the generator accepts it and the validator must agree
  // (issue #1453: the validator used to reject it).
  'DateTime',
};

/// Whether [type] (source text) has a canonical JSON form an intent field can
/// be hashed as: a core scalar, or a `Map<String, V>` / `List<E>` / `Iterable<E>`
/// whose ARGUMENTS are canonical in turn.
///
/// The check recurses into type arguments (review finding on #1032): matching
/// only the base name accepted `List<dynamic>` and `Map<String, dynamic>` even
/// though `dynamic` admits any value, including instances with no JSON form.
/// `Object`/`Object?` is decided explicitly: it is the JSON value type in a
/// value position, but an intent field typed `Object?` is exactly as
/// unconstrained as `dynamic`, so it is rejected at the top level.
///
/// `dynamic` is deliberately NOT canonical anywhere (#1024): it admits any
/// value, including instances with no JSON form, so an intent field typed
/// `dynamic` cannot be hashed deterministically. It is rejected at generation
/// time (fleet rule ZFA011) instead of failing at digest time.
bool hasCanonicalJsonForm(String type) =>
    _hasCanonicalJsonForm(type.trim(), topLevel: true);

bool _hasCanonicalJsonForm(String type, {required bool topLevel}) {
  var text = type;
  if (text.endsWith('?')) text = text.substring(0, text.length - 1).trim();
  if (text == 'dynamic') return false;
  final open = text.indexOf('<');
  // #1568: an unclosed generic (`List<int`) is not canonical — once a type
  // argument opens, the closing '>' is mandatory.
  if (open >= 0 && !text.endsWith('>')) return false;
  final name = (open < 0 ? text : text.substring(0, open)).trim();
  final arguments = open < 0
      ? const <String>[]
      : splitTypeArguments(text.substring(open + 1, text.length - 1));
  if (canonicalJsonTypeNames.contains(name)) return arguments.isEmpty;
  switch (name) {
    case 'Object':
      // The JSON value type: legal in a value position (`Map<String, Object?>`,
      // `List<Object?>`), never as the intent field's own type.
      return arguments.isEmpty && !topLevel;
    case 'Map':
      // `Map<K, V>`: the key is `String`/`Object`/`Object?` and the VALUE must
      // not be a collection — the boundary codec has no Map-inside-Map wire
      // shape, so a nested collection is rejected exactly as the resolver
      // rejects it (issue #1453 reconciliation; #606/#1287).
      if (arguments.length != 2) return false;
      final key = arguments[0].trim();
      if (!const {'String', 'Object', 'Object?'}.contains(key)) return false;
      final value = arguments[1].trim();
      if (_isCollectionTypeName(value)) return false;
      return _hasCanonicalJsonForm(value, topLevel: false);
    case 'List':
      // A single-level sequence: the element must not itself be a collection
      // (no `List<List<T>>`/`List<Map<…>>`), matching the resolver.
      if (arguments.length != 1) return false;
      final element = arguments[0].trim();
      if (_isCollectionTypeName(element)) return false;
      return _hasCanonicalJsonForm(element, topLevel: false);
    case 'Iterable':
      // The resolver rejects `Iterable` outright (no Iterable wire shape), so
      // Layer 0 rejects it too, while still allowing `List<DateTime>` — the
      // DateTime allowlist must not open Iterable (finding on #1453).
      return false;
  }
  return false;
}

/// Whether [text] names a collection type (`List`/`Set`/`Map`/`Iterable`,
/// optionally generic). Used to reject nested collections, which the boundary
/// codec cannot round-trip (issue #1453).
bool _isCollectionTypeName(String text) {
  final open = text.indexOf('<');
  final name = (open < 0 ? text : text.substring(0, open)).trim();
  return const {'List', 'Set', 'Map', 'Iterable'}.contains(name);
}

/// Splits `A, B<C, D>` into `['A', 'B<C, D>']` on top-level commas.
///
/// Public on purpose: it is the depth-tracking seam [hasCanonicalJsonForm]
/// cannot observe. Every input that contains a `(` or `[` makes some argument
/// non-canonical, so a wrong depth count on those characters never changes the
/// predicate's answer from `true` to `false` — the mutation gate measured 3,316
/// fuzzed inputs over the depth alphabet with no difference at all. Rather than
/// exclude the file, the contract is stated here and asserted directly
/// (AGENTS.md rule 8, the same answer as the emitter's `callArguments(spec)`
/// seam).
List<String> splitTypeArguments(String input) {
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
