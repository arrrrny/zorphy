import 'model.dart';

/// Renders the markdown migration report.
class MigrationReport {
  final List<ConvertedClass> converted;
  final List<ManualItem> manualItems;

  /// Whether any converted model came from the `@ExchangeableObject` /
  /// `@ExchangeableEnum` dialect (vs freezed) — adjusts the next-steps.
  final bool hasExchangeable;

  MigrationReport({
    required this.converted,
    required this.manualItems,
    this.hasExchangeable = false,
  });

  String toMarkdown() {
    final sb = StringBuffer()
      ..writeln('# Model → Zorphy Migration Report')
      ..writeln()
      ..writeln('## Converted classes (${converted.length})')
      ..writeln();

    if (converted.isEmpty) {
      sb.writeln('_None._');
    } else {
      for (final c in converted) {
        final notes = c.notes.isEmpty ? '' : ' — ${c.notes.join('; ')}';
        sb.writeln('- `${c.className}` (${c.filePath})$notes');
      }
    }

    sb
      ..writeln()
      ..writeln('## Needs manual attention (${manualItems.length})')
      ..writeln();

    if (manualItems.isEmpty) {
      sb.writeln('_None — clean migration._');
    } else {
      for (final m in manualItems) {
        sb.writeln(
          '- `${m.filePath}:${m.line}` — `${m.construct}`: ${m.reason}',
        );
      }
    }

    sb
      ..writeln()
      ..writeln('## Next steps')
      ..writeln()
      ..writeln(
        '1. Remove `freezed` and `freezed_annotation` from pubspec.yaml '
        'and add `zorphy` (dev) + `zorphy_annotation`. If the migrated code '
        'keeps any `@JsonKey` (a preserved annotation or a `@Default` '
        'rewritten to `@JsonKey(defaultValue: …)`), also add `json_annotation` '
        'to pubspec.yaml and import it where the annotation is used: layer 0 '
        'no longer re-exports it (zorphy#1027).',
      )
      ..writeln('2. Delete all `*.freezed.dart` files.')
      ..writeln(
        '3. Update `part` directives: drop `.freezed.dart`, and declare '
        "`part '<library>.zorphy.dart';`. Zorphy never claims `.g.dart` "
        '(zorphy#1019): keep `part \'<library>.g.dart\';` only when '
        'json_serializable / riverpod / freezed still generate it for this '
        'library, and declare both parts when they do.',
      )
      ..writeln(
        '4. Replace `when`/`map` calls with Dart 3 `switch` '
        'expressions on the sealed base.',
      )
      ..writeln('5. Run `dart run build_runner build`, then `dart analyze`.');

    if (hasExchangeable) {
      sb
        ..writeln()
        ..writeln(
          'For `@ExchangeableObject`/`@ExchangeableEnum` sources '
          '(fork codegen, not freezed):',
        )
        ..writeln(
          '6. Swap the internal-annotations import for '
          '`package:zorphy_annotation/zorphy_annotation.dart`, and declare '
          "`part '<library>.zorphy.dart';` in the library. The v3 builder "
          'writes the shared part file but not the directive.',
        )
        ..writeln(
          '7. Move the file into the package\'s zorphy builder scope if the '
          'build.yaml scopes entity generation; keep its `.g.dart` only if '
          'another generator still owns it (zorphy#1019).',
        )
        ..writeln(
          '8. Update barrels to re-export the entity under the '
          '`_`-stripped public name, and glue platform controllers '
          '(`fromMap`→`fromWire`, `toMap`→`toWire`, enum wire '
          '`_value`→`.index`/name).',
        );
    }

    return sb.toString();
  }
}

/// A class the migrator converted successfully.
class ConvertedClass {
  final String className;
  final String filePath;
  final List<String> notes;

  const ConvertedClass(this.className, this.filePath, [this.notes = const []]);
}
