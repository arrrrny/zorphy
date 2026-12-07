import 'dart:convert';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:dart_style/dart_style.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_test_builder.dart';

/// Minimal `package:zorphy_annotation` stub so `build_test` can resolve the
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

final class ZorphyField {
  final String? wireName;
  const ZorphyField({this.wireName});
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

void main() {
  final formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );

  group('ZorphyContractTestBuilder', () {
    test('declares the lib -> test/contracts extension', () {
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

    test('emits a formatted contract test for @ZorphyValue', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaWalRecord {
  String get streamId;
  int get sequence;
  DateTime get recordedAt;
  String? get checksum;
}
''';

      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        <String, Object>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/durable/zfa_wal_record.dart': source,
        },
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

      // Round-trip, equality symmetry and pointer resolution.
      expect(generated, contains("ZfaWalRecord.resolvePath('/sequence')"));
      expect(generated, contains("ZfaWalRecord.resolvePath('/checksum')"));

      // Boundary rows name the pointer, and the diagnostic pair is non-empty.
      // Formatted output wraps the predicate, so each clause is asserted on
      // its own rather than as one rendered line.
      for (final key in <String>['streamId', 'sequence', 'recordedAt']) {
        expect(generated, contains("v.path == '/$key'"));
      }
      expect(generated, contains('v.expected.isNotEmpty'));
      expect(generated, contains('v.actual.isNotEmpty'));

      // Nullable clearing is unconditional, and an absent nullable key decodes
      // to null rather than to a violation.
      expect(generated, contains('copyWith(checksum: null)'));
      expect(generated, contains('expect(cleared_3.checksum, isNull);'));
      expect(generated, contains('expect(cleared_3 != updated_3, isTrue);'));
      expect(
        generated,
        contains('expect(omittedNullable_3.valueOrNull?.checksum, isNull);'),
      );
      expect(
        generated,
        contains('expect(nullNullable_3.valueOrNull?.checksum, isNull);'),
      );
    });

    test('merges every archetype of a library into one void main()', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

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
''';

      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        <String, Object>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/session/records.dart': source,
        },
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

    test('emits nothing for a library without archetypes', () async {
      const source = '''
final class PlainHelper {
  final String label;
  const PlainHelper(this.label);
}
''';

      await testBuilder(
        ZorphyContractTestBuilder(),
        <String, Object>{'sample_pkg|lib/src/util/plain_helper.dart': source},
        rootPackage: 'sample_pkg',
        outputs: const <String, Object>{},
      );
    });

    test('skips generated .zorphy.dart and .g.dart parts', () async {
      const source = '''
part of 'record.dart';

final class Record {
  const Record();
}
''';

      await testBuilder(
        ZorphyContractTestBuilder(),
        <String, Object>{
          'sample_pkg|lib/src/record.zorphy.dart': source,
          'sample_pkg|lib/src/record.g.dart': source,
        },
        rootPackage: 'sample_pkg',
        outputs: const <String, Object>{},
      );
    });

    test('is deterministic across runs', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity()
abstract class $SessionRecord {
  String get sessionId;
  bool get active;
  String? get note;
}
''';

      final runs = <String>[];
      for (var run = 0; run < 2; run++) {
        await testBuilder(
          zorphyContractTestBuilder(BuilderOptions.empty),
          <String, Object>{
            'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
            'sample_pkg|lib/src/session/session_record.dart': source,
          },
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
