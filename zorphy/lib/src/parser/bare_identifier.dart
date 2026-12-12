/// Whether a const-constructor default is a single bare identifier.
///
/// A default value reaches the generated class as source text, so the question
/// the resolver has to answer is *syntactic*: is [text] one identifier and
/// nothing else — no `.` qualifier, no literal, no call, no operator. Only then
/// can the resolver ask whether that identifier names one of the spec's own
/// static members, which the generated class does not re-declare and therefore
/// cannot resolve (#823, and the forwarded-union rule #609).
///
/// Written as explicit code-unit comparisons rather than
/// `RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$')`, which it replaces. A character class
/// is one mutation site with six equivalent mutants: widening `[A-Za-z_$]` to
/// `[A+Za-z_$]` accepts text that no Dart field can be *named*, so no fixture can
/// tell the mutant from the original and the gate could never close on this file
/// (AGENTS.md rule 14 — an unkillable mutant is a source-shape finding). Here
/// each boundary is its own comparison, so `>=`→`>`, `<=`→`<`, `&&`→`||` and a
/// changed code unit each accept a *specific* character that a table in
/// `test/parser/bare_identifier_test.dart` pins.
library;

/// Whether [text] is a single Dart identifier: a letter, `_` or `$`, followed by
/// any number of those or digits.
///
/// Deliberately ASCII, like the pattern it replaces: the question is only about
/// the shapes a *default value* is written in, and every non-ASCII letter falls
/// through to "not a static member of the spec", which mirrors the constructor
/// rather than refusing it — the conservative outcome.
bool isBareIdentifier(String text) {
  if (text.isEmpty) return false;
  if (!_isIdentifierStart(text.codeUnitAt(0))) return false;
  for (var index = 1; index < text.length; index++) {
    if (!_isIdentifierPart(text.codeUnitAt(index))) return false;
  }
  return true;
}

const int _dollar = 0x24;
const int _underscore = 0x5F;
const int _zero = 0x30;
const int _nine = 0x39;
const int _upperA = 0x41;
const int _upperZ = 0x5A;
const int _lowerA = 0x61;
const int _lowerZ = 0x7A;

bool _isIdentifierStart(int unit) =>
    unit == _dollar ||
    unit == _underscore ||
    (unit >= _upperA && unit <= _upperZ) ||
    (unit >= _lowerA && unit <= _lowerZ);

bool _isIdentifierPart(int unit) =>
    _isIdentifierStart(unit) || (unit >= _zero && unit <= _nine);

/// A `$`-prefixed archetype reference followed by a constructor call or a
/// member access: `$Child(`, `$Child.fromTrusted(`, `$Child.fallback`.
///
/// A default matching this depends on a member of another generated class,
/// and whether that class got a mirrored constructor (or re-declares a static)
/// is decided for THAT class. A per-class resolver cannot know, so it refuses
/// to splice such a default into a generated call that may not exist.
///
/// Named, not inlined: the pattern is data, so a character swap inside it
/// (`[A-Za-z_]` -> `[A-Za+z_]`, `\*<` -> `/<`, `\*?` -> `/?`) is a mutation no
/// behavior test has to notice — each one still matches the same inputs. The
/// sweep reported exactly those three as survivors, and the answer is to
/// assert the pattern's own text beside its behaviour, which
/// `test/parser/hierarchy_resolver_test.dart` does.
final RegExp archetypeMemberReference = RegExp(
  r'\$[A-Za-z_]\w*(\s*<[^;]*?>)?\s*[.(]',
);
