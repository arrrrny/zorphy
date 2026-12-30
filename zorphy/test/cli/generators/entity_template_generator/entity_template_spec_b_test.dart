import 'package:test/test.dart';
import 'package:zorphy/src/cli/generators/entity_template_generator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for
/// `zorphy/lib/src/cli/generators/entity_template_generator/entity_template_spec_b.dart`
/// (test pairing rule 9): field and union-variant spec emission.
void main() {
  group('_EntityTemplateSpecsB emission', () {
    test(
      'emits the combined @ZorphyField flags and standalone annotations',
      () {
        final source = EntityTemplateGenerator.generate(
          const EntityConfig(
            name: 'Account',
            fields: [
              FieldDefinition(name: 'id', type: 'String'),
              FieldDefinition(
                name: 'ssn',
                type: 'String',
                jsonName: 'ssnWire',
                redacted: true,
                domainBool: true,
                mockPreset: 'ssn',
              ),
              FieldDefinition(
                name: 'status',
                type: 'Status',
                ignore: true,
                includeIfNull: false,
                includeInDigest: false,
                unknownEnumValue: 'Status.unknown',
              ),
            ],
          ),
          const [],
        );

        expect(source, contains("wireName: 'ssnWire'"));
        expect(source, contains('@ZorphyField('));
        expect(source, contains('@ZorphyRedacted()'));
        expect(source, contains('@ZorphyDomainBool()'));
        expect(source, contains("@ZorphyMock(preset: 'ssn')"));
        expect(source, contains('ignore: true'));
        expect(source, contains('includeIfNull: false'));
        expect(source, contains('includeInDigest: false'));
        expect(source, contains('unknownEnumValue: Status.unknown'));
      },
    );

    test('emits union variant classes and redirecting factories', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          fields: [FieldDefinition(name: 'requestId', type: 'String')],
          variants: [
            UnionVariantDefinition(
              name: 'Success',
              fields: [FieldDefinition(name: 'value', type: 'String')],
            ),
          ],
        ),
        const [],
      );

      expect(
        source,
        matches(
          RegExp(
            r'factory \$Result\.success\([^)]*\)\s*=\s*\$Success;',
            dotAll: true,
          ),
        ),
      );
      expect(source, contains(r'class $Success implements $Result'));
      expect(source, contains('final String value;'));
    });
  });
}
