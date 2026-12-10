/// Small name-normalization helpers shared by the IR-native emitters.
///
/// Both the lens surface and the JSON-Pointer resolver strip the synthesized
/// v3 `$` prefix from types and PascalCase field names. Keeping the helpers in
/// one internal library means the two copies cannot drift (review finding on
/// #239).
library;

/// Strips the v3 synthesized `$` prefix from a type or class name.
String concreteTypeName(String type) => type.replaceAll(r'$', '');

/// Upper-cases the first character of [name] (a PascalCase helper).
String pascalCase(String name) =>
    name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

/// [value] as a single-quoted Dart string literal.
///
/// A field name is a legal Dart identifier, so it may contain a `$` (a `$price`
/// or `$$all` field, zorphy#534). Spliced raw into `'…'` it opens an
/// interpolation and the emitted class does not compile (`Expected an
/// identifier` / `Undefined name 'all'`), so every emitter that writes a field
/// name into generated source goes through this helper. Backslash and `'` are
/// escaped as well, so the same helper covers any punctuation a name can carry.
String dartStringLiteral(String value) => "'${dartStringContents(value)}'";

/// [value] escaped for the inside of a single-quoted Dart string literal, with
/// no surrounding quotes — for a caller that composes a larger literal itself
/// (`toString`'s `'<name>: $<getter>'` label, whose value slot is a real
/// interpolation).
String dartStringContents(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll("'", "\\'")
    .replaceAll(r'$', r'\$');

/// Allocates the JSON-Pointer constant name for each of [fieldNames], declared
/// on a class named [className] whose own members are [memberNames].
///
/// The spelling is `<field>Pointer`, prefixed with `_` until it collides with
/// neither a class member, the class ITSELF (`FooPointer` declaring a constant
/// `FooPointer` for its `Foo` field is a member named like its enclosing class,
/// which Dart rejects) nor an earlier allocation — so a payload field literally
/// named `<x>Pointer` cannot clash with `<x>`'s constant (review findings on
/// arrrrny/zorphy#803). The map is deterministic in [fieldNames] order, so the
/// resolver, lens, descriptor and codec emitters that share a node and pass the
/// same member/field/class names all reference the SAME declared name.
Map<String, String> allocatePointerConstNames(
  Iterable<String> memberNames,
  Iterable<String> fieldNames,
  String className,
) {
  final taken = <String>{...memberNames, className};
  final result = <String, String>{};
  for (final name in fieldNames) {
    var candidate = '${name}Pointer';
    while (taken.contains(candidate)) {
      candidate = '_$candidate';
    }
    taken.add(candidate);
    result[name] = candidate;
  }
  return result;
}
