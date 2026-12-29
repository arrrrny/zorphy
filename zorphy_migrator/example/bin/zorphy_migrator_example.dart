/// Self-verifying runnable example for `package:zorphy_migrator` and the
/// `zorphy_migrator` CLI (`REQ-18` from `EXAMPLE_PLAN.md`).
///
/// Run from `zorphy_migrator/example/`:
/// ```bash
/// dart pub get
/// dart format --output=none --set-exit-if-changed .
/// dart analyze --fatal-infos
/// dart run
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:zorphy_migrator/zorphy_migrator.dart';

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

String _migratorRootDir() {
  final current = Directory.current.path;
  if (p.basename(current) == 'example' &&
      p.basename(p.dirname(current)) == 'zorphy_migrator') {
    return p.dirname(current);
  }
  return p.normalize(p.join(current, 'zorphy_migrator'));
}

/// Creates a tiny offline package stub so `FreezedDetector` can resolve
/// `package:freezed_annotation` and `package:json_annotation` with zero
/// network access.
void _writeOfflineAnnotationStubs(Directory projectDir) {
  final freezedLib = Directory(
    p.join(projectDir.path, 'stubs', 'freezed_annotation', 'lib'),
  )..createSync(recursive: true);
  File(p.join(freezedLib.path, 'freezed_annotation.dart')).writeAsStringSync('''
class Freezed {
  final bool? equal;
  final bool? toJson;
  const Freezed({this.equal, this.toJson});
}
const freezed = Freezed();
class Default {
  final Object? defaultValue;
  const Default(this.defaultValue);
}
''');
  final jsonLib = Directory(
    p.join(projectDir.path, 'stubs', 'json_annotation', 'lib'),
  )..createSync(recursive: true);
  File(p.join(jsonLib.path, 'json_annotation.dart')).writeAsStringSync('''
class JsonKey {
  final String? name;
  final Object? defaultValue;
  const JsonKey({this.name, this.defaultValue});
}
''');
  final dartTool = Directory(p.join(projectDir.path, '.dart_tool'))
    ..createSync(recursive: true);
  final pkgConfig = {
    'configVersion': 2,
    'packages': [
      {
        'name': 'freezed_annotation',
        'rootUri': '../stubs/freezed_annotation',
        'packageUri': 'lib/',
        'languageVersion': '3.0',
      },
      {
        'name': 'json_annotation',
        'rootUri': '../stubs/json_annotation',
        'packageUri': 'lib/',
        'languageVersion': '3.0',
      },
    ],
  };
  File(p.join(dartTool.path, 'package_config.json'))
      .writeAsStringSync(jsonEncode(pkgConfig));
}

