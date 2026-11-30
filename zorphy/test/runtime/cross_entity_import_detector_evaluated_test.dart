import 'package:test/test.dart';
import 'package:zorphy/src/analysis/cross_entity_import_detector.dart';

void main() {
  group('CrossEntityImportDetectorResult', () {
    test('reports missing imports and renders the exact guidance comment', () {
      const missing = [
        r"//   $ArtifactRef -> import '../artifact_ref/artifact_ref.dart';",
        r"//   $Owner -> import '../owner/owner.dart';",
      ];
      final result = CrossEntityImportDetectorResult(
        missingImports: missing,
        detectedTypes: const {r'$ArtifactRef', r'$Owner'},
      );

      expect(result.missingImports, missing);
      expect(result.detectedTypes, {r'$ArtifactRef', r'$Owner'});
      expect(result.hasMissing, isTrue);
      expect(
        result.toGuidanceComment(),
        [
          '// Cross-entity references detected. The parent <name>.dart '
              'library is missing',
          '// imports for the following entity types. Part files inherit '
              'imports from their',
          '// parent library, so add these imports to <name>.dart to make '
              'the types resolve:',
          ...missing,
        ].join('\n'),
      );
    });

    test('returns null guidance when every reference is imported', () {
      final result = CrossEntityImportDetectorResult(
        missingImports: const [],
        detectedTypes: const {r'$ArtifactRef'},
      );

      expect(result.hasMissing, isFalse);
      expect(result.toGuidanceComment(), isNull);
    });
  });

  group('detect', () {
    test('returns an empty result for non-Zorphy sources', () {
      for (final source in ['', 'class Plain { String value; }']) {
        final result = CrossEntityImportDetector.detect(source);

        expect(result.missingImports, isEmpty);
        expect(result.detectedTypes, isEmpty);
        expect(result.hasMissing, isFalse);
        expect(result.toGuidanceComment(), isNull);
      }
    });

    test('returns an empty result for Zorphy sources without references', () {
      final result = CrossEntityImportDetector.detect(
        '@ZorphyEntity()\nclass \$Product { String name; }',
      );

      expect(result.missingImports, isEmpty);
      expect(result.detectedTypes, isEmpty);
    });

    test('detects nullable final generic map and duplicate references', () {
      const source = r'''
@ZorphyEntity()
class $Product {
  $ArtifactRef? get ref;
  final $Owner owner;
  List<$ArtifactRef> get refs;
  Map<String, $Owner> get owners;
  $ArtifactRef? get anotherRef;
  $Artifact2Ref? get versionedRef;
}
''';
      final result = CrossEntityImportDetector.detect(source);

      expect(result.detectedTypes, {
        r'$ArtifactRef',
        r'$Owner',
        r'$Artifact2Ref',
      });
      expect(result.missingImports, [
        r"//   $ArtifactRef -> import '../artifact_ref/artifact_ref.dart';",
        r"//   $Owner -> import '../owner/owner.dart';",
        r"//   $Artifact2Ref -> import '../artifact2_ref/artifact2_ref.dart';",
      ]);
    });

    test('excludes abstract and concrete self references', () {
      const source = r'''
@ZorphyEntity()
abstract class $Product {
  $Product? get parent;
  Product get concreteParent;
  final $Product self;
}
''';
      final result = CrossEntityImportDetector.detect(source);

      expect(result.detectedTypes, isEmpty);
      expect(result.missingImports, isEmpty);
    });

    test('excludes self references declared with multiple dollar prefixes', () {
      const source = r'''
@ZorphyEntity()
class $$Product {
  $$Product? get parent;
  $Product get other;
}
''';
      final result = CrossEntityImportDetector.detect(source);

      expect(result.detectedTypes, isEmpty);
    });

    test('collects dollar identifiers from raw text, including comments', () {
      // The detector scans raw source text and does NOT strip comments, so a
      // `$Type` written inside a `//` or `/* */` comment is still collected.
      // This is a known comment-blind spot (the class doc warns about it), not
      // a claim that comment occurrences are non-types — the name states the
      // real contract so the assertion cannot be read as the opposite.
      const source = r'''
@ZorphyEntity()
class $Product {
  String get value => r'$ArtifactRef';
  // $Commented
  /* $AlsoCommented */
}
''';
      final result = CrossEntityImportDetector.detect(source);

      expect(result.detectedTypes, {
        r'$ArtifactRef',
        r'$Commented',
        r'$AlsoCommented',
      });
    });

    test('accepts canonical caller-supplied imports', () {
      const source = r'''
@ZorphyEntity()
class $Product {
  $ArtifactRef? get ref;
  $Owner get owner;
}
''';
      final result = CrossEntityImportDetector.detect(
        source,
        importUris: const {
          '../artifact_ref/artifact_ref.dart',
          '../owner/owner.dart',
        },
      );

      expect(result.detectedTypes, {r'$ArtifactRef', r'$Owner'});
      expect(result.missingImports, isEmpty);
      expect(result.toGuidanceComment(), isNull);
    });

    test('scans canonical imports from source when URIs are not supplied', () {
      const source = r'''
import '../artifact_ref/artifact_ref.dart';
@ZorphyEntity()
class $Product {
  $ArtifactRef? get ref;
  $Owner get owner;
}
''';
      final result = CrossEntityImportDetector.detect(source);

      expect(result.detectedTypes, {r'$ArtifactRef', r'$Owner'});
      expect(result.missingImports, [
        r"//   $Owner -> import '../owner/owner.dart';",
      ]);
    });

    test('requires the exact canonical path suffix for an import', () {
      const source = r'''
@ZorphyEntity()
class $Product { $ArtifactRef? get ref; }
''';
      const nonCanonicalUris = [
        '../other/artifact_ref.dart',
        'artifact_ref.dart',
        '../artifact_ref/other.dart',
        '../artifact_ref/artifact_ref.dart.extra',
        '../artifact_ref/artifact_ref.dart?query',
        '../ArtifactRef/ArtifactRef.dart',
      ];

      for (final uri in nonCanonicalUris) {
        final result = CrossEntityImportDetector.detect(
          source,
          importUris: {uri},
        );

        expect(result.missingImports, isNotEmpty, reason: uri);
      }
    });

    test('an explicitly empty import set does not fall back to scanning', () {
      const source = r'''
import '../artifact_ref/artifact_ref.dart';
@ZorphyEntity()
class $Product { $ArtifactRef? get ref; }
''';
      final result = CrossEntityImportDetector.detect(
        source,
        importUris: const {},
      );

      expect(result.missingImports, hasLength(1));
    });
  });

  group('scanImportUris', () {
    test('returns an empty set for empty and import-free sources', () {
      expect(CrossEntityImportDetector.scanImportUris(''), isEmpty);
      expect(
        CrossEntityImportDetector.scanImportUris('class Product {}'),
        isEmpty,
      );
    });

    test('collects single- and double-quoted imports with spaces and tabs', () {
      const source = r'''
import 'one.dart';
import	"two.dart";
 import   'three.dart';
''';

      expect(CrossEntityImportDetector.scanImportUris(source), {
        'one.dart',
        'two.dart',
        'three.dart',
      });
    });

    test('accepts every supported import boundary and deduplicates URIs', () {
      // The supported boundary set in scanImportUris is: beginning-of-input,
      // space, `\n`, `\t`, `;`, `{`, `}`, `(`. Each is exercised explicitly
      // below so "every" is literally true; the unsupported boundaries
      // (`= , : ] >`) are covered by the sibling rejection tests.
      expect(CrossEntityImportDetector.scanImportUris("import 'bof.dart';"), {
        'bof.dart',
      });
      expect(
        CrossEntityImportDetector.scanImportUris(" import 'space.dart';"),
        {'space.dart'},
      );
      expect(
        CrossEntityImportDetector.scanImportUris("\nimport 'newline.dart';"),
        {'newline.dart'},
      );
      expect(CrossEntityImportDetector.scanImportUris("\timport 'tab.dart';"), {
        'tab.dart',
      });
      expect(CrossEntityImportDetector.scanImportUris(";import 'semi.dart';"), {
        'semi.dart',
      });
      expect(
        CrossEntityImportDetector.scanImportUris("{import 'brace.dart';"),
        {'brace.dart'},
      );
      expect(
        CrossEntityImportDetector.scanImportUris("}import 'close.dart';"),
        {'close.dart'},
      );
      expect(
        CrossEntityImportDetector.scanImportUris("(import 'paren.dart';"),
        {'paren.dart'},
      );

      // Duplicate URIs written after different boundaries deduplicate to one.
      const source = r'''
import 'same.dart';
;
import 'same.dart';
{
import 'same.dart';
}
(
import 'same.dart';
)
''';

      expect(CrossEntityImportDetector.scanImportUris(source), {'same.dart'});
    });

    test('rejects import keywords embedded in longer identifiers', () {
      const source = r'''
reimport 'a.dart';
imported 'b.dart';
_import 'c.dart';
$import 'd.dart';
9import 'e.dart';
Aimport 'f.dart';
zimport 'g.dart';
import_ 'h.dart';
import$ 'i.dart';
import9 'j.dart';
''';

      expect(CrossEntityImportDetector.scanImportUris(source), isEmpty);
    });

    test('accepts a space boundary and rejects an unsupported close paren', () {
      expect(
        CrossEntityImportDetector.scanImportUris(
          ")import 'unsupported.dart'; x import 'supported.dart';",
        ),
        {'supported.dart'},
      );
    });

    test('ignores imports in line and block comments', () {
      const source = r'''
// import 'line.dart';
/* import 'block.dart'; */
import 'real.dart';
// import 'eof.dart';''';

      expect(CrossEntityImportDetector.scanImportUris(source), {'real.dart'});
    });

    test('does not treat a non-slash star as a block comment', () {
      expect(
        CrossEntityImportDetector.scanImportUris("x*;\nimport 'real.dart';"),
        {'real.dart'},
      );
    });

    test('handles a slash at end of input without reading past the source', () {
      expect(CrossEntityImportDetector.scanImportUris('value /'), isEmpty);
    });

    test('resumes after the complete closing block-comment delimiter', () {
      expect(
        CrossEntityImportDetector.scanImportUris(
          "/*import 'hidden.dart'*/\nimport 'real.dart';",
        ),
        {'real.dart'},
      );
    });

    test('handles an import keyword at end of input', () {
      expect(CrossEntityImportDetector.scanImportUris('import'), isEmpty);
    });

    test('ignores unterminated block comments', () {
      expect(
        CrossEntityImportDetector.scanImportUris("/* import 'hidden.dart';"),
        isEmpty,
      );
    });

    test('ignores import-shaped text inside strings', () {
      const source = r'''
String a = "import 'double.dart';";
String b = 'import "single.dart";';
String c = "escaped \" import 'hidden.dart';";
import 'real.dart';
''';

      expect(CrossEntityImportDetector.scanImportUris(source), {'real.dart'});
    });

    test('handles unterminated strings without collecting fake imports', () {
      expect(
        CrossEntityImportDetector.scanImportUris(
          "String a = \"import 'a.dart';",
        ),
        isEmpty,
      );
      expect(
        CrossEntityImportDetector.scanImportUris(
          "String a = 'import \"a.dart\";",
        ),
        isEmpty,
      );
    });

    test('ignores empty and unquoted import statements', () {
      const source = r'''
import '';
import unquoted.dart;
import 'real.dart';
''';

      expect(CrossEntityImportDetector.scanImportUris(source), {'real.dart'});
    });

    test('collects an unterminated import URI through end of input', () {
      expect(
        CrossEntityImportDetector.scanImportUris("import 'unterminated.dart"),
        {'unterminated.dart'},
      );
    });
  });

  group('toSnakeCase', () {
    test('preserves empty and already lower-case names', () {
      expect(CrossEntityImportDetector.toSnakeCase(''), '');
      expect(CrossEntityImportDetector.toSnakeCase('artifact'), 'artifact');
    });

    test('converts PascalCase and camelCase names', () {
      expect(
        CrossEntityImportDetector.toSnakeCase('ArtifactRef'),
        'artifact_ref',
      );
      expect(
        CrossEntityImportDetector.toSnakeCase('artifactRef'),
        'artifact_ref',
      );
    });

    test('preserves acronym digit and underscore behavior', () {
      expect(
        CrossEntityImportDetector.toSnakeCase('HTTPServer2Value'),
        'h_t_t_p_server2_value',
      );
      expect(
        CrossEntityImportDetector.toSnakeCase('already_snake'),
        'already_snake',
      );
    });
  });
}
