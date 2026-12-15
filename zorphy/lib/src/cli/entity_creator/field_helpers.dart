part of '../entity_creator.dart';

String _insertFields(
  String content,
  String className,
  List<FieldDefinition> fields,
) {
  // Allow an optional `extends` / `implements` clause between the class name
  // and the body brace — a scaffold created with `extends:` emits
  // `abstract class $Admin implements $User {`, which the old `name\s*{`
  // pattern rejected with "Could not find class definition".
  final classPattern = RegExp(r'abstract class \$+' + className + r'\b[^{]*\{');
  final classMatch = classPattern.firstMatch(content);

  if (classMatch == null) {
    throw Exception('Could not find class definition');
  }

  final lastFieldPattern = RegExp(r'^\s*\S+\s+get\s+\w+;', multiLine: true);
  final allMatches = lastFieldPattern.allMatches(content).toList();

  int insertPosition;
  if (allMatches.isEmpty) {
    // No field getter to anchor on: insert at the top of the class body,
    // right after the opening brace the class pattern matched.
    insertPosition = classMatch.end;
  } else {
    insertPosition = allMatches.last.end;
  }

  if (fields.isEmpty) return content;

  final fieldInsertions = EntityTemplateGenerator.generateFieldInsertions(
    fields,
  );
  return content.substring(0, insertPosition) +
      '\n$fieldInsertions' +
      content.substring(insertPosition);
}

/// Split a `Name:wireValue` subtype spec at the FIRST colon only — the wire
/// value itself may contain colons (e.g. "Product:urn:product" → name
/// "Product", value "urn:product").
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
