import 'dart:convert';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:dart_style/dart_style.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_test_builder.dart';

/// Minimal `package:zorphy_annotation` stub so `build_test` resolves the
/// annotation constant values in memory, without a real pub resolution.
const String _annotationStub = r'''
library zorphy_annotation;

final class ZorphyValue {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyEntity {
  final Symbol? principalKey;
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyEntity({
    this.principalKey,
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyUnion {
  final String discriminator;
  const ZorphyUnion({this.discriminator = 'kind'});
}
''';

/// `build_test` hands a bare [Matcher] the raw output bytes, so the capture
/// matcher decodes them before recording the emitted source.
final class _Capture extends Matcher {
  _Capture(this.record);

  final void Function(String) record;

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) {
    final text = utf8.decode(item! as List<int>);
    record(text);
    return text.isNotEmpty;
  }

  @override
  Description describe(Description description) =>
      description.add('emits a non-empty contract test');
}

Matcher _capture(void Function(String) record) => _Capture(record);

/// A library plus the generated part beside it: the builder is keyed on the
/// part, so the part is the input and the library carries the archetypes.
Map<String, Object> _libraryWithPart({
  required String path,
  required String archetypes,
  String part = '',
  String partBody = '',
}) {
  final withPart = part.isNotEmpty;
  return <String, Object>{
    'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
    'sample_pkg|lib/$path.dart':
        '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

${withPart ? "part '$part';" : ''}

$archetypes
''',
    if (withPart)
      'sample_pkg|lib/$path.zorphy.dart': "part of '$path.dart';\n\n$partBody",
  };
}

void main() {
  final formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );

  group('ZorphyContractTestBuilder', () {
    test('is keyed on the generated part', () {
      expect(
        ZorphyContractTestBuilder().buildExtensions,
        equals(const <String, List<String>>{
          r'^lib/{{}}.dart': <String>[
            'test/contracts/{{}}_zorphy_contract_test.dart',
          ],
        }),
      );
    });

    test('rejects unsupported builder options', () {
      expect(
        () => zorphyContractTestBuilder(
          BuilderOptions(const <String, dynamic>{'nope': true}),
        ),
        throwsArgumentError,
      );
      expect(zorphyContractTestBuilder(BuilderOptions.empty), isNotNull);
    });

    test('keeps only non-empty string type overrides', () {
      expect(
        readTypeOverrides(<Object?, Object?>{
          1: 'x',
          'a': 2,
          '': 'b',
          'c': '',
          'd': 'e',
        }),
        equals(const <String, String>{'d': 'e'}),
      );
      expect(readTypeOverrides(null), isEmpty);
    });

    test('emits a formatted contract test for @ZorphyValue', () async {
      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        _libraryWithPart(
          path: 'src/durable/zfa_wal_record',
          part: 'zfa_wal_record.zorphy.dart',
          archetypes: r'''
@ZorphyValue()
abstract class $ZfaWalRecord {
  String get streamId;
  int get sequence;
  DateTime get recordedAt;
  String? get checksum;
}
''',
        ),
        rootPackage: 'sample_pkg',
        outputs: <String, Object>{
          'sample_pkg|test/contracts/src/durable/zfa_wal_record_zorphy_contract_test.dart':
              _capture((String actual) => captured = actual),
        },
      );

      final generated = captured!;
      expect(() => formatter.format(generated), returnsNormally);

      expect(
        generated,
        contains(
          "import 'package:sample_pkg/src/durable/zfa_wal_record.dart';",
        ),
      );
      expect(generated, contains('ZfaWalRecord.fromTrusted('));
      expect(generated, contains('ZfaWalRecord.fromWire('));
      expect(generated, contains('BoundaryErr<ZfaWalRecord>'));
      expect(generated, contains("ZfaWalRecord.resolvePath('/sequence')"));

      for (final key in <String>['streamId', 'sequence', 'recordedAt']) {
        expect(generated, contains("v.path == '/$key'"));
      }
      expect(generated, contains('v.expected.isNotEmpty'));
      expect(generated, contains('v.actual.isNotEmpty'));

      // Nullable clearing is unconditional, and an absent nullable key decodes
      // to null rather than to a violation.
      expect(generated, contains('copyWith(checksum: null)'));
      expect(generated, contains('expect(cleared3.checksum, isNull);'));
      expect(generated, contains('expect(cleared3 != updated3, isTrue);'));
      expect(
        generated,
        contains('expect(omittedNullable_3.valueOrNull?.checksum, isNull);'),
      );
      expect(
        generated,
        contains('expect(nullNullable_3.valueOrNull?.checksum, isNull);'),
      );
    });

    test('skips inequality rows for a single-case enum but keeps the copyWith row', () async {
      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        _libraryWithPart(
          path: 'src/mode/single_mode_record',
          part: 'single_mode_record.zorphy.dart',
          archetypes: '''
enum SingleMode { only }

@ZorphyValue()
abstract class \$SingleModeRecord {
  SingleMode get mode;
  String get label;
}
''',
        ),
        rootPackage: 'sample_pkg',
        outputs: <String, Object>{
          'sample_pkg|test/contracts/src/mode/single_mode_record_zorphy_contract_test.dart':
              _capture((String actual) => captured = actual),
        },
      );

      final generated = captured!;
      expect(() => formatter.format(generated), returnsNormally);

      expect(generated, contains('copyWith(mode: SingleMode.only)'));
      expect(
        generated,
        contains('expect(updated0.mode, equals(SingleMode.only));'),
      );
      // A single-case enum cannot mutate, so no inequality is asserted for it…
      expect(
        generated,
        isNot(contains('expect(updated0 != baseline, isTrue);')),
      );
      expect(
        generated,
        isNot(contains('expect(updated0 == baseline, isFalse);')),
      );
      // …while the multi-valued sibling still is, in both directions.
      expect(generated, contains('expect(updated1 != baseline, isTrue);'));
      expect(generated, contains('expect(baseline != updated1, isTrue);'));
    });

    test('falls back to an empty collection for a cyclic element', () async {
      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        _libraryWithPart(
          path: 'src/tree/tree_node',
          part: 'tree_node.zorphy.dart',
          archetypes: r'''
@ZorphyValue()
abstract class $TreeNode {
  String get id;
  List<$TreeNode> get children;
}
''',
        ),
        rootPackage: 'sample_pkg',
        outputs: <String, Object>{
          'sample_pkg|test/contracts/src/tree/tree_node_zorphy_contract_test.dart':
              _capture((String actual) => captured = actual),
        },
      );

      final generated = captured!;
      expect(() => formatter.format(generated), returnsNormally);
      // The element type is non-nullable, so the cyclic list samples empty
      // rather than `[null]`.
      expect(generated, contains('<TreeNode>[]'));
      expect(generated, isNot(contains('[null]')));
    });

    test('merges every archetype of a library into one void main()', () async {
      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        _libraryWithPart(
          path: 'src/session/records',
          part: 'records.zorphy.dart',
          archetypes: r'''
@ZorphyValue()
abstract class $AuditMeta {
  String get traceTag;
  String? get note;
}

@ZorphyEntity()
abstract class $SessionRecord {
  String get sessionId;
  bool get active;
}
''',
        ),
        rootPackage: 'sample_pkg',
        outputs: <String, Object>{
          'sample_pkg|test/contracts/src/session/records_zorphy_contract_test.dart':
              _capture((String actual) => captured = actual),
        },
      );

      final generated = captured!;
      expect(() => formatter.format(generated), returnsNormally);
      expect('void main()'.allMatches(generated), hasLength(1));
      expect(
        "import 'package:sample_pkg/src/session/records.dart';".allMatches(
          generated,
        ),
        hasLength(1),
      );
      expect(generated, contains('AuditMeta generated contract'));
      expect(generated, contains('SessionRecord generated contract'));
    });

    test('emits nothing for a part whose library has no archetypes', () async {
      await testBuilder(
        ZorphyContractTestBuilder(),
        _libraryWithPart(
          path: 'src/util/plain_helper',
          part: 'plain_helper.zorphy.dart',
          archetypes: '''
final class PlainHelper {
  final String label;
  const PlainHelper(this.label);
}
''',
        ),
        rootPackage: 'sample_pkg',
        outputs: const <String, Object>{},
      );
    });

    test('is deterministic across runs', () async {
      final runs = <String>[];
      for (var run = 0; run < 2; run++) {
        await testBuilder(
          zorphyContractTestBuilder(BuilderOptions.empty),
          _libraryWithPart(
            path: 'src/session/session_record',
            part: 'session_record.zorphy.dart',
            archetypes: r'''
@ZorphyEntity()
abstract class $SessionRecord {
  String get sessionId;
  bool get active;
  String? get note;
}
''',
          ),
          rootPackage: 'sample_pkg',
          outputs: <String, Object>{
            'sample_pkg|test/contracts/src/session/session_record_zorphy_contract_test.dart':
                _capture((String actual) => runs.add(actual)),
          },
        );
      }
      expect(runs, hasLength(2));
      expect(runs[0], equals(runs[1]));
    });
  });
}
