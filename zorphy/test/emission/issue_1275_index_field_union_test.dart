// End-to-end acceptance probe for issue #1275:
//  1. `@ZorphyIndex.path(['current.observedAtMillis'])` emits an index whose
//     ZorphyField reads the nested @ZorphyValue getter and carries the RFC 6901
//     pointer `/current/observedAtMillis`, so a range predicate matches without
//     hoisting the leaf field onto the entity.
//  2. `@ZorphyField(includeIfNull: false)` omits null keys on `toWire()` (even
//     on a defaulted field), and `@ZorphyField(unknownEnumValue: …)` decodes an
//     unknown wire enum name in tolerant mode without failing the whole object.
//  3. `factory $DocumentLink.followUp({List<$SlotBinding> slots}) =
//     $FollowUpLink;` lowers the `$` inside the generic argument.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'probe.zorphy.dart';

enum ProbeTier { free, enterprise, unknown }

@ZorphyValue()
abstract class $PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
@ZorphyIndex.path(['maybe.observedAtMillis'], name: 'byMaybe')
abstract class $PriceSnapshot {
  final String id;
  final $PriceCurrent current;
  final $PriceCurrent? maybe;
  @ZorphyField(includeIfNull: false)
  final String? note;
  @ZorphyField(unknownEnumValue: ProbeTier.unknown)
  final ProbeTier tier;

  const $PriceSnapshot({
    required this.id,
    required this.current,
    this.maybe,
    this.note = 'default-note',
    required this.tier,
  });
}

@ZorphyUnion()
abstract class $DocumentLink {
  const factory $DocumentLink.followUp({
    required List<$SlotBinding> slots,
  }) = $FollowUpLink;
}

@ZorphyValue()
abstract class $SlotBinding {
  String get slotId;
}

@ZorphyValue()
class $FollowUpLink implements $DocumentLink {
  final List<$SlotBinding> slots;
  const $FollowUpLink({required this.slots});
}

void main() {
  final index = PriceSnapshotIndexes.currentObservedAtMillis;
  final field = index.fields.single;
  if (field.pointer != '/current/observedAtMillis') {
    throw StateError('wrong pointer: ${field.pointer}');
  }
  final snapshot = PriceSnapshot.fromTrusted(
    id: 'p1',
    current: PriceCurrent.fromTrusted(observedAtMillis: 1700000000000),
    note: null,
    tier: ProbeTier.free,
  );
  final range =
      ZorphyGreaterThanOrEqual<PriceSnapshot, Object?>(field, 1600000000000);
  if (!range.matches(snapshot)) {
    throw StateError('nested range predicate did not match');
  }
  if (range.toWire()['field'] != '/current/observedAtMillis') {
    throw StateError('range wire pointer wrong: ${range.toWire()}');
  }
  // The write bridge rebuilds the nested chain instead of no-oping.
  final written = field.set(snapshot, 1700000000001);
  if (written.current.observedAtMillis != 1700000000001) {
    throw StateError(
      'nested write lost: ${written.current.observedAtMillis}',
    );
  }
  // A nullable intermediate reads as null, refuses the write when absent,
  // and writes through when present.
  final maybeField = PriceSnapshotIndexes.byMaybe.fields.single;
  if (maybeField.pointer != '/maybe/observedAtMillis') {
    throw StateError('wrong nullable pointer: ${maybeField.pointer}');
  }
  if (maybeField.get(snapshot) != null) {
    throw StateError('nullable getter did not short-circuit');
  }
  if (!identical(maybeField.set(snapshot, 5), snapshot)) {
    throw StateError('write through an absent container changed the entity');
  }
  final present = snapshot.copyWith(
    maybe: PriceCurrent.fromTrusted(observedAtMillis: 1),
  );
  final writtenMaybe = maybeField.set(present, 2);
  if (writtenMaybe.maybe?.observedAtMillis != 2) {
    throw StateError(
      'nullable nested write lost: ${writtenMaybe.maybe?.observedAtMillis}',
    );
  }

  // includeIfNull: false omits the null note key even though the constructor
  // declares a default.
  final wire = snapshot.toWire();
  if (wire.containsKey('note')) {
    throw StateError('includeIfNull: false wrote a null key: $wire');
  }

  // unknownEnumValue: an unrecognized wire enum name resolves to the fallback
  // in tolerant mode without failing the whole object.
  final decoded = PriceSnapshot.fromWire(<String, Object?>{
    'id': 'p1',
    'current': <String, Object?>{'observedAtMillis': 1700000000000},
    'tier': 'enterprise-plus',
  });
  if (decoded is! BoundaryOk<PriceSnapshot>) {
    throw StateError('unknown enum failed whole object: $decoded');
  }
  if (decoded.value.tier != ProbeTier.unknown) {
    throw StateError('wrong enum fallback: ${decoded.value.tier}');
  }
  if (decoded.value.note != 'default-note') {
    throw StateError('wrong constructor default: ${decoded.value.note}');
  }
  final strict = PriceSnapshot.fromWire(<String, Object?>{
    'id': 'p1',
    'current': <String, Object?>{'observedAtMillis': 1700000000000},
    'tier': 'enterprise-plus',
  }, mode: ZorphyWireMode.strict);
  if (strict is! BoundaryErr<PriceSnapshot>) {
    throw StateError('strict mode should reject unknown enum: $strict');
  }

  // Generic argument $-lowering on the union redirecting factory.
  final link = DocumentLink.followUp(slots: [
    SlotBinding.fromTrusted(slotId: 's1'),
  ]);
  if (link is! FollowUpLink || link.slots.single.slotId != 's1') {
    throw StateError('union factory failed: $link');
  }
  print('PROBE_OK');
}
''';

Future<String> _compose(String fixtureDir) async {
  final collection = AnalysisContextCollection(includedPaths: [fixtureDir]);
  final libraryPath = '$fixtureDir/probe.dart';
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return composed;
}

void main() {
  test('all three issue #1275 criteria compile and run against generated code', () async {
    final root = Directory('test/.issue1275_tmp').absolute;
    root.createSync(recursive: true);
    final fixture = root.createTempSync('probe_').absolute;
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    File('${fixture.path}/probe.dart').writeAsStringSync(_source);
    final composed = await _compose(fixture.path);
    File('${fixture.path}/probe.zorphy.dart')
        .writeAsStringSync("part of 'probe.dart';\n\n$composed");

    // The generated union factory lowers `$SlotBinding` in the generic arg.
    expect(composed, isNot(contains(r'List<$SlotBinding>')));
    expect(composed, contains('factory DocumentLink.followUp('));
    expect(composed, contains('List<SlotBinding>'));

    final analyze = Process.runSync('dart', [
      'analyze',
      '--fatal-infos',
      '${fixture.path}/probe.dart',
    ]);
    expect(
      analyze.exitCode,
      0,
      reason:
          'generated code failed analysis:\n${analyze.stdout}\n${analyze.stderr}',
    );

    final run = Process.runSync('dart', ['run', '${fixture.path}/probe.dart']);
    expect(
      run.exitCode,
      0,
      reason: 'probe failed:\n${run.stdout}\n${run.stderr}',
    );
    expect(run.stdout.toString(), contains('PROBE_OK'));
  });
}
