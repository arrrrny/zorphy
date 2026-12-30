// Shared `from-json` pipeline (#1457): infer the entity schema with the shared
// engine, then generate the entity and its nested entities through
// `EntityCreator`. Both the CLI `FromJsonCommand` and the MCP
// `create_entity_from_json` (sample mode) call this, so they produce identical
// output. Nested entities are generated before the root; any failure aborts
// before the root is written (the #1389 no-dangling-root rule).
library;

import 'package:path/path.dart' as p;

import '../cli/entity_creator.dart';
import '../cli/models/entity_config.dart';
import 'engine.dart';

/// Outcome of [FromJsonPipeline.generate].
class FromJsonResult {
  const FromJsonResult({
    required this.isSuccess,
    this.error,
    this.filePath,
    this.className = '',
    this.fieldCount = 0,
  });

  final bool isSuccess;

  /// Human-readable failure; null on success.
  final String? error;

  /// The root entity file path (success only).
  final String? filePath;

  /// The root entity class name (success only).
  final String className;

  /// The root field count, including any injected principal key (success only).
  final int fieldCount;
}

class FromJsonPipeline {
  const FromJsonPipeline._();

  /// Infers [sample] through the shared engine and generates the entity
  /// [name] (plus its nested entities) under [outputDir].
  ///
  /// [confineDerived], when provided, is called with each entity's directory
  /// and file before creation — the MCP wires it to the workspace confinement;
  /// the CLI passes null (it writes wherever it is told). On any failure the
  /// root is not written and the failure is returned in [error].
  static Future<FromJsonResult> generate({
    required dynamic sample,
    required String name,
    String? outputDir,
    required bool prefixNested,
    required bool generateFilter,
    required bool dryRun,
    void Function(String snakeDir, String snakeFile)? confineDerived,
  }) async {
    final JsonEntitySchema schema;
    try {
      schema = parseJsonSchema(sample, name, prefixNested: prefixNested);
    } on NonObjectJsonException catch (e) {
      return FromJsonResult(isSuccess: false, error: e.message);
    }

    // Nested entities first (parents before children), root last.
    final nestedOrder = <JsonEntitySchema>[];
    void collectNested(JsonEntitySchema entity) {
      for (final child in entity.nested) {
        nestedOrder.add(child);
        collectNested(child);
      }
    }

    for (final child in schema.nested) {
      nestedOrder.add(child);
      collectNested(child);
    }

    EntityConfig configFor(JsonEntitySchema entity, {required bool nested}) =>
        EntityConfig(
          name: entity.name,
          outputDir: outputDir,
          fields: [
            for (final f in entity.fields)
              FieldDefinition(
                name: f.dartName,
                type: f.type,
                nullable: f.nullable,
                jsonName: f.jsonName,
              ),
          ],
          // #1455: from-json nested objects are data, not entities — emit them
          // as @ZorphyValue() with no principalKey/phantom id, so fromWire
          // does not demand a JSON key the input does not carry.
          archetype: nested ? ZorphyArchetype.value : ZorphyArchetype.entity,
          generateFilter: generateFilter,
          prefixNested: prefixNested,
          dryRun: dryRun,
        );

    void confine(JsonEntitySchema entity) {
      if (confineDerived == null || outputDir == null) return;
      final snake = EntityConfig(name: entity.name).snakeName;
      confineDerived(
        p.join(outputDir, snake),
        p.join(outputDir, snake, '$snake.dart'),
      );
    }

    final creator = EntityCreator(baseOutputDir: outputDir);

    for (final entity in nestedOrder) {
      confine(entity);
      final result = await creator.create(configFor(entity, nested: true));
      if (!result.isSuccess) {
        return FromJsonResult(
          isSuccess: false,
          error: result.error ?? 'Failed to create ${entity.name}',
        );
      }
    }

    confine(schema);
    final root = await creator.create(configFor(schema, nested: false));
    if (!root.isSuccess) {
      return FromJsonResult(
        isSuccess: false,
        error: root.error ?? 'Failed to create ${schema.name}',
      );
    }
    return FromJsonResult(
      isSuccess: true,
      filePath: root.filePath,
      className: root.className,
      fieldCount: root.fields.length,
    );
  }
}
