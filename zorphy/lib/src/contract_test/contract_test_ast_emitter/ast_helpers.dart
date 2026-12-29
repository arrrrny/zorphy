part of '../contract_test_ast_emitter.dart';

extension _ContractAstHelpers on ContractTestAstEmitter {
  Code _expect(Expression actual, Expression matcher) =>
      refer('expect').call(<Expression>[actual, matcher]).statement;

  /// A single-quoted Dart string literal with `$`, `'` and `\\` escaped.
  ///
  /// The single escaping helper for contract-test emission: `literalString`
  /// leaves `$` alone, so every user-controlled string a contract test emits
  /// (wire keys, pointers, paths) goes through here — a `$type` wire name must
  /// name the key, not interpolate an undefined identifier. Escaping keeps the
  /// emitted literal byte-identical to the wire key, and leaves ordinary names
  /// (`/streamId`) untouched. Sample *values* are the one exception: they are
  /// emitted with conditional `raw` — `raw: needsRaw(value)` is true only when
  /// the value contains `$` or `\` (see
  /// `sample_value_ast_builder.dart::_stringSamplePair`) — because a raw
  /// literal is the faithful form for a value that may contain `$` and no
  /// `'`/`\` from an identifier; a value with neither stays a plain literal,
  /// so existing emitted output is byte-identical.
  Expression _string(String value) =>
      CodeExpression(Code(dartStringLiteral(value)));

  Code _test(String description, List<Code> body) =>
      refer('test').call(<Expression>[
        _string(description),
        Method((m) => m..body = Block((b) => b..statements.addAll(body)))
            .closure,
      ]).statement;

  Code _group(String description, List<Code> body) =>
      refer('group').call(<Expression>[
        _string(description),
        Method((m) => m..body = Block((b) => b..statements.addAll(body)))
            .closure,
      ]).statement;

  /// `lens` + PascalCase(pointer), so the emitted local is a lowerCamelCase
  /// identifier (`/violations` -> `lensViolations`). A snake_case local would
  /// trip `non_constant_identifier_names` in any consumer that includes
  /// `package:lints/recommended.yaml` under `--fatal-infos`.
  String _lensVar(String pointer) {
    final pascal = pointer
        .split(RegExp('[^A-Za-z0-9]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .join();
    return 'lens$pascal';
  }
}
