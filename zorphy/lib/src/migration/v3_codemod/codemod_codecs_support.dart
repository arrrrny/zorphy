part of '../v3_codemod.dart';

/// Rewrites zorphy `.fromJson(...)` / `.toJson()` call sites to wire codecs,
/// with lexical-scope-aware receiver resolution, prefixed / property /
/// tear-off / nullable receivers and inferred receivers, and TODOs for
/// unmigratable v2 APIs (issue #1460).
///
/// The old implementation used one flat file-wide variable map, so a same-named
/// local in an unrelated function was rewritten as if it had the first
/// function's type, and it only recognised a bare `SimpleIdentifier` receiver
/// (missing `prefix.User`, `this.user`, `user?.`, tear-offs and inferred
/// receivers). Receivers are now resolved through the enclosing scopes
/// (innermost first) and, for property receivers, against the class's fields.
void _collectCodecs(
  CompilationUnit unit,
  String source,
  Set<String> types,
  List<_Span> spans,
) {
  final info = _ClassInfoCollector(types);
  unit.accept(info);
  unit.accept(
    _CodecRewriter(types, source, spans, info.classFields, info.unions),
  );
}

typedef _Resolved = ({_Kind kind, String type});

enum _Kind { static, instance }

/// A lexical scope frame: locals/params in scope, and the enclosing class's
/// fields (for `this.field` / `expr.field` receivers).
class _ScopeFrame {
  _ScopeFrame({this.classFields});
  final Map<String, String> vars = <String, String>{};
  final Map<String, String>? classFields;
}

/// Collects, per generated type name, its fields and which v2 classes are
/// unions (a `when` on them is unmigratable).
/// Collects, per generated type name, its fields and which v2 classes are
/// unions (a `when` on them is unmigratable).
class _ClassInfoCollector extends RecursiveAstVisitor<void> {
  _ClassInfoCollector(this.types);

  final Set<String> types;
  final Map<String, Map<String, String>> classFields = {};
  final Set<String> unions = {};
  Map<String, String>? _currentFields;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final gen = _generatedName(node.namePart.typeName.lexeme);
    final fields = <String, String>{};
    for (final m in node.body.members) {
      if (m is FieldDeclaration) {
        final t = _typeName(m.fields.type, types);
        if (t != null) {
          for (final v in m.fields.variables) {
            fields[v.name.lexeme] = t;
          }
        }
      }
    }
    // Field-formal / super-formal parameters declare fields too (`U this.u`,
    // `U super.u`) and carry the real type when the field is `dynamic`
    // (issue #1460); the visitor traversal reaches them and records them.
    _currentFields = fields;
    super.visitClassDeclaration(node);
    _currentFields = null;
    classFields[gen] = fields;
    if (_isV2Union(node)) unions.add(gen);
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) =>
      _recordFormal(node);

  @override
  void visitSuperFormalParameter(SuperFormalParameter node) =>
      _recordFormal(node);

  void _recordFormal(FormalParameter node) {
    final t = _typeName(node.type, types);
    final n = node.name;
    if (t != null && n != null) _currentFields?[n.lexeme] = t;
  }
}

/// The zorphy type name of a [TypeAnnotation] (a bare named type that is in
/// [types]; generics/aliases are not resolved here).
String? _typeName(TypeAnnotation? t, Set<String> types) {
  // Nullability is a NamedType.question, not a wrapper: `User?` still yields
  // the bare zorphy type `User` for receiver resolution (issue #1460).
  if (t is NamedType && types.contains(t.name.lexeme)) return t.name.lexeme;
  return null;
}

/// Whether [node] is a v2 union base (sealed, or carrying `explicitSubTypes`).
bool _isV2Union(ClassDeclaration node) {
  for (final meta in node.metadata) {
    final name = _annotationName(meta);
    if (name == 'ZorphySealed') return true;
    if (name == 'Zorphy' || name == 'Zorphy2') {
      for (final a in meta.arguments?.arguments ?? const <Argument>[]) {
        if (a is NamedArgument && a.name.lexeme == 'explicitSubTypes') {
          return true;
        }
      }
    }
  }
  return false;
}

/// Whether [call]'s result is consumed as a value, so the
/// `ZorphyBoundaryResult<T>` must be unwrapped with `.getOrThrow()` to keep
/// the consumer type-correct (#235, #238).
///
/// Every position is value-consuming except a genuinely DISCARDED call —
/// a standalone expression statement (optionally parenthesized).
bool _needsUnwrap(MethodInvocation call) {
  AstNode node = call;
  while (true) {
    final parent = node.parent;
    if (parent == null) return true;
    if (parent is ExpressionStatement && parent.expression == node) {
      return false;
    }
    if (parent is ParenthesizedExpression) {
      node = parent;
      continue;
    }
    return true;
  }
}

int _lineStart(String source, int offset) {
  final idx = source.substring(0, offset).lastIndexOf('\n');
  return idx < 0 ? 0 : idx + 1;
}

/// Leading whitespace of the line starting at [lineStart].
String _indentOf(String source, int lineStart) {
  var i = lineStart;
  while (i < source.length) {
    final codeUnit = source.codeUnitAt(i);
    if (codeUnit != 0x20 && codeUnit != 0x09) break;
    i++;
  }
  return source.substring(lineStart, i);
}

/// Applies [spans] to [source] in a deterministic order: descending `start`,
/// ties broken by descending `end`, so two spans sharing a start (a replacement
/// and a same-line insertion) always apply the longer one first and the output
/// does not depend on enumeration order (issue #1460).
String _apply(String source, List<_Span> spans) {
  final sorted = [...spans]
    ..sort(
      (a, b) => b.start != a.start
          ? b.start.compareTo(a.start)
          : b.end.compareTo(a.end),
    );
  var result = source;
  for (final span in sorted) {
    result = result.replaceRange(span.start, span.end, span.text);
  }
  return result;
}
