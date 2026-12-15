part of '../contract_test_ast_emitter.dart';

extension _ContractAstHelpers on ContractTestAstEmitter {
  Code _expect(Expression actual, Expression matcher) =>
      refer('expect').call(<Expression>[actual, matcher]).statement;

  /// A single-quoted Dart string literal with `$`, `'` and `\\` escaped.
  ///
  /// `literalString` leaves `$` alone, so the union discriminator pointer
  /// `/` + `$type` would interpolate an undefined name at runtime instead of
  /// naming the key. Escaping keeps the emitted literal byte-identical to the
  /// wire key, and leaves ordinary names (`/streamId`) untouched.
  Expression _string(String value) {
    final escaped = value
        .replaceAll(r'\\', r'\\\\')
        .replaceAll("'", r"\'")
        .replaceAll(r'$', r'\$');
    return CodeExpression(Code("'$escaped'"));
  }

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
