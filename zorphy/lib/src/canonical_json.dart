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
  final name = (open < 0 ? text : text.substring(0, open)).trim();
  final arguments = open < 0
      ? const <String>[]
      : splitTypeArguments(
          text.substring(
            open + 1,
            text.endsWith('>') ? text.length - 1 : text.length,
          ),
        );
  if (canonicalJsonTypeNames.contains(name)) return arguments.isEmpty;
  switch (name) {
    case 'Object':
      // The JSON value type: legal in a value position (`Map<String, Object?>`,
      // `List<Object?>`), never as the intent field's own type.
      return arguments.isEmpty && !topLevel;
    case 'Map':
      return arguments.length == 2 &&
          arguments[0].trim() == 'String' &&
          _hasCanonicalJsonForm(arguments[1], topLevel: false);
    case 'List':
    case 'Iterable':
      return arguments.length == 1 &&
          _hasCanonicalJsonForm(arguments[0], topLevel: false);
  }
  return false;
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
