/// AST carriers and the two small visitors the codemod drives.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

class _TypedefAlias {
  final List<String> parameters;
  final TypeAnnotation body;

  const _TypedefAlias(this.parameters, this.body);
}

/// One source-span replacement (`[start, end)` -> [text]).
class _Span {
  final int start;
  final int end;
  final String text;

  const _Span(this.start, this.end, this.text);
}

/// What one file contributes to the tree-wide subtype-warning scan.
///
/// [V3Codemod.archetypeFactsIn] returns it and `MigrateV3Runner` unions the
/// facts of a whole tree to scope the bare generated names to the files a
/// file can actually see, and to drop the archetypes whose emitted shape
/// permits the subtype anyway (zorphy #1015 review).
class ArchetypeFacts {
  /// Generated concrete names declared here (`$Response` -> `Response`).
  final Set<String> generatedTypes;

  /// The [generatedTypes] subset whose declaration carries `@ZorphyIntent`:
  /// an intent leaf is emitted as a plain concrete class, never `final`.
  final Set<String> intentTypes;

  /// Every top-level type name declared here, generated concrete names
  /// included, so an importer can recognise a shadowing local declaration.
  final Set<String> declaredTypes;

  /// Supertype names named by declarations carrying an archetype annotation
  /// (generated hierarchy members): these archetypes are not leaves, so v3
  /// emits them `sealed` / `abstract`, not `final`.
  final Set<String> annotatedSuperTypes;

  /// `import` / `export` URIs of this file.
  final List<String> importedUris;

  /// `part` / `part of` URIs of this file: the other files of its library.
  final List<String> partUris;

  const ArchetypeFacts({
    this.generatedTypes = const <String>{},
    this.intentTypes = const <String>{},
    this.declaredTypes = const <String>{},
    this.annotatedSuperTypes = const <String>{},
    this.importedUris = const <String>[],
    this.partUris = const <String>[],
  });
}

/// Records whether any `@JsonKey` annotation survives in a unit, so the
/// import bridger knows when the explicit `json_annotation` import is owed.
class _JsonKeyVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  // Deliberately does not descend into the annotation: an annotation's
  // children are argument expressions, and an annotation can never appear
  // inside one, so there is nothing nested to find.
  @override
  void visitAnnotation(Annotation node) {
    if (_annotationName(node) == 'JsonKey') found = true;
  }
}

/// Records whether a unit still references a symbol `json_annotation` provides,
/// so the bridger never removes an import another declaration needs.
class _JsonAnnotationSymbolVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  // An identifier has no child nodes worth descending into, so the traversal
  // driven by the parents' `visitChildren` already reaches every one.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (V3Codemod._jsonAnnotationSymbols.contains(node.name)) found = true;
  }
}

/// The v2 -> v3 rewriter.
class _CodecVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> calls = [];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    calls.add(node);
    node.visitChildren(this);
  }
}

/// Records variables whose declared type is a known zorphy type, so instance
/// calls such as `user.toJson()` can be scoped as tightly as static ones and
/// a typed instance's `codec.fromJson(...)` can be rewritten to the static
/// `Type.fromWire(...)` call.
class _TypedVariableVisitor extends RecursiveAstVisitor<void> {
  _TypedVariableVisitor(this.types, this.names);

  final Set<String> types;
  final Map<String, String> names;

  void _record(TypeAnnotation? type, String name) {
    if (type is NamedType && types.contains(type.name.lexeme)) {
      names[name] = type.name.lexeme;
    }
  }

  @override
  void visitVariableDeclarationList(VariableDeclarationList node) {
    for (final variable in node.variables) {
      _record(node.type, variable.name.lexeme);
    }
    super.visitVariableDeclarationList(node);
  }

  void _recordParameter(FormalParameter node) {
    final name = node.name;
    if (name != null) _record(node.type, name.lexeme);
  }

  // analyzer 14.7 dispatches concrete parameters through the visitXParameter
  // hooks, not the abstract `visitFormalParameter`. All three hooks record the
  // formal's own type annotation: the explicitly typed spellings
  // (`decode(U u)`, `Holder(U this.u)`, `Child(U super.u)`) declare a
  // zorphy-typed name exactly like a typed variable does, while the untyped
  // spellings (`Foo(this.user)` / `super.user`) have a null type and record
  // nothing.
  // None of these hooks recurse into children: a formal's subtree (metadata,
  // type annotation, name) holds no VariableDeclarationList.
  @override
  void visitRegularFormalParameter(RegularFormalParameter node) {
    _recordParameter(node);
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    _recordParameter(node);
  }

  @override
  void visitSuperFormalParameter(SuperFormalParameter node) {
    _recordParameter(node);
  }
}
