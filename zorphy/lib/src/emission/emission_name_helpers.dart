/// Small name-normalization helpers shared by the IR-native emitters.
///
/// Both the lens surface and the JSON-Pointer resolver strip the synthesized
/// v3 `$` prefix from types and PascalCase field names. Keeping the helpers in
/// one internal library means the two copies cannot drift (review finding on
/// #239).
library;

export '../utils/string_utils.dart' show dartStringContents, dartStringLiteral;

import 'package:code_builder/code_builder.dart';

import '../parser/polymorphic_ir.dart';

/// [value] as a non-raw Dart string-literal [Expression] with `$` and `\`
/// escaped.
///
/// `literalString(value)` alone leaves `$` live (zorphy#534/#1518), so a
/// `$`-bearing field name would interpolate; `raw: true` fixes that but as a
/// raw literal (`r'$price'`), which the #534 contract pins as the escaped form
/// (`'\$price'`) and which rewrites every ordinary name (`r'Greeting'`).
/// Pre-escaping `\` and `$` and letting code_builder escape quotes/newlines
/// keeps ordinary strings byte-identical and `$`-bearing names escaped.
Expression escapedStringLiteral(String value) => literalString(
  value.replaceAll(r'\', r'\\').replaceAll(r'$', r'\$'),
  raw: false,
);

/// The key [node] is stored and looked up under in the composer's and the
/// emitters' maps: `qualifiedName` (`libraryUri#ClassName`, unique per
/// library) when the IR carries one — the resolver always does — and
/// `className` otherwise, for a hand-built node whose `qualifiedName` is empty.
///
/// Every map that can hold two nodes with the same clean name must be keyed by
/// this, or the two nodes collapse into one entry and the last writer wins
/// (arrrrny/zorphy#1447). Build and read sites must both use this helper so a
/// hand-built IR (empty `qualifiedName`) still resolves through the
/// `className` fallback.
String nodeMapKey(ZorphyNodeIr node) =>
    node.qualifiedName.isEmpty ? node.className : node.qualifiedName;

/// Strips the v3 synthesized `$` prefix from a type or class name.
String concreteTypeName(String type) => type.replaceAll(r'$', '');

/// Upper-cases the first character of [name] (a PascalCase helper).
String pascalCase(String name) =>
    name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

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
