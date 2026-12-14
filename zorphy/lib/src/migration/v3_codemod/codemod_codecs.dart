/// Codec collection and source-span application.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Rewrites zorphy `.fromJson(...)` / `.toJson()` call sites to wire codecs.
void _collectCodecs(
  CompilationUnit unit,
  String source,
  Set<String> types,
  Map<String, String> variables,
  List<_Span> spans,
) {
  final visitor = _CodecVisitor();
  unit.visitChildren(visitor);

  // One trust-boundary TODO per physical line, indented like the call it
  // guards. De-duplicating stops two codecs on one line stacking comments.
  final todoLines = <int>{};
  for (final call in visitor.calls) {
    final methodName = call.methodName;
    final name = methodName.name;
    if (name != 'fromJson' && name != 'toJson') continue;
    final target = call.target;
    if (!_isZorphyCall(target, types, variables)) continue;

    final start = methodName.offset;
    // The generated `fromWire` is STATIC. A call on a typed instance would
    // therefore still fail analysis — rewrite the receiver to its declared
    // type so `codec.fromJson(map)` becomes `Product.fromWire(map)` (#238).
    if (name == 'fromJson' &&
        target is SimpleIdentifier &&
        variables.containsKey(target.name)) {
      spans.add(_Span(target.offset, target.end, variables[target.name]!));
    }
    spans.add(
      _Span(
        start,
        start + name.length,
        name == 'fromJson' ? 'fromWire' : 'toWire',
      ),
    );
    if (name == 'fromJson') {
      // `fromWire` returns `ZorphyBoundaryResult<T>`, not `T`. Append
      // `.getOrThrow()` wherever the result is consumed as a value, so
      // arguments, operands, collection elements and chained access stay
      // type-correct (#235 Case 1, #238). A genuinely discarded call keeps
      // the wrapped result.
      if (_needsUnwrap(call)) {
        final end = call.offset + call.length;
        spans.add(_Span(end, end, '.getOrThrow()'));
      }
      final lineStart = _lineStart(source, call.offset);
      if (todoLines.add(lineStart)) {
        spans.add(
          _Span(
            lineStart,
            lineStart,
            '${_indentOf(source, lineStart)}${V3Codemod.trustBoundaryTodo}\n',
          ),
        );
      }
    }
  }
}

/// Whether [call]'s result is consumed as a value, so the
/// `ZorphyBoundaryResult<T>` must be unwrapped with `.getOrThrow()` to keep
/// the consumer type-correct (#235, #238).
///
/// Every position is value-consuming except a genuinely DISCARDED call —
/// a standalone expression statement (optionally parenthesized). An
/// argument, a binary operand, a conditional branch, a typed collection
/// element, a chained member access or a parenthesized return all expect a
/// bare `T` there, so leaving the result wrapped would not type-check.
bool _needsUnwrap(MethodInvocation call) {
  AstNode node = call;
  while (true) {
    final parent = node.parent;
    if (parent == null) return true;
    if (parent is ExpressionStatement && parent.expression == node) {
      return false;
    }
    // Parentheses are transparent: `((call));` is still a discarded call.
    if (parent is ParenthesizedExpression) {
      node = parent;
      continue;
    }
    return true;
  }
}

/// Whether the receiver is a known zorphy type (static call) or a variable
/// declared with one (typed instance call). Unknown receivers are untouched.
bool _isZorphyCall(
  Expression? target,
  Set<String> types,
  Map<String, String> variables,
) {
  if (target is! SimpleIdentifier) return false;
  final name = target.name;
  return types.contains(name) || variables.containsKey(name);
}

int _lineStart(String source, int offset) {
  // Walk the text before the offset for the last newline. Using the prefix
  // avoids an `offset - 1` index boundary (the offset is always an
  // identifier start, never a newline, so the two forms are equivalent).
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

String _apply(String source, List<_Span> spans) {
  final sorted = [...spans]..sort((a, b) => b.start.compareTo(a.start));
  var result = source;
  for (final span in sorted) {
    result = result.replaceRange(span.start, span.end, span.text);
  }
  return result;
}
