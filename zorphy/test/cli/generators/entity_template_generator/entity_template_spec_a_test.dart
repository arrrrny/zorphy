import 'package:test/test.dart';
import 'package:zorphy/src/cli/generators/entity_template_generator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for
/// `zorphy/lib/src/cli/generators/entity_template_generator/entity_template_spec_a.dart`
/// (test pairing rule 9): class/annotation spec emission.
void main() {
  group('_EntityTemplateSpecsA annotations', () {
    test('emits the v3 entity knobs when set', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Account',
          fields: [FieldDefinition(name: 'id', type: 'String')],
          discriminator: 'type',
          schemaVersion: 2,
          migrateWireName: 'upgradeAccount',
        ),
        const [],
      );

      expect(source, contains("discriminator: 'type'"));
      expect(source, contains('schemaVersion: 2'));
      expect(source, contains('migrateWireName: #upgradeAccount'));
    });

    test('emits @ZorphyIndex.path for a path index, symbol form otherwise', () {
      final pathSource = EntityTemplateGenerator.generate(
        EntityConfig(
          name: 'Entry',
          fields: const [FieldDefinition(name: 'id', type: 'String')],
          indexes: [
            IndexDefinition.paths(['current.observedAtMillis']),
          ],
        ),
        const [],
      );
      expect(
        pathSource,
        contains("@ZorphyIndex.path(['current.observedAtMillis'])"),
      );

      final symbolSource = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Entry',
          fields: [
            FieldDefinition(name: 'id', type: 'String'),
            FieldDefinition(name: 'skuCode', type: 'String'),
          ],
          indexes: [
            IndexDefinition(['skuCode'], unique: true),
          ],
        ),
        const [],
      );
      expect(symbolSource, contains('@ZorphyIndex(#skuCode, unique: true)'));
      expect(symbolSource, isNot(contains('ZorphyIndex.path')));
    });

    test('emits the intent name and identity when set', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Refresh',
          archetype: ZorphyArchetype.intent,
          replaySafe: true,
          intentName: 'refresh',
          intentIdentity: ['target', 'refreshKey'],
        ),
        const [],
      );

      expect(source, contains("name: 'refresh'"));
      expect(source, contains('identity: [#target, #refreshKey]'));
      expect(source, contains('replaySafe: true'));
    });
  });
}
