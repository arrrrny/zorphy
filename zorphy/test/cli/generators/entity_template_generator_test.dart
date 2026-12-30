import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/generators/entity_template_generator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// The scaffold must satisfy the annotation it writes (issue #297). A
/// root `@ZorphyEntity` promises `principalKey: #id`; the v3 archetype
/// diagnostics reject a key that names no field (`ZORPHY_E001`), so a
/// scaffold without an `id` never builds and every file importing it
/// fails to analyze.
void main() {
  const idLine = '  String get id;';
  int idDeclarations(String source) =>
      RegExp(r'^\s+String get id;', multiLine: true).allMatches(source).length;

  group('a root entity', () {
    test('with no fields declares the id its principalKey promises', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        const [],
      );

      expect(source, contains('@ZorphyEntity(principalKey: #id)'));
      expect(source, contains(idLine));
    });

    test('reuses an id the caller declared instead of duplicating it', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Todo',
          fields: [
            FieldDefinition(name: 'id', type: 'String'),
            FieldDefinition(name: 'title', type: 'String'),
          ],
        ),
        const [],
      );

      expect(idDeclarations(source), 1);
      expect(source, contains('get title;'));
    });

    test('declares the id ahead of fields that have none', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Todo',
          fields: [FieldDefinition(name: 'title', type: 'String')],
        ),
        const [],
      );

      expect(source, contains('@ZorphyEntity(principalKey: #id)'));
      expect(source, contains(idLine));
      expect(source.indexOf(idLine), lessThan(source.indexOf('get title;')));
    });
  });

  group('a class without its own identity', () {
    test('value object declares no id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Money', kind: ZorphyKind.valueObject),
        const [],
      );

      expect(source, contains('@ZorphyValue()'));
      expect(idDeclarations(source), 0);
    });

    test('sealed root is a union and declares no id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Shape', isSealed: true),
        const [],
      );

      expect(source, contains('@ZorphyUnion()'));
      expect(idDeclarations(source), 0);
    });

    test('implementing an interface inherits its identity', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: '\$User'),
        const [],
      );

      expect(source, contains('implements \$User'));
      expect(idDeclarations(source), 0);
    });

    test('a bare interface name is normalized to its archetype symbol', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: 'User'),
        const [],
      );

      expect(source, contains('implements \$User'));
    });

    test('subtype and inline subtype declare no id', () {
      final parent = const EntityConfig(name: 'Shape', isSealed: true);
      final subtype = EntityTemplateGenerator.generateSubtype(
        parent,
        const EntityConfig(
          name: 'Circle',
          fields: [FieldDefinition(name: 'radius', type: 'double')],
        ),
        'Shape',
        true,
        const [],
      );
      final inline = EntityTemplateGenerator.generateInlineSubtype(
        'Square',
        'Shape',
        true,
        const [],
        parent,
      );

      expect(idDeclarations(subtype), 0);
      expect(subtype, contains(r'implements $Shape'));
      expect(subtype, contains('double get radius;'));
      expect(idDeclarations(inline), 0);
    });
  });

  group('the part directive names the colocated <library>.zorphy.dart', () {
    String partDirective(EntityConfig config, {bool subtype = false}) {
      // EntityCreator resolves the on-disk output dir to a package-relative
      // one before generating; the generator itself stays filesystem-free.
      final generatorConfig = config.copyWith(
        outputDir: EntityCreator.packageRelativeOutputDir(
          config.outputDir ?? config.defaultOutputDir,
        ),
      );
      final source = subtype
          ? EntityTemplateGenerator.generateSubtype(
              const EntityConfig(name: 'Shape', isSealed: true),
              generatorConfig,
              'Shape',
              true,
              const [],
            )
          : EntityTemplateGenerator.generate(generatorConfig, const []);
      return RegExp(
        r"^part '(.+)';",
        multiLine: true,
      ).firstMatch(source)!.group(1)!;
    }

    test('the default location is colocated beside the library', () {
      expect(
        partDirective(const EntityConfig(name: 'Todo')),
        'todo.zorphy.dart',
      );
    });

    test('follows a custom lib/ output dir', () {
      expect(
        partDirective(
          const EntityConfig(name: 'Money', outputDir: 'lib/src/core/params'),
        ),
        'money.zorphy.dart',
      );
    });

    test('a library outside lib/ is colocated beside it', () {
      expect(
        partDirective(
          const EntityConfig(name: 'Sample', outputDir: 'test/fixtures'),
        ),
        'sample.zorphy.dart',
      );
    });

    test('an absolute output dir is rebased on its lib segment', () {
      expect(
        partDirective(
          const EntityConfig(
            name: 'Todo',
            outputDir: '/tmp/proj/lib/src/domain/entities',
          ),
        ),
        'todo.zorphy.dart',
      );
    });

    test('an absolute dir no package claims is its own root', () {
      expect(
        partDirective(
          const EntityConfig(name: 'Sample', outputDir: '/tmp/proj/src'),
        ),
        'sample.zorphy.dart',
      );
    });

    test('an absolute dir inside a package is read from its pubspec root', () {
      final root = Directory.systemTemp.createTempSync('zorphy_297_root_');
      try {
        File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('name: x\n');
        final inside = p.join(root.path, 'domain', 'entities');
        expect(
          partDirective(EntityConfig(name: 'Sample', outputDir: inside)),
          'sample.zorphy.dart',
        );
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('a lib directory above the package root is not mistaken for it', () {
      // The package root is `<tmp>/lib/app` (it holds the pubspec); the
      // `lib` segment sits ABOVE it, so the package-relative dir is
      // `domain/entities`, never `lib/app/domain/entities`.
      final root = Directory.systemTemp.createTempSync('zorphy_297_libroot_');
      try {
        final packageRoot = p.join(root.path, 'lib', 'app');
        Directory(packageRoot).createSync(recursive: true);
        final pubspec = File(p.join(packageRoot, 'pubspec.yaml'));
        pubspec.writeAsStringSync('name: x\n');
        final inside = p.join(packageRoot, 'domain', 'entities');
        expect(
          partDirective(EntityConfig(name: 'Sample', outputDir: inside)),
          'sample.zorphy.dart',
        );
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('the part literal is the bare colocated file name', () {
      // Colocation means the part URI never embeds the output dir, so no
      // path segment (and no quote in one) can reach the single-quoted
      // literal — the directive is always `<snakeName>.zorphy.dart`.
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Sample', outputDir: "lib/owner's_models"),
        const [],
      );
      expect(source, contains("part 'sample.zorphy.dart';"));
      expect(source, isNot(contains('_br_')));
    });

    test('a subtype library points at its own colocated part', () {
      expect(
        partDirective(const EntityConfig(name: 'Circle'), subtype: true),
        'circle.zorphy.dart',
      );
    });

    test(
      'the part is named <library>.zorphy.dart, never a _br_ mirror path',
      () {
        final uri = partDirective(const EntityConfig(name: 'Todo'));
        expect(uri, endsWith('.zorphy.dart'));
        expect(uri, isNot(contains('_br_')));
        expect(uri, isNot(endsWith('.part.dart')));
      },
    );
  });

  group('escaping and determinism (#368)', () {
    /// Parses [source] and returns the syntax diagnostics, so a generated
    /// scaffold with a broken literal fails loudly instead of analyzing later.
    List<String> syntaxErrors(String source) {
      final result = parseString(content: source, throwIfDiagnostics: false);
      return result.errors.map((d) => d.toString()).toList();
    }

    test(
      'a JSON name with a quote, backslash and dollar escapes to valid Dart',
      () {
        final jsonName =
            'a"b\\c'
            r'$d';
        final source = EntityTemplateGenerator.generate(
          EntityConfig(
            name: 'Weird',
            kind: ZorphyKind.valueObject,
            fields: [
              FieldDefinition(name: 'note', type: 'String', jsonName: jsonName),
            ],
          ),
          const [],
        );

        // The wire name survives the SAME escaping contract as before, and the
        // scaffold is valid Dart (a broken literal would not parse).
        final escaped =
            "'${EntityTemplateGenerator.escapeDartStringLiteral(jsonName)}'";
        expect(source, contains('@ZorphyField(wireName: $escaped)'));
        expect(syntaxErrors(source), isEmpty);
      },
    );

    test('a JSON name with a newline escapes to a single-line literal', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Line',
          kind: ZorphyKind.valueObject,
          fields: [
            FieldDefinition(name: 'x', type: 'String', jsonName: 'a\nb'),
          ],
        ),
        const [],
      );

      expect(source, contains(r"@ZorphyField(wireName: 'a\nb')"));
      expect(syntaxErrors(source), isEmpty);
    });

    test('generic and nested field types are preserved verbatim', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          kind: ZorphyKind.valueObject,
          fields: [
            FieldDefinition(name: 'items', type: 'List<CartItem>'),
            FieldDefinition(
              name: 'lookup',
              type: 'Map<String, List<Country>>',
              nullable: true,
            ),
          ],
        ),
        const [],
      );

      expect(source, contains('List<CartItem> get items;'));
      expect(source, contains('Map<String, List<Country>>? get lookup;'));
      expect(syntaxErrors(source), isEmpty);
    });

    test('generation is deterministic apart from the timestamp line', () {
      EntityConfig config() => const EntityConfig(
        name: 'Todo',
        fields: [
          FieldDefinition(name: 'id', type: 'String'),
          FieldDefinition(name: 'title', type: 'String', jsonName: 'the_title'),
        ],
      );

      // Strip the `// Generated at:` line — the only intentional
      // wall-clock-dependent output — then the two runs must be identical.
      String withoutTimestamp(String source) => source
          .split('\n')
          .where((l) => !l.startsWith('// Generated at:'))
          .join('\n');

      final first = EntityTemplateGenerator.generate(config(), const []);
      final second = EntityTemplateGenerator.generate(config(), const []);
      expect(withoutTimestamp(first), withoutTimestamp(second));
      expect(syntaxErrors(first), isEmpty);
    });
  });

  group('import directives (#373 review)', () {
    /// Parses [source] so a mangled directive fails here, not in a later
    /// `dart analyze` of the scaffold.
    List<String> syntaxErrors(String source) {
      final result = parseString(content: source, throwIfDiagnostics: false);
      return result.errors.map((d) => d.toString()).toList();
    }

    String generateWithImports(List<String> imports) =>
        EntityTemplateGenerator.generate(
          const EntityConfig(name: 'Todo', outputDir: 'lib/src/entities'),
          imports,
        );

    test('a plain single-quoted import is emitted as a directive', () {
      final source = generateWithImports([
        "import '../cart_item/cart_item.dart';",
      ]);

      expect(source, contains("import '../cart_item/cart_item.dart';"));
      expect(syntaxErrors(source), isEmpty);
    });

    test('a plain double-quoted import is re-emitted as a literal', () {
      final source = generateWithImports([
        'import "../cart_item/cart_item.dart";',
      ]);

      expect(source, contains("import '../cart_item/cart_item.dart';"));
      expect(syntaxErrors(source), isEmpty);
    });

    test('a conditional import keeps its selection verbatim', () {
      // The emitter writes a plain single-quoted literal, which cannot hold
      // the `if (dart.library.io)` clause — so the whole directive has to
      // survive as the caller wrote it.
      const conditional = 'import "stub.dart" if (dart.library.io) "io.dart";';
      final source = generateWithImports([conditional]);

      expect(source, contains(conditional));
      expect(syntaxErrors(source), isEmpty);
    });

    test('a URI holding an apostrophe is not re-quoted into invalid Dart', () {
      final source = generateWithImports(['import "owner\'s.dart";']);

      expect(source, contains('import "owner\'s.dart";'));
      expect(syntaxErrors(source), isEmpty);
    });
  });

  group('scaffold surface pinned for the sweep (#1026)', () {
    test(
      'the annotation import is the package:zorphy_annotation entrypoint',
      () {
        final source = EntityTemplateGenerator.generate(
          const EntityConfig(name: 'Todo'),
          const [],
        );

        expect(
          source,
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        );
      },
    );

    test('emitLibrary names the library only when a name is given', () {
      final named = EntityTemplateGenerator.emitLibrary(const [], name: 'foo');
      expect(named, contains('library foo;'));

      final unnamed = EntityTemplateGenerator.emitLibrary(const []);
      expect(unnamed, isNot(contains('library ')));
    });

    test('a union root emits its variant class and redirecting factory', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Shape',
          isSealed: true,
          fields: [FieldDefinition(name: 'requestId', type: 'String')],
          variants: [
            UnionVariantDefinition(
              name: 'Circle',
              fields: [FieldDefinition(name: 'radius', type: 'double')],
            ),
          ],
        ),
        const [],
      );

      expect(source, contains(r'class $Circle'));
      expect(source, contains(r'factory $Shape.circle('));
      // The variant implements the root and redeclares its common field.
      expect(source, contains(r'implements $Shape'));
      expect(source, contains('String get requestId;'));
      expect(source, contains('final double radius;'));
    });

    test('an entity declares its index components and annotation', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Product',
          indexes: [
            IndexDefinition(['sku']),
          ],
        ),
        const [],
      );

      expect(source, contains('@ZorphyIndex(#sku)'));
      expect(source, contains('String get sku;'));
    });

    test('a composite index is an ordered component list', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Order',
          indexes: [
            IndexDefinition(['sellerId', 'sku'], unique: true),
          ],
        ),
        const [],
      );

      expect(source, contains('@ZorphyIndex([#sellerId, #sku], unique: true)'));
      expect(source, contains('String get sellerId;'));
      expect(source, contains('String get sku;'));
    });

    test('a value object ignores declared indexes', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Money',
          kind: ZorphyKind.valueObject,
          indexes: [
            IndexDefinition(['sku']),
          ],
        ),
        const [],
      );

      expect(source, isNot(contains('@ZorphyIndex')));
      expect(source, isNot(contains('get sku;')));
    });

    test('an index component already declared is not redeclared', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Doc',
          fields: [FieldDefinition(name: 'sku', type: 'String')],
          indexes: [
            IndexDefinition(['sku']),
          ],
        ),
        const [],
      );

      expect(RegExp('String get sku;').allMatches(source).length, 1);
    });

    test('an index on the principal key is not a duplicate getter', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Doc',
          indexes: [
            IndexDefinition(['id']),
          ],
        ),
        const [],
      );

      expect(idDeclarations(source), 1);
    });

    test('an intent requires a replaySafe decision', () {
      expect(
        () => EntityTemplateGenerator.generate(
          const EntityConfig(name: 'Click', archetype: ZorphyArchetype.intent),
          const [],
        ),
        throwsArgumentError,
      );
    });

    test('an intent carries its replaySafe flag', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Click',
          archetype: ZorphyArchetype.intent,
          replaySafe: false,
        ),
        const [],
      );

      expect(source, contains('@ZorphyIntent(replaySafe: false)'));
    });

    test('static members are emitted with their type and value', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          staticMembers: [
            'timeout:Duration:Duration(seconds: 1)',
            'count:int:0',
          ],
        ),
        const [],
      );

      expect(
        source,
        contains('static final Duration timeout = Duration(seconds: 1);'),
      );
      expect(source, contains('static final int count = 0;'));
    });

    test('a malformed static member is skipped', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          staticMembers: ['not-a-member', 'only:two'],
        ),
        const [],
      );

      expect(source, isNot(contains('static final')));
    });

    test('a single-quoted import without a terminator is normalized', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        ["import 'a/b.dart'"],
      );

      expect(source, contains("import 'a/b.dart';"));
    });

    test('field insertions return the class body with the fields', () {
      final body = EntityTemplateGenerator.generateFieldInsertions(const [
        FieldDefinition(name: 'title', type: 'String'),
      ]);

      expect(body, contains('String get title;'));
      expect(body, isNot(contains('_FieldInsertions')));
    });

    test('field insertion body extraction returns what is between braces', () {
      expect(EntityTemplateGenerator.fieldInsertionBody('class X {}'), '');
      expect(
        EntityTemplateGenerator.fieldInsertionBody('class X { ab }'),
        ' ab ',
      );
    });

    test('field insertion body extraction rejects a source with no body', () {
      expect(
        () => EntityTemplateGenerator.fieldInsertionBody('no class here'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'code_builder did not emit a field-insertion class',
          ),
        ),
      );
    });
  });

  group('the annotation import surface (issue #1418)', () {
    // A consumer on zuraffa_core >= 8.0.0-dev.68 gets the umbrella barrel,
    // which re-exports the zorro annotation surface (zuraffa_core#564), so the
    // redundant direct `zorro_annotation` import must be dropped and the
    // umbrella emitted once. Below dev.68 the direct import is preserved.
    EntityConfig cartLine() => const EntityConfig(
      name: 'CartLine',
      fields: [FieldDefinition(name: 'id', type: 'String')],
    );

    test('dev.68+ drops zorro_annotation and imports zuraffa_core once', () {
      final source = EntityTemplateGenerator.generate(
        cartLine(),
        const [
          "import 'package:zuraffa_core/zuraffa_core.dart';",
        ], // ZfaMoney field type
        coreVersion: '8.0.0-dev.68',
      );

      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
      );
      expect(
        source,
        isNot(
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        ),
      );
      // deduped: the umbrella is emitted exactly once, not twice alongside a
      // redundant annotation import
      expect(
        source.split("package:zuraffa_core/zuraffa_core.dart").length - 1,
        1,
      );
    });

    test('below dev.68 keeps the direct annotation import (and the umbrella for fields)', () {
      final source = EntityTemplateGenerator.generate(cartLine(), const [
        "import 'package:zuraffa_core/zuraffa_core.dart';",
      ], coreVersion: '8.0.0-dev.67');

      expect(
        source,
        contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
      );
      // below dev.68 the umbrella does not re-export annotations, so BOTH the
      // direct annotation import and the field-type umbrella are correct.
      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
      );
    });

    test('a null coreVersion keeps the direct annotation import (default)', () {
      final source = EntityTemplateGenerator.generate(cartLine(), const [
        "import 'package:zuraffa_core/zuraffa_core.dart';",
      ]);

      expect(
        source,
        contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
      );
    });

    test('dev.68+ adds the umbrella when no field type already needs it', () {
      final source = EntityTemplateGenerator.generate(
        cartLine(),
        const [], // no zuraffa_core field-type import
        coreVersion: '8.0.0-dev.68',
      );

      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
      );
      expect(
        source,
        isNot(
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        ),
      );
    });

    test(
      'unparsable coreVersion keeps the direct import (safe degradation)',
      () {
        final source = EntityTemplateGenerator.generate(cartLine(), const [
          "import 'package:zuraffa_core/zuraffa_core.dart';",
        ], coreVersion: 'not-a-version');

        expect(
          source,
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        );
      },
    );

    test(
      'lockedZuraffaCoreVersion reads the lock and answers null without one',
      () {
        final dir = Directory.systemTemp.createTempSync('zorro_lock_');
        addTearDown(() => dir.deleteSync(recursive: true));
        File(p.join(dir.path, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "8.0.0-dev.68"
''');
        expect(lockedZuraffaCoreVersion(dir.path), '8.0.0-dev.68');

        File(p.join(dir.path, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "8.0.0-dev.67"
''');
        expect(lockedZuraffaCoreVersion(dir.path), '8.0.0-dev.67');

        File(p.join(dir.path, 'pubspec.lock'))
            .writeAsStringSync('packages:\n  other:\n    version: "1.0.0"\n');
        expect(lockedZuraffaCoreVersion(dir.path), isNull);

        final noLock = Directory.systemTemp.createTempSync('zorro_nolock_');
        addTearDown(() => noLock.deleteSync(recursive: true));
        expect(lockedZuraffaCoreVersion(noLock.path), isNull);
      },
    );

    test(
      'lockedZuraffaCoreVersion reads the workspace root lock for a member',
      () {
        final root = Directory.systemTemp.createTempSync('zorro_ws_');
        addTearDown(() => root.deleteSync(recursive: true));
        File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('''
name: ws_root
workspace:
  - member
''');
        File(p.join(root.path, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "8.0.0-dev.68"
''');
        final member = Directory(p.join(root.path, 'member'))..createSync();
        File(p.join(member.path, 'pubspec.yaml'))
            .writeAsStringSync('name: member_pkg\n');
        // A workspace member has no pubspec.lock of its own — the workspace
        // root holds the one lock; the member must still see dev.68.

        expect(lockedZuraffaCoreVersion(member.path), '8.0.0-dev.68');

        // A member lock that names zuraffa_core still wins over the workspace.
        File(p.join(member.path, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "8.0.0-dev.67"
''');
        expect(lockedZuraffaCoreVersion(member.path), '8.0.0-dev.67');

        // No applicable lock anywhere → null (direct-import fallback kept).
        final orphan = Directory.systemTemp.createTempSync('zorro_ws_orphan_');
        addTearDown(() => orphan.deleteSync(recursive: true));
        File(p.join(orphan.path, 'pubspec.yaml'))
            .writeAsStringSync('name: orphan\n');
        expect(lockedZuraffaCoreVersion(orphan.path), isNull);
      },
    );

    test(
      'dev.68+ dedupes a double-quoted umbrella import to a single directive',
      () {
        final source = EntityTemplateGenerator.generate(cartLine(), [
          'import "package:zuraffa_core/zuraffa_core.dart";',
        ], coreVersion: '8.0.0-dev.68');

        expect(
          source,
          contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
        );
        expect(
          source.split("package:zuraffa_core/zuraffa_core.dart").length - 1,
          1,
          reason:
              'the double-quoted consumer import must be recognised and '
              'deduped, not emitted alongside the umbrella',
        );
        expect(
          source,
          isNot(
            contains(
              "import 'package:zorphy_annotation/zorphy_annotation.dart';",
            ),
          ),
        );
      },
    );
  });

  group('v3 field and class scaffolding (issue #1456)', () {
    test('a field emits every set annotation on its getter', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Pay',
          fields: [
            FieldDefinition(
              name: 'ssn',
              type: 'String',
              jsonName: 'ssn',
              redacted: true,
              includeInDigest: false,
            ),
            FieldDefinition(name: 'active', type: 'bool', domainBool: true),
            FieldDefinition(name: 'email', type: 'String', mockPreset: 'email'),
            FieldDefinition(name: 'note', type: 'String', includeIfNull: false),
            FieldDefinition(name: 'raw', type: 'String', ignore: true),
          ],
        ),
        const [],
      );

      expect(
        source,
        contains("@ZorphyField(wireName: 'ssn', includeInDigest: false)"),
      );
      expect(source, contains('@ZorphyRedacted()'));
      expect(source, contains('@ZorphyDomainBool()'));
      expect(source, contains("@ZorphyMock(preset: 'email')"));
      expect(source, contains('@ZorphyField(includeIfNull: false)'));
      expect(source, contains('@ZorphyField(ignore: true)'));
      // The annotated getters sit on the class.
      expect(source, contains('String get ssn;'));
      expect(source, contains('bool get active;'));
    });

    test('a plain field emits NO annotations (default output unchanged)', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Plain',
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
        const [],
      );
      expect(source, contains('String get id;'));
      expect(source, isNot(contains('ZorphyField')));
      expect(source, isNot(contains('ZorphyRedacted')));
      expect(source, isNot(contains('ZorphyMock')));
    });

    test(
      'entity schemaVersion/migrateWireName/discriminator emit when set',
      () {
        final source = EntityTemplateGenerator.generate(
          const EntityConfig(
            name: 'Order',
            discriminator: 'kind',
            schemaVersion: 2,
            migrateWireName: 'migrateEntity',
            fields: [FieldDefinition(name: 'id', type: 'String')],
          ),
          const [],
        );
        expect(source, contains('schemaVersion: 2'));
        expect(source, contains('migrateWireName: #migrateEntity'));
        expect(source, contains("discriminator: 'kind'"));
      },
    );

    test('the default entity emits no discriminator/schemaVersion', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Order',
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
        const [],
      );
      expect(source, contains('@ZorphyEntity(principalKey: #id)'));
      expect(source, isNot(contains('schemaVersion')));
      expect(source, isNot(contains('migrateWireName')));
    });

    test('intent name and identity emit as symbols', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Pay',
          archetype: ZorphyArchetype.intent,
          replaySafe: true,
          intentName: 'PayIntent',
          intentIdentity: ['target', 'refreshKey'],
          fields: [
            FieldDefinition(name: 'target', type: 'String'),
            FieldDefinition(name: 'refreshKey', type: 'String'),
          ],
        ),
        const [],
      );
      expect(source, contains("name: 'PayIntent'"));
      expect(source, contains('identity: [#target, #refreshKey]'));
    });

    test(
      'a path index emits @ZorphyIndex.path and a symbol index the symbol form',
      () {
        final source = EntityTemplateGenerator.generate(
          EntityConfig(
            name: 'Order',
            indexes: [
              IndexDefinition.parse('customerId,orderNo:unique'),
              IndexDefinition.parsePaths('current.observedAtMillis'),
            ],
            fields: [
              FieldDefinition(name: 'id', type: 'String'),
              FieldDefinition(name: 'customerId', type: 'String'),
              FieldDefinition(name: 'orderNo', type: 'String'),
            ],
          ),
          const [],
        );
        expect(
          source,
          contains('@ZorphyIndex([#customerId, #orderNo], unique: true)'),
        );
        expect(
          source,
          contains("@ZorphyIndex.path(['current.observedAtMillis'])"),
        );
      },
    );
  });

  group('generic entity declarations (issue #1503)', () {
    /// Parses [source] and returns the syntax diagnostics, so a generated
    /// generic scaffold with a broken declaration fails here, not later.
    List<String> syntaxErrors(String source) {
      final result = parseString(content: source, throwIfDiagnostics: false);
      return result.errors.map((d) => d.toString()).toList();
    }

    test('a generic root entity emits its type parameters and parses', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          typeParams: ['T'],
          fields: [FieldDefinition(name: 'value', type: 'T')],
        ),
        const [],
      );

      expect(source, contains(r'class $Box<T>'));
      expect(source, contains('T get value;'));
      expect(syntaxErrors(source), isEmpty);
    });

    test(
      'a generic union root declares the parameters on root and variants',
      () {
        final source = EntityTemplateGenerator.generate(
          const EntityConfig(
            name: 'Shape',
            isSealed: true,
            typeParams: ['T'],
            fields: [FieldDefinition(name: 'requestId', type: 'String')],
            variants: [
              UnionVariantDefinition(
                name: 'Circle',
                fields: [FieldDefinition(name: 'radius', type: 'double')],
              ),
            ],
          ),
          const [],
        );

        expect(source, contains(r'class $Shape<T>'));
        expect(source, contains(r'class $Circle<T>'));
        expect(source, contains(r'implements $Shape<T>'));
        expect(syntaxErrors(source), isEmpty);
      },
    );

    test('a subtype of a generic parent declares the parameters and implements with args', () {
      final source = EntityTemplateGenerator.generateSubtype(
        const EntityConfig(
          name: 'Box',
          typeParams: ['T'],
          fields: [FieldDefinition(name: 'value', type: 'T')],
        ),
        const EntityConfig(
          name: 'Wrapper',
          typeParams: ['T'],
          fields: [FieldDefinition(name: 'inner', type: 'T')],
        ),
        'Box',
        false,
        const [],
      );

      // generateSubtype emits the subtype file only — the parent $Box<T> is
      // covered by the generic-root test. The subtype must declare the
      // inherited type parameter and implement the parent with type args, and
      // its member may use that parameter.
      expect(source, contains(r'class $Wrapper<T>'));
      expect(source, contains(r'implements $Box<T>'));
      expect(source, contains('T get inner;'));
      expect(syntaxErrors(source), isEmpty);
    });

    test(
      'an inline subtype of a generic sealed root declares the parameters',
      () {
        final source = EntityTemplateGenerator.generateInlineSubtype(
          'Square',
          'Shape',
          true,
          const [FieldDefinition(name: 'side', type: 'num')],
          const EntityConfig(name: 'Shape', isSealed: true, typeParams: ['T']),
        );

        expect(source, contains(r'class $Square<T>'));
        expect(source, contains(r'implements $Shape<T>'));
        expect(syntaxErrors(source), isEmpty);
      },
    );

    test(
      'absent and explicit-empty type params produce identical default output',
      () {
        EntityConfig base() => const EntityConfig(
          name: 'Todo',
          fields: [FieldDefinition(name: 'title', type: 'String')],
        );
        final without = EntityTemplateGenerator.generate(base(), const []);
        final withEmpty = EntityTemplateGenerator.generate(
          base().copyWith(typeParams: const []),
          const [],
        );
        expect(withEmpty, without);
        expect(without, isNot(contains('<T>')));
      },
    );
  });
}