Future<void> main() async {
  final migratorRoot = _migratorRootDir();
  final cliScript = p.join(migratorRoot, 'bin', 'zorphy_migrator.dart');
  final tempDir = Directory.systemTemp.createTempSync('zorphy_migrator_ex_');

  try {
    _writeOfflineAnnotationStubs(tempDir);
    final libDir = Directory(p.join(tempDir.path, 'lib'))..createSync();

    // 1. Freezed fixtures: simple entity with @Default & @JsonKey, plus union
    //    and a manual-attention item (custom method).
    final freezedFile = File(p.join(libDir.path, 'account.dart'));
    const freezedSource = r'''
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:json_annotation/json_annotation.dart';

part 'account.freezed.dart';

@freezed
class Account with _$Account {
  const factory Account({
    required String id,
    @Default('guest') String role,
    @JsonKey(name: 'display_name') required String displayName,
  }) = _Account;
}
''';
    freezedFile.writeAsStringSync(freezedSource);

    final unionFile = File(p.join(libDir.path, 'auth_state.dart'));
    unionFile.writeAsStringSync(r'''
import 'package:freezed_annotation/freezed_annotation.dart';

part 'auth_state.freezed.dart';

@freezed
sealed class AuthState with _$AuthState {
  const factory AuthState.signedOut() = SignedOut;
  const factory AuthState.signedIn(String userId) = SignedIn;
}
''');

    final manualFile = File(p.join(libDir.path, 'legacy_widget.dart'));
    manualFile.writeAsStringSync(r'''
import 'package:freezed_annotation/freezed_annotation.dart';

@freezed
class LegacyWidget with _$LegacyWidget {
  const factory LegacyWidget({required String id}) = _LegacyWidget;
  String describe() => id;
}
''');

    // 2. ExchangeableObject and ExchangeableEnum fixtures.
    final exchangeableFile = File(p.join(libDir.path, 'exchangeable.dart'));
    exchangeableFile.writeAsStringSync(r'''
class ExchangeableObject {
  const ExchangeableObject();
}
class ExchangeableEnum {
  const ExchangeableEnum();
}

@ExchangeableObject()
class NavAction_ {
  final String route;
  final bool animated;
  const NavAction_({required this.route, this.animated = true});
}

@ExchangeableEnum()
class NavMode_ {
  final int _value;
  const NavMode_._internal(this._value);
  static const push = NavMode_._internal(0);
  static const replace = NavMode_._internal(1);
}
''');

    // Detect both dialects programmatically.
    final freezedModels = await FreezedDetector().detect([
      freezedFile.path,
      unionFile.path,
      manualFile.path,
    ]);
    _expect(
      freezedModels.any((m) => m.dialect == ModelDialect.freezed),
      'FreezedDetector detects ModelDialect.freezed',
    );
    _expect(
      freezedModels.any((m) => m.name == 'AuthState' && m.isUnion),
      'FreezedDetector detects sealed union',
    );
    _expect(
      freezedModels.any((m) => m.name == 'LegacyWidget' && !m.isMigratable),
      'FreezedDetector flags custom method as ManualItem',
    );

    final exchModels = await ExchangeableDetector().detect([
      exchangeableFile.path,
    ]);
    _expect(
      exchModels.any((m) => m.dialect == ModelDialect.exchangeableObject),
      'ExchangeableDetector detects exchangeableObject',
    );
    _expect(
      exchModels.any((m) => m.dialect == ModelDialect.exchangeableEnum),
      'ExchangeableDetector detects exchangeableEnum',
    );

    // Render v3 archetypes and confirm zero presets + @JsonKey preservation.
    final renderer = ZorphyRenderer(
      siblingClassNames: {
        for (final m in [...freezedModels, ...exchModels]) m.name,
      },
    );
    final accountModel = freezedModels.firstWhere((m) => m.name == 'Account');
    final renderedAccount = renderer.render(accountModel);
    _expect(
      renderedAccount.contains('@ZorphyEntity'),
      'Account renders as @ZorphyEntity',
    );
    _expect(
      renderedAccount.contains("@JsonKey(defaultValue: 'guest')"),
      '@Default converts to @JsonKey(defaultValue: ...)',
    );
    _expect(
      renderedAccount.contains("@JsonKey(name: 'display_name')"),
      'existing @JsonKey preserved',
    );
    _expect(!renderedAccount.contains('preset:'), 'no v2 preset emitted');

    // Verify FreezedField, UnionVariant, ManualItem, ConvertedClass,
    // MigrationReport, SpanReplacement, replacementsFor, Rewriter.
    const sampleField = FreezedField(
      name: 'title',
      type: 'String',
      isRequired: true,
    );
    const sampleVariant = UnionVariant(
      className: 'Ok',
      factoryName: 'ok',
      fields: [sampleField],
    );
    const sampleManual = ManualItem(
      filePath: 'lib/a.dart',
      line: 10,
      construct: 'Foo.bar',
      reason: 'custom method',
    );
    final sampleModel = FreezedClassModel(
      name: 'Sample',
      filePath: 'lib/a.dart',
      typeParameters: const [],
      fields: const [sampleField],
      variants: const [sampleVariant],
      hasFromJson: true,
      hasToJson: false,
      isUnfreezed: false,
      manualItems: const [],
      spanStart: 0,
      spanEnd: 6,
    );
    final reps = replacementsFor([sampleModel], (_) => 'NEW');
    final SpanReplacement firstRep = reps.single;
    _expect(
      reps.length == 1 && firstRep.start == 0 && firstRep.end == 6,
      'replacementsFor',
    );

    final rewriter = Rewriter();
    final applied = rewriter.applySpans('OLDXYZ', reps);
    _expect(applied == 'NEW', 'Rewriter.applySpans');
    final withImport = rewriter.ensureJsonAnnotationImport(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n@JsonKey() String a;",
    );
    _expect(
      withImport.contains(Rewriter.jsonAnnotationImport),
      'ensureJsonAnnotationImport inserts import',
    );
    _expect(
      rewriter.unifiedDiff('a\nb\n', 'a\nc\n', 'f.dart').contains('-b'),
      'unifiedDiff emits hunk',
    );
    final report = MigrationReport(
      converted: const [ConvertedClass('Account', 'lib/account.dart')],
      manualItems: const [sampleManual],
      hasExchangeable: true,
    );
    final markdown = report.toMarkdown();
    _expect(
      markdown.contains('Account') && markdown.contains('Foo.bar'),
      'report markdown',
    );

    // Programmatic MigratorCli with custom detector.
    final fakeCli = MigratorCli(
      detectModels: (_) async => [
        FreezedClassModel(
          name: 'Dummy',
          filePath: freezedFile.path,
          typeParameters: const [],
          fields: const [],
          variants: const [],
          hasFromJson: false,
          hasToJson: false,
          isUnfreezed: false,
          manualItems: const [sampleManual],
          spanStart: 0,
          spanEnd: 0,
        ),
      ],
    );
    final manualExit = await fakeCli.run([
      'migrate',
      libDir.path,
      '--dry-run',
      '--fail-on-manual',
    ]);
    _expect(
      manualExit == MigratorCli.exitManualItems,
      'MigratorCli exit 1 on manual',
    );

    // Subprocess CLI: --dry-run leaves disk untouched.
    final dryRes = await Process.run(Platform.resolvedExecutable, [
      cliScript,
      'migrate',
      libDir.path,
      '--dry-run',
    ]);
    _expect(dryRes.exitCode == 0, 'CLI --dry-run exits 0: ${dryRes.stderr}');
    _expect(
      freezedFile.readAsStringSync() == freezedSource,
      '--dry-run does not modify source file',
    );

    // Subprocess CLI: --fail-on-manual exits 1.
    final failRes = await Process.run(Platform.resolvedExecutable, [
      cliScript,
      'migrate',
      libDir.path,
      '--dry-run',
      '--fail-on-manual',
    ]);
    _expect(
      failRes.exitCode == 1,
      '--fail-on-manual exits 1 when ManualItem emitted (got ${failRes.exitCode})',
    );

    // Subprocess CLI: --apply --report MIGRATION.md rewrites disk & writes report.
    final reportFile = File(p.join(tempDir.path, 'MIGRATION.md'));
    final applyRes = await Process.run(Platform.resolvedExecutable, [
      cliScript,
      'migrate',
      libDir.path,
      '--apply',
      '--report',
      reportFile.path,
    ]);
    _expect(applyRes.exitCode == 0, 'CLI --apply exits 0: ${applyRes.stderr}');
    _expect(
      freezedFile.readAsStringSync().contains('@ZorphyEntity'),
      '--apply rewrites freezed entity to @ZorphyEntity',
    );
    _expect(reportFile.existsSync(), '--report writes MIGRATION.md');
    _expect(
      reportFile.readAsStringSync().contains(
        '# Model → Zorphy Migration Report',
      ),
      'MIGRATION.md contains report heading',
    );

    print('[PASS] REQ-18: Freezed & Exchangeable Migrator');
    print('ALL CHECKS PASSED');
  } finally {
    tempDir.deleteSync(recursive: true);
  }
}
