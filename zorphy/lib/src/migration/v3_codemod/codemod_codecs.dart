/// Codec collection and source-span application.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Walks the unit with a scope stack and rewrites codec calls / tear-offs /
/// v2 API TODOs, resolving every receiver against the scopes (issue #1460).
class _CodecRewriter extends RecursiveAstVisitor<void> {
  _CodecRewriter(
    this.types,
    this.source,
    this.spans,
    this.classFields,
    this.unions,
  ) {
    _frames.add(_ScopeFrame());
  }

  final Set<String> types;
  final String source;
  final List<_Span> spans;
  final Map<String, Map<String, String>> classFields;
  final Set<String> unions;
  final List<_ScopeFrame> _frames = <_ScopeFrame>[];
  final Set<int> _todoLines = <int>{};

  Map<String, String>? get _classFieldsNow =>
      _frames.isEmpty ? null : _frames.last.classFields;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    _frames.add(
      _ScopeFrame(
        classFields: classFields[_generatedName(node.namePart.typeName.lexeme)],
      ),
    );
    super.visitClassDeclaration(node);
    _frames.removeLast();
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    // Top-level functions (not MethodDeclaration): push a scope so their
    // params/locals resolve (issue #1460).
    _frames.add(_ScopeFrame());
    for (final p
        in node.functionExpression.parameters?.parameters ??
            const <FormalParameter>[]) {
      final t = _typeName(p.type, types);
      final n = p.name;
      if (t != null && n != null) _frames.last.vars[n.lexeme] = t;
    }
    super.visitFunctionDeclaration(node);
    _frames.removeLast();
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    // Push a frame for the body (static or not); params are recorded here.
    _frames.add(
      _ScopeFrame(classFields: node.isStatic ? null : _classFieldsNow),
    );
    for (final p in node.parameters?.parameters ?? const <FormalParameter>[]) {
      final t = _typeName(p.type, types);
      final n = p.name;
      if (t != null && n != null) _frames.last.vars[n.lexeme] = t;
    }
    super.visitMethodDeclaration(node);
    _frames.removeLast();
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    _frames.add(_ScopeFrame());
    super.visitFunctionExpression(node);
    _frames.removeLast();
  }

  @override
  void visitVariableDeclarationList(VariableDeclarationList node) {
    if (node.parent is FieldDeclaration) {
      // A class field — handled by the class frame, not a local.
      super.visitVariableDeclarationList(node);
      return;
    }
    for (final v in node.variables) {
      final n = v.name;
      final typed = _typeName(node.type, types);
      if (typed != null) {
        _frames.last.vars[n.lexeme] = typed;
      } else {
        // Inferred: `final u = User.fromJson(m)` naming a zorphy type.
        final t = _calledZorphyType(v.initializer);
        if (t != null) _frames.last.vars[n.lexeme] = t;
      }
    }
    // The base visitor does not recurse into variable initializers in this
    // analyzer, so visit each initializer explicitly: a codec call or tear-off
    // in `final x = ...` must still be rewritten (issue #1460).
    for (final v in node.variables) {
      v.initializer?.accept(this);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final r = _resolve(node.target);
    final nullAware = _isNullAware(node);
    if (name == 'fromJson' || name == 'toJson') {
      if (r != null) {
        final start = node.methodName.offset;
        if (name == 'toJson') {
          // Rewrite the method name only; the receiver (and any `?`) stays.
          spans.add(_Span(start, start + name.length, 'toWire'));
        } else if (r.kind == _Kind.static) {
          spans.add(_Span(start, start + name.length, 'fromWire'));
          _appendFromWireFixups(node);
        } else if (r.kind == _Kind.instance && !nullAware) {
          // #238: a typed-instance fromJson becomes the static
          // `Type.fromWire(map)` — rewrite the receiver expression too.
          final target = node.target;
          if (target != null) {
            spans.add(_Span(target.offset, target.end, r.type));
          }
          spans.add(_Span(start, start + name.length, 'fromWire'));
          _appendFromWireFixups(node);
        } else {
          // A null-aware instance fromJson cannot be safely rewritten to the
          // static fromWire — flag it instead of producing invalid code.
          _addV2ApiTodo(node, 'fromJson on a nullable receiver');
        }
      }
    } else if (r != null && _isUnmigratableV2Api(name, r.type)) {
      _addV2ApiTodo(node);
    } else if (name == 'create' && _targetSimpleName(node.target) == 'XPatch') {
      _addV2ApiTodo(node);
    }
    super.visitMethodInvocation(node);
  }

  void _appendFromWireFixups(MethodInvocation node) {
    if (_needsUnwrap(node)) {
      final end = node.offset + node.length;
      spans.add(_Span(end, end, '.getOrThrow()'));
    }
    _addTrustBoundaryTodo(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    // A method tear-off (`final f = user.toJson;`) is not an invocation: rename
    // its member when the receiver resolves to a zorphy type, but skip an
    // access that is a call's target (handled there).
    final parent = node.parent;
    // Skip a real receiver chain (`user.profile` is the target of the
    // `toJson()` call), but NOT a tear-off call `(...)()` (empty methodName)
    // or a standalone tear-off — those are rewritten below (issue #1460).
    if (parent is MethodInvocation &&
        parent.target == node &&
        parent.methodName.name.isNotEmpty) {
      super.visitPropertyAccess(node);
      return;
    }
    final r = _resolve(node.target);
    final prop = node.propertyName.name;
    if (r != null && _isUnmigratableV2Api(prop, r.type)) {
      _addV2ApiTodo(node);
    } else if (r != null && (prop == 'toJson' || prop == 'fromJson')) {
      final p = node.propertyName;
      spans.add(
        _Span(p.offset, p.end, prop == 'toJson' ? 'toWire' : 'fromWire'),
      );
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    // `user.toJson` / `user.fromJson` / v2 APIs reached through a simple
    // prefix — the analyzer models `a.b` as a PrefixedIdentifier, not a
    // PropertyAccess. Skip a call target (handled by visitMethodInvocation).
    final parent = node.parent;
    if (parent is MethodInvocation &&
        parent.target == node &&
        parent.methodName.name.isNotEmpty) {
      super.visitPrefixedIdentifier(node);
      return;
    }
    final r = _resolve(node.prefix);
    final prop = node.identifier.name;
    if (r != null && _isUnmigratableV2Api(prop, r.type)) {
      _addV2ApiTodo(node);
    } else if (r != null && (prop == 'toJson' || prop == 'fromJson')) {
      final p = node.identifier;
      spans.add(
        _Span(p.offset, p.end, prop == 'toJson' ? 'toWire' : 'fromWire'),
      );
    }
    super.visitPrefixedIdentifier(node);
  }

  // --- resolution -------------------------------------------------------

  _Resolved? _resolve(Expression? expr) {
    if (expr == null) return null;
    if (expr is SimpleIdentifier) {
      final name = expr.name;
      for (final f in _frames.reversed) {
        final t = f.vars[name];
        if (t != null) return (kind: _Kind.instance, type: t);
      }
      // A bare identifier naming an instance field of the current class
      // resolves to that field (issue #1460) — `u.fromJson(...)` where `u` is
      // a field, not just `this.u`. Static methods have no class frame, so a
      // static receiver still resolves as a type below.
      final fields = _classFieldsNow;
      if (fields != null) {
        final t = fields[name];
        if (t != null) return (kind: _Kind.instance, type: t);
      }
      return types.contains(name) ? (kind: _Kind.static, type: name) : null;
    }
    if (expr is PrefixedIdentifier) {
      // `user.toJson` — an instance member reached through a simple prefix:
      // resolve the prefix as an expression first.
      final prefix = _resolve(expr.prefix);
      if (prefix != null) return prefix;
      // `p.User` — a zorphy type reached through an import prefix (static).
      final name = expr.identifier.name;
      return types.contains(name) ? (kind: _Kind.static, type: name) : null;
    }
    if (expr is PropertyAccess) {
      if (expr.target is ThisExpression) {
        final t = _classFieldsNow?[expr.propertyName.name];
        return t == null ? null : (kind: _Kind.instance, type: t);
      }
      final inner = _resolve(expr.target);
      if (inner != null && inner.kind == _Kind.instance) {
        final t = classFields[inner.type]?[expr.propertyName.name];
        return t == null ? null : (kind: _Kind.instance, type: t);
      }
      return null;
    }
    if (expr is ParenthesizedExpression) {
      return _resolve(expr.expression);
    }
    return null;
  }

  /// The static type name a (possibly prefixed) simple reference denotes.
  String? _targetTypeName(Expression? expr) {
    if (expr is SimpleIdentifier) {
      return types.contains(expr.name) ? expr.name : null;
    }
    if (expr is PrefixedIdentifier) {
      return types.contains(expr.identifier.name) ? expr.identifier.name : null;
    }
    if (expr is PropertyAccess) return _targetTypeName(expr.target);
    return null;
  }

  /// The simple (last-segment) name a receiver expression denotes, without a
  /// zorphy-types check — for v2 API detection like `XPatch.create` where the
  /// type is not a zorphy type (issue #1460).
  String? _targetSimpleName(Expression? expr) {
    if (expr is SimpleIdentifier) return expr.name;
    if (expr is PrefixedIdentifier) return expr.identifier.name;
    if (expr is PropertyAccess) return _targetSimpleName(expr.target);
    return null;
  }

  /// The zorphy type an initializer constructs: `User.fromJson(m)` / `User(...)`.
  String? _calledZorphyType(Expression? expr) {
    if (expr is MethodInvocation) {
      final static_ = _targetTypeName(expr.target);
      if (static_ != null &&
          (expr.methodName.name == 'fromJson' ||
              expr.methodName.name == 'fromWire')) {
        return static_;
      }
      return null;
    }
    return null;
  }

  /// Whether the `?.` sits between the receiver and the method name
  /// (`user?.toJson()`), which a receiver rewrite must not flatten.
  bool _isNullAware(MethodInvocation node) {
    final target = node.target;
    if (target == null) return false;
    return source.substring(target.end, node.methodName.offset).contains('?');
  }

  // --- v2 API / TODO helpers --------------------------------------------

  bool _isUnmigratableV2Api(String method, String typeName) {
    if (method == 'toJsonLean') return true;
    if (method.startsWith('patchWith')) return true;
    if (method.startsWith('compareTo')) return true;
    if (method.startsWith('changeTo')) return true;
    if (method == 'when' && unions.contains(typeName)) return true;
    return false;
  }

  void _addV2ApiTodo(AstNode node, [String? why]) {
    final lineStart = _lineStart(source, node.offset);
    if (!_todoLines.add(lineStart)) return;
    final reason =
        why ??
        'v2 API ${node is MethodInvocation ? node.methodName.name : ""}'
            ' is not migratable by the codemod';
    spans.add(
      _Span(
        lineStart,
        lineStart,
        '${_indentOf(source, lineStart)}// TODO(zorphy-migrate): $reason; '
        'migrate it by hand\n',
      ),
    );
  }

  void _addTrustBoundaryTodo(MethodInvocation node) {
    final lineStart = _lineStart(source, node.offset);
    if (!_todoLines.add(lineStart)) return;
    spans.add(
      _Span(
        lineStart,
        lineStart,
        '${_indentOf(source, lineStart)}${V3Codemod.trustBoundaryTodo}\n',
      ),
    );
  }
}
