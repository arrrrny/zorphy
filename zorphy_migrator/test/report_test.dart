import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';
import 'package:zorphy_migrator/src/report.dart';

/// The `## Next steps` block every report ends with (freezed dialect).
const _freezedNextSteps = <String>[
  '',
  '## Next steps',
  '',
  '1. Remove `freezed` and `freezed_annotation` from pubspec.yaml '
      'and add `zorphy` (dev) + `zorphy_annotation`. If the migrated code '
      'keeps any `@JsonKey` (a preserved annotation or a `@Default` '
      'rewritten to `@JsonKey(defaultValue: …)`), also add `json_annotation` '
      'to pubspec.yaml and import it where the annotation is used: layer 0 '
      'no longer re-exports it (zorphy#1027).',
  '2. Delete all `*.freezed.dart` files.',
  '3. Update `part` directives: drop `.freezed.dart`, and declare '
      "`part '<library>.zorphy.dart';`. Zorphy never claims `.g.dart` "
      '(zorphy#1019): keep `part \'<library>.g.dart\';` only when '
      'json_serializable / riverpod / freezed still generate it for this '
      'library, and declare both parts when they do.',
  '4. Replace `when`/`map` calls with Dart 3 `switch` '
      'expressions on the sealed base.',
  '5. Run `dart run build_runner build`, then `dart analyze`.',
  '',
];

/// The `@ExchangeableObject` addendum, written only when the run migrated at
/// least one class from that dialect.
const _exchangeableNextSteps = <String>[
  '',
  'For `@ExchangeableObject`/`@ExchangeableEnum` sources '
      '(fork codegen, not freezed):',
  '6. Swap the internal-annotations import for '
      '`package:zorphy_annotation/zorphy_annotation.dart`, and declare '
      "`part '<library>.zorphy.dart';` in the library. The v3 builder "
      'writes the shared part file but not the directive.',
  "7. Move the file into the package's zorphy builder scope if the "
      'build.yaml scopes entity generation; keep its `.g.dart` only if '
      'another generator still owns it (zorphy#1019).',
  '8. Update barrels to re-export the entity under the '
      '`_`-stripped public name, and glue platform controllers '
      '(`fromMap`→`fromWire`, `toMap`→`toWire`, enum wire '
      '`_value`→`.index`/name).',
  '',
];

void main() {
  group('MigrationReport.toMarkdown', () {
    // The report is the command's whole human-facing product, so the tests
    // pin the ENTIRE document. Asserting the summary headings only let
    // counter, note-joining and line-emission changes through unobserved
    // (issue #825): every dropped `writeln`, every negated `isEmpty` and
    // every unrendered entry is a diff against the expected document.

    test('an empty run renders the two `_None_` placeholders', () {
      final markdown = MigrationReport(
        converted: const [],
        manualItems: const [],
      ).toMarkdown();

      expect(
        markdown,
        <String>[
          '# Model → Zorphy Migration Report',
          '',
          '## Converted classes (0)',
          '',
          '_None._',
          '',
          '## Needs manual attention (0)',
          '',
          '_None — clean migration._',
          ..._freezedNextSteps,
        ].join('\n'),
      );
    });

    test('converted classes carry their path, notes and the count', () {
      final markdown = MigrationReport(
        converted: const [
          ConvertedClass('User', '/x/user.dart'),
          ConvertedClass('Cart', '/x/cart.dart', ['entity: principalKey #id']),
        ],
        manualItems: const [],
      ).toMarkdown();

      expect(
        markdown,
        <String>[
          '# Model → Zorphy Migration Report',
          '',
          '## Converted classes (2)',
          '',
          '- `User` (/x/user.dart)',
          '- `Cart` (/x/cart.dart) — entity: principalKey #id',
          '',
          '## Needs manual attention (0)',
          '',
          '_None — clean migration._',
          ..._freezedNextSteps,
        ].join('\n'),
      );
    });

    test('several notes on one class are joined with `; `', () {
      final markdown = MigrationReport(
        converted: const [
          ConvertedClass('Cart', '/x/cart.dart', [
            'entity: principalKey #id',
            '4 fields',
          ]),
        ],
        manualItems: const [],
      ).toMarkdown();

      expect(
        markdown,
        contains(
          '- `Cart` (/x/cart.dart) — entity: principalKey #id; 4 fields',
        ),
      );
    });

    test('manual items render every file:line — construct — reason', () {
      final markdown = MigrationReport(
        converted: const [],
        manualItems: const [
          ManualItem(
            filePath: '/x/user.dart',
            line: 12,
            construct: 'User.copyWith',
            reason: 'custom method in class body',
          ),
          ManualItem(
            filePath: '/x/cart.dart',
            line: 3,
            construct: 'Cart',
            reason: 'non-factory constructor — migrate by hand',
          ),
        ],
      ).toMarkdown();

      expect(
        markdown,
        <String>[
          '# Model → Zorphy Migration Report',
          '',
          '## Converted classes (0)',
          '',
          '_None._',
          '',
          '## Needs manual attention (2)',
          '',
          '- `/x/user.dart:12` — `User.copyWith`: custom method in class body',
          '- `/x/cart.dart:3` — `Cart`: '
              'non-factory constructor — migrate by hand',
          ..._freezedNextSteps,
        ].join('\n'),
      );
    });

    test('an exchangeable run appends the fork-codegen next steps', () {
      final markdown = MigrationReport(
        converted: const [ConvertedClass('URLRequest', '/x/url_request.dart')],
        manualItems: const [],
        hasExchangeable: true,
      ).toMarkdown();

      expect(
        markdown,
        startsWith(
          <String>[
            '# Model → Zorphy Migration Report',
            '',
            '## Converted classes (1)',
            '',
            '- `URLRequest` (/x/url_request.dart)',
            '',
            '## Needs manual attention (0)',
            '',
            '_None — clean migration._',
            ..._freezedNextSteps,
          ].join('\n'),
        ),
      );
    });

    test('the fork-codegen block lists steps 6-8 once, after step 5', () {
      final markdown = MigrationReport(
        converted: const [ConvertedClass('URLRequest', '/x/url_request.dart')],
        manualItems: const [],
        hasExchangeable: true,
      ).toMarkdown();

      expect(
        markdown,
        endsWith(
          <String>[
            '5. Run `dart run build_runner build`, then `dart analyze`.',
            ..._exchangeableNextSteps,
          ].join('\n'),
        ),
      );
      expect(markdown, isNot(contains('9. ')));
    });
  });
}
