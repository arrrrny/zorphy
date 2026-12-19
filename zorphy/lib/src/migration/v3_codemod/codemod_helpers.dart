/// Annotation and import/part scanning helpers.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Whether [declaration] carries [name], v2 or v3, prefixed or not.
bool _hasAnnotation(AnnotatedNode declaration, String name) {
  for (final meta in declaration.metadata) {
    if (_annotationName(meta) == name) return true;
  }
  return false;
}

/// Whether [declaration] carries any zorphy archetype annotation, v2 or v3.
bool _hasArchetypeAnnotation(AnnotatedNode declaration) {
  for (final meta in declaration.metadata) {
    if (V3Codemod.archetypeAnnotations.contains(_annotationName(meta))) {
      return true;
    }
  }
  return false;
}

/// The simple annotation name: the analyzer keeps the import prefix in
/// `Annotation.name.name` (`@z.ZorphyValue` -> `z.ZorphyValue`), and only
/// the last segment names the annotation.
String _annotationName(Annotation meta) => meta.name.name.split('.').last;

/// The declared type name of [declaration], or null for a declaration that
/// names no type (a function, a variable, a typedef).
String? _typeNameOf(CompilationUnitMember declaration) {
  if (declaration is ClassDeclaration) {
    return declaration.namePart.typeName.lexeme;
  }
  if (declaration is ClassTypeAlias) return declaration.name.lexeme;
  if (declaration is EnumDeclaration) {
    return declaration.namePart.typeName.lexeme;
  }
  if (declaration is MixinDeclaration) return declaration.name.lexeme;
  return null;
}

/// `import` and `export` URIs of [unit].
List<String> _importedUris(CompilationUnit unit) {
  final uris = <String>[];
  for (final directive in unit.directives) {
    if (directive is ImportDirective) {
      final uri = directive.uri.stringValue;
      if (uri != null) uris.add(uri);
    } else if (directive is ExportDirective) {
      final uri = directive.uri.stringValue;
      if (uri != null) uris.add(uri);
    }
  }
  return uris;
}

/// `part` and `part of` URIs of [unit].
List<String> _partUris(CompilationUnit unit) {
  final uris = <String>[];
  for (final directive in unit.directives) {
    StringLiteral? literal;
    if (directive is PartDirective) literal = directive.uri;
    if (directive is PartOfDirective) literal = directive.uri;
    final uri = literal?.stringValue;
    if (uri != null) uris.add(uri);
  }
  return uris;
}
