part of '../entity_creator.dart';

/// Name-formatting helpers shared across the `entity_creator` library
/// (issue #1581): class-name casing, snake_case, identifier validity and
/// quote handling — pure top-level helpers, moved out of
/// `field_helpers.dart` under the #1581 LOC ceiling. Pure relocation.
String _formatClassName(String name) {
  final n = name.replaceAll('\$', '');
  final parts = n.split(RegExp(r'[_\s\-]+'));
  return parts
      .map((part) {
        if (part.isEmpty) return '';
        return part[0].toUpperCase() + part.substring(1);
      })
      .join('');
}

/// Dart reserved words — a member named after any of these would not compile.
const Set<String> _dartKeywords = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
};

/// True when [name] can be used as a Dart identifier (valid characters and
/// not a reserved word).
bool _isValidDartIdentifier(String name) {
  if (name.isEmpty) return false;
  if (_dartKeywords.contains(name)) return false;
  return RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$').hasMatch(name);
}

String _toSnakeCase(String text) {
  final camel = _formatClassName(text);
  return camel.replaceAllMapped(RegExp(r'[A-Z]'), (match) {
    final char = match.group(0)!;
    final index = match.start;
    return (index == 0) ? char.toLowerCase() : '_${char.toLowerCase()}';
  });
}

/// Whether [s] is wrapped in matching single or double quotes.
bool _isQuoted(String s) =>
    s.length >= 2 &&
    ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'")));

String _unquote(String s) => s.substring(1, s.length - 1);
