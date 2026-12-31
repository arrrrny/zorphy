import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/exchangeable_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Writes [source] to a fresh temp file and detects it with the real
/// [ExchangeableDetector]. The detector exercises
/// `lib/src/exchangeable_detector_internal.dart` (the unmirrored part
/// library) through its public entry point; every input is self-contained
/// (no imports) so detection is purely syntactic, exactly like the checked-in
/// fixtures.
Future<List<FreezedClassModel>> detectSource(String source) async {
  final dir = await Directory.systemTemp.createTemp('exch_det_');
  addTearDown(() => dir.delete(recursive: true));
  final file = File(p.join(dir.path, 'input.dart'))..writeAsStringSync(source);
  return ExchangeableDetector().detect([file.path]);
}

void main() {
  group('exchangeable_detector_internal — enum model building', () {
    test('detects exchangeable enum with explicit wire annotations and returns exact field map', () async {
      final models = await detectSource('''
@ExchangeableEnum()
class WireMode_ {
  final int _value;
  const WireMode_._internal(this._value);
  static const LOW = const WireMode_._internal(10);
  static const HIGH = const WireMode_._internal(20);
  static const LABEL = const WireMode_._internal('high');
}
''');

      expect(models, hasLength(1));
      final mode = models.single;
      expect(mode.name, 'WireMode');
      expect(mode.dialect, ModelDialect.exchangeableEnum);
      // Exact member map: declaration order preserved.
      expect(mode.enumMembers, ['LOW', 'HIGH', 'LABEL']);
      // Exact wire map: two non-sequential ints (10, 20) and one string
      // ('high') that differs from its member name — each reported.
      expect(mode.informationalItems, hasLength(2));
      final reasons = mode.informationalItems.map((i) => i.reason).toList();
      expect(
        reasons.any(
          (r) => r.contains('10, 20') && r.contains('not sequential'),
        ),
        isTrue,
        reason: 'int wire values must be reported with the exact map',
      );
      expect(
        reasons.any(
          (r) => r.contains("'high'") && r.contains('string-wire glue by hand'),
        ),
        isTrue,
        reason: 'string wire value must be reported with the exact value',
      );
      // Informational only: the enum still converts.
      expect(mode.manualItems, isEmpty);
      expect(mode.isMigratable, isTrue);
    });

    test(
      'ignores non-exchangeable plain Dart enum without @ZorphyEnum',
      () async {
        final models = await detectSource('''
enum Plain {
  red,
  green,
  blue,
}

@ExchangeableEnum()
class Tagged_ {
  final int _value;
  const Tagged_._internal(this._value);
  static const ONE = const Tagged_._internal(0);
}
''');

        // The plain Dart `enum` (no annotation) is never a ClassDeclaration
        // and is not reported; only the annotated exchangeable enum is.
        expect(models, hasLength(1));
        expect(models.single.name, 'Tagged');
        expect(models.single.dialect, ModelDialect.exchangeableEnum);
        expect(models.single.enumMembers, ['ONE']);
      },
    );

    test('handles generic and nested enum references without throwing on unresolved types', () async {
      final models = await detectSource('''
@ExchangeableEnum()
class Status_ {
  final int _value;
  const Status_._internal(this._value);
  static const OK = const Status_._internal(0);
  static const BAD = const Status_._internal(1);
}

// A generic exchangeable object referencing the enum type and an
// unresolved bound — must not throw; the enum beside it still detects.
@ExchangeableObject()
class GenericBox<T extends MissingUnresolvedType> {
  final T payload;
  final Status_ status;
  const GenericBox(this.payload, this.status);
}

// A nested container of enum values, unannotated — ignored, no throw.
class Holder {
  static const inner = <Status_>[Status_.OK, Status_.BAD];
}
''');

      // The generic/nested/unresolved file is handled without throwing and
      // the annotated exchangeable enum is still detected exactly once.
      expect(models, hasLength(2));
      final status = models.firstWhere((m) => m.name == 'Status');
      expect(status.dialect, ModelDialect.exchangeableEnum);
      expect(status.enumMembers, ['OK', 'BAD']);
      final box = models.firstWhere((m) => m.name == 'GenericBox');
      expect(box.dialect, ModelDialect.exchangeableObject);
      expect(box.typeParameters, ['T']);
      // The unresolved bound must not leak into the field type as a throw:
      // it degrades to the parameter's resolved name, never an exception.
      expect(box.fields.map((f) => f.name), ['payload', 'status']);
    });
  });
}
