// E2E runtime test for arrrrny/zorphy#542: the `schemaVersion` wire envelope
// and `migrateWire` upcaster chain on the generated boundary codec.
//
// A persisted v1 payload (no `schemaVersion` key, legacy field name) must
// decode through a v2 entity (`schemaVersion: 2`) via the upcaster without
// data loss, in BOTH tolerant and strict wire modes, and `toWire()` must
// stamp `schemaVersion: 2` onto the v2 envelope.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String discriminatorValue = '',
  String? principalKey,
  int schemaVersion = 1,
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  migrateWire,
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
  isConcreteLeaf: children.isEmpty,
  superTypes: superTypes,
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  principalKeyFields: principalKey == null
      ? const []
      : List<String>.unmodifiable([principalKey]),
  schemaVersion: schemaVersion,
  migrateWire: migrateWire,
);

const _fields = <String, List<BoundaryField>>{
  r'$Customer': [
    BoundaryField(name: 'id', type: 'String'),
    BoundaryField(name: 'fullName', type: 'String'),
    BoundaryField(name: 'tier', type: 'String'),
  ],
};

String _codecFor(ZorphyNodeIr node, {int? maxDepth}) =>
    ZorphyEmitter().emitSpecs(
      BoundaryCodecEmitter(maxDepth: maxDepth).emitCodec(node, _fields),
    );

String _indent(String text) => text
    .split('\n')
    .map((line) => line.trimRight().isEmpty ? '' : '  $line')
    .join('\n');

const _checks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: $message');
}

void main() {
  // A persisted v1 payload: no 'schemaVersion' key, legacy 'name' field.
  final v1Payload = <String, Object?>{'id': 'c-1', 'name': 'Ada'};
  final v1Copy = Map<String, Object?>.of(v1Payload);

  // Tolerant mode (default) upgrades v1 -> v2 without data loss.
  final tolerant = Customer.fromWire(v1Payload);
  check(tolerant.isOk, 'tolerant decodes a v1 payload through the upcaster');
  final upgraded = tolerant.getOrThrow();
  check(upgraded.id == 'c-1', 'v1 id preserved without data loss');
  check(upgraded.fullName == 'Ada', 'v1 name migrated to fullName without data loss');
  check(upgraded.tier == 'standard', 'v2 default field populated by upcaster');

  // Strict mode also upgrades v1 -> v2 without rejecting legacy keys.
  final strict = Customer.fromWire(v1Payload, mode: ZorphyWireMode.strict);
  check(strict.isOk, 'strict decodes a v1 payload through the upcaster');
  check(
    strict.getOrThrow().fullName == 'Ada',
    'strict preserves migrated field without data loss',
  );

  // The input map is never mutated by fromWire.
  check(v1Payload['name'] == 'Ada', 'fromWire does not mutate caller raw map');
  check(
    v1Payload['schemaVersion'] == null,
    'fromWire does not inject schemaVersion into caller raw map',
  );

  // v2 toWire stamps schemaVersion: 2 and round-trips cleanly.
  final v2Wire = upgraded.toWire();
  check(v2Wire['schemaVersion'] == 2, 'toWire stamps schemaVersion == 2');
  final roundTrip = Customer.fromWire(
    v2Wire,
    mode: ZorphyWireMode.strict,
  );
  check(roundTrip.isOk, 'strict round-trip of v2 wire succeeds');
  check(
    roundTrip.getOrThrow() == upgraded,
    'v2 round-trip preserves entity equality',
  );

  // A corrupt schemaVersion is a structured violation, never a throw.
  final badVersion = Customer.fromWire(<String, Object?>{
    'schemaVersion': 'two',
    'id': 'c-2',
    'fullName': 'Grace',
    'tier': 'pro',
  });
  check(!badVersion.isOk, 'non-int schemaVersion is a BoundaryErr');

  final futureVersion = Customer.fromWire(<String, Object?>{
    'schemaVersion': 99,
    'id': 'c-3',
    'fullName': 'Linus',
    'tier': 'pro',
  });
  check(!futureVersion.isOk, 'future schemaVersion is a BoundaryErr');

  print('ALL SCHEMA MIGRATION UPCASTER CHECKS PASSED');
}
''';

String _buildProgram() {
  final node = _node(
    className: r'$Customer',
    principalKey: 'id',
    schemaVersion: 2,
    migrateWire: (Map<String, Object?> raw, int fromVersion) {
      if (fromVersion == 1) {
        return <String, Object?>{
          'id': raw['id'],
          'fullName': raw['name'],
          'tier': 'standard',
        };
      }
      return raw;
    },
  );

  final helpers = ZorphyEmitter().emitSpecs(
    BoundaryCodecEmitter.usedHelperSpecs([node], _fields),
  );

  final v2Node = node.copyWith(
    schemaVersion: 2,
    migrateWireName: 'migrateCustomer',
  );

  return '''
// GENERATED BY test/enterprise/schema_migration_upcaster_test.dart — do not edit.
import 'package:zorphy_annotation/zorphy_annotation.dart';

Map<String, Object?> migrateCustomer(
  Map<String, Object?> raw,
  int fromVersion,
) {
  if (fromVersion == 1) {
    return <String, Object?>{
      'id': raw['id'],
      'fullName': raw['name'],
      'tier': 'standard',
    };
  }
  return raw;
}

final class Customer {
  final String id;
  final String fullName;
  final String tier;

  const Customer.fromTrusted({
    required this.id,
    required this.fullName,
    required this.tier,
  });

  @override
  bool operator ==(Object other) =>
      other is Customer &&
      other.id == id &&
      other.fullName == fullName &&
      other.tier == tier;

  @override
  int get hashCode => Object.hash(id, fullName, tier);

${_indent(_codecFor(v2Node, maxDepth: 64))}
}

$helpers

$_checks
''';
}

void main() {
  test('v1 payload decodes through a v2 entity via migrateWire upcaster', () {
    final program = _buildProgram();
    final directory = Directory(
      'example/.dart_tool/zorphy_542_upcaster',
    ).absolute..createSync(recursive: true);
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    final file = File('${directory.path}/upcaster_program.dart')
      ..writeAsStringSync(program);

    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['run', file.path],
      workingDirectory: 'example',
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );

    final output = '${result.stdout}\n${result.stderr}';
    expect(
      result.exitCode,
      0,
      reason: 'generated upcaster program failed:\n$output',
    );
    expect(output, contains('ALL SCHEMA MIGRATION UPCASTER CHECKS PASSED'));
  });
}
