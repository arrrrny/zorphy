import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';
import 'package:zorphy_migrator/src/report.dart';

ManualItem _manual({
  String filePath = 'lib/a.dart',
  int line = 7,
  String construct = 'when',
  String reason = 'uses when',
}) {
  return ManualItem(
    filePath: filePath,
    line: line,
    construct: construct,
    reason: reason,
  );
}

void main() {
  group('empty report', () {
    final md = MigrationReport(
      converted: const [],
      manualItems: const [],
    ).toMarkdown();

    test('title and section headers with zero counts', () {
      expect(md, contains('# Model → Zorphy Migration Report'));
      expect(md, contains('## Converted classes (0)'));
      expect(md, contains('## Needs manual attention (0)'));
    });

    test('both sections render _None_ placeholders', () {
      expect(md, contains('_None._'));
      expect(md, contains('_None — clean migration._'));
      expect(md, isNot(contains('- `')));
    });

    test('next steps 1-5 present, exchangeable block absent', () {
      expect(md, contains('1. Remove `freezed` and `freezed_annotation`'));
      expect(md, contains('2. Delete all `*.freezed.dart` files'));
      expect(md, contains('3. Update `part` directives'));
      expect(md, contains('4. Replace `when`/`map` calls'));
      expect(md, contains('5. Run `dart run build_runner build`'));
      expect(md, isNot(contains('For `@ExchangeableObject`')));
      expect(md, isNot(contains('6. Swap the internal-annotations import')));
    });
  });

  group('converted classes', () {
    test('bullet renders class name, path, and no notes dash', () {
      final md = MigrationReport(
        converted: const [ConvertedClass('User', 'lib/user.dart')],
        manualItems: const [],
      ).toMarkdown();
      expect(md, contains('## Converted classes (1)'));
      expect(md, contains('- `User` (lib/user.dart)'));
      expect(md, isNot(contains('- `User` (lib/user.dart) —')));
      expect(md, isNot(contains('_None._')));
    });

    test('notes joined with "; " behind an em dash', () {
      final md = MigrationReport(
        converted: const [
          ConvertedClass('Order', 'lib/order.dart', ['kept getter', 'manual id']),
        ],
        manualItems: const [],
      ).toMarkdown();
      expect(md, contains('- `Order` (lib/order.dart) — kept getter; manual id'));
    });

    test('multiple converted classes each get a bullet', () {
      final md = MigrationReport(
        converted: const [
          ConvertedClass('A', 'lib/a.dart'),
          ConvertedClass('B', 'lib/b.dart'),
        ],
        manualItems: const [],
      ).toMarkdown();
      expect(md, contains('## Converted classes (2)'));
      expect(md, contains('- `A` (lib/a.dart)'));
      expect(md, contains('- `B` (lib/b.dart)'));
    });
  });

  group('manual items', () {
    test('bullet renders path:line, construct, and reason', () {
      final md = MigrationReport(
        converted: const [],
        manualItems: [_manual()],
      ).toMarkdown();
      expect(md, contains('## Needs manual attention (1)'));
      expect(md, contains('- `lib/a.dart:7` — `when`: uses when'));
      expect(md, isNot(contains('_None — clean migration._')));
    });

    test('multiple manual items each get a bullet', () {
      final md = MigrationReport(
        converted: const [],
        manualItems: [
          _manual(),
          _manual(
            filePath: 'lib/b.dart',
            line: 12,
            construct: 'map',
            reason: 'uses map',
          ),
        ],
      ).toMarkdown();
      expect(md, contains('- `lib/b.dart:12` — `map`: uses map'));
    });
  });

  group('exchangeable dialect', () {
    test('adds the exchangeable note and steps 6-8', () {
      final md = MigrationReport(
        converted: const [],
        manualItems: const [],
        hasExchangeable: true,
      ).toMarkdown();
      expect(md, contains('For `@ExchangeableObject`/`@ExchangeableEnum` sources'));
      expect(md, contains('6. Swap the internal-annotations import'));
      expect(md, contains('7. Delete the stale codegen `.g.dart`'));
      expect(md, contains('8. Update barrels'));
      expect(md, contains('`fromMap`→`fromWire`, `toMap`→`toWire`'));
    });
  });
}
