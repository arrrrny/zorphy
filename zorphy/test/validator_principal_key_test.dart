import 'package:test/test.dart';
import 'package:zorphy/validator.dart';

/// Pair for `zorphy/lib/src/validator_principal_key.dart`
/// (test pairing rule 9): the principal-key validation cluster relocated into
/// this part under #1581, exercised through the public
/// `ZorphyArchetypeValidator.validateSource`.

String _archetypeSource({
  String annotation = '@ZorphyEntity(principalKey: #id)',
  String members = '  String get id;',
}) =>
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
    "part 'nodes.zorphy.dart';\n\n"
    '$annotation\n'
    'abstract class \$Nodes {\n'
    '$members\n'
    '}\n';

void main() {
  const validator = ZorphyArchetypeValidator();

  ZorphyDiagnostic? e001(String source) {
    final diags = validator.validateSource(
      source,
      filePath: 'lib/nodes.dart',
    );
    final hit = diags.where(
      (d) => d.code == ZorphyDiagnosticCode.e001MissingPrincipalKey,
    );
    return hit.isEmpty ? null : hit.first;
  }

  test('a root entity without principalKey reports E001', () {
    expect(
      e001(_archetypeSource(annotation: '@ZorphyEntity')),
      isNotNull,
    );
  });

  test('a valid scalar principalKey is accepted (no E001)', () {
    expect(e001(_archetypeSource()), isNull);
  });

  test('a nullable scalar principalKey field reports E001', () {
    expect(
      e001(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: #id)',
          members: '  String? get id;',
        ),
      ),
      isNotNull,
    );
  });

  test('a composite key with a nullable component is accepted', () {
    expect(
      e001(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: [#a, #b])',
          members: '  String? get a;\n  String get b;',
        ),
      ),
      isNull,
    );
  });

  test('a principalKey naming no field reports E001', () {
    expect(
      e001(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: #missing)',
          members: '  String get id;',
        ),
      ),
      isNotNull,
    );
  });
}