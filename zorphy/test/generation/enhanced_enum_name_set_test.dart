// Regression tests for arrrrny/zorphy#1449.
//
// Two BoundaryCodecEmitter bugs, both on the boundary (toWire/fromWire) path:
//
//   1. An enhanced enum that declares its own `final String name;` field had
//      that FIELD emitted instead of the constant identifier (`e.name` instead
//      of `EnumName(e).name`), so the wire carried the custom display value
//      and the round-trip lost the constant.
//   2. A non-nullable `Set<T?>` field was wrapped in a null guard derived from
//      the ELEMENT nullability (`_strip(type.inner).endsWith('?')`), emitting
//      `this.tags == null ? null : …` on a non-nullable Set — an
//      `unnecessary_null_comparison` that fails `dart analyze --fatal-infos`.
//
// The enhanced enum below declares a custom `name` that differs from its
// constant name — exactly the shape that broke the encode sites. The patch
// path (PolymorphicPatchEmitter) is already covered by #1003 and is asserted
// here as a regression guard.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

ZorphyNodeIr _item() => ZorphyNodeIr(
  className: r'$Item',
  cleanName: 'Item',
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'item',
  principalKeyFields: const ['id'],
  replaySafe: null,
  isSyntheticLeaf: false,
  fields: const [
    ZorphyFieldIr(name: 'id', type: 'String'),
    ZorphyFieldIr(
      name: 'status',
      type: 'EnhancedStatus',
      isEnum: true,
      enumValues: const ['active', 'paused'],
    ),
    ZorphyFieldIr(name: 'tags', type: 'Set<String?>'),
  ],
);

const _fields = <String, List<BoundaryField>>{
  r'$Item': [
    BoundaryField(name: 'id', type: 'String'),
    BoundaryField(
      name: 'status',
      type: 'EnhancedStatus',
      isEnum: true,
      enumElementTypes: {'EnhancedStatus'},
    ),
    BoundaryField(name: 'tags', type: 'Set<String?>'),
  ],
};

/// The codec members indented to sit inside the `Item` class body.
String _indent(String source) =>
    source.trimRight().split('\n').map((l) => '  $l').join('\n');

String _boundaryCodecSource() {
  const emitter = BoundaryCodecEmitter();
  return ZorphyEmitter().emitSpecs(emitter.emitJsonAliases(_item(), _fields));
}

String _helperSource() => ZorphyEmitter().emitSpecs(
  BoundaryCodecEmitter.usedHelperSpecs([_item()], _fields),
);

String _patchSource() => PolymorphicPatchEmitter().emitStandalone(
  name: 'Item',
  fields: [
    NameTypeClassComment('id', 'String', ''),
    NameTypeClassComment('status', 'EnhancedStatus', '', isEnum: true),
    NameTypeClassComment('tags', 'Set<String?>', ''),
  ],
);

const _checks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void main() {
  final item = Item.fromTrusted(
    id: 'i1',
    status: EnhancedStatus.active,
    tags: {'a', null, 'b'},
  );

  // ── Boundary: the enhanced enum encodes the CONSTANT identifier, not the
  // custom `name` field (the #1449 bug: `this.status.name` leaked 'A'). ──
  final wire = item.toWire();
  check(
    wire['status'] == 'active',
    'boundary enhanced enum encodes the constant name (got '
        '${wire['status']})',
  );
  check(
    wire['status'] != 'A',
    'boundary did not leak the custom name field',
  );

  // ── Boundary: the enhanced enum round-trips through fromWire. ──
  final back = Item.fromWire(wire);
  back.fold(
    (value) {
      check(value.status == EnhancedStatus.active, 'boundary round-trip status');
      check(value.id == 'i1', 'boundary round-trip id');
      check(
        value.tags.length == 3,
        'boundary round-trip tags (Set<String?>)',
      );
    },
    (error) => throw StateError('boundary decode failed: $error'),
  );

  // ── Boundary: Set<String?> round-trips (the null guard must not corrupt it). ──
  final tagsBack = Item.fromWire(<String, Object?>{
    'id': 'i2',
    'status': 'paused',
    'tags': ['x', null, 'y'],
  });
  tagsBack.fold(
    (value) {
      check(value.tags.length == 3, 'Set<String?> round-trip length');
      check(
        value.tags.contains(null),
        'Set<String?> round-trip preserves the null element',
      );
    },
    (error) => throw StateError('boundary Set<String?> decode failed: $error'),
  );

  // ── Patch (regression guard; #1003 fixed the patch path): the enhanced
  // enum still round-trips through the patch envelope as the constant name. ──
  final patch = ItemPatch.diff(item, item.copyWith(status: EnhancedStatus.paused));
  final patchWire = patch.toWire();
  check(
    patchWire['status'] == 'paused',
    'patch enhanced enum encodes the constant name (got '
        '${patchWire['status']})',
  );
  final patchBack = ItemPatch.fromWire(patchWire);
  patchBack.fold(
    (decoded) {
      final applied = decoded.apply(item);
      check(applied.status == EnhancedStatus.paused, 'patch round-trip status');
      check(applied.id == 'i1', 'patch round-trip id');
      check(applied.tags.length == 3, 'patch round-trip tags');
    },
    (error) => throw StateError('patch decode failed: $error'),
  );

  print('ALL ENHANCED ENUM / Set<String?> CHECKS PASSED');
}
''';

String _buildProgram() =>
    '''
$_annotationImport

// Enhanced enum: a custom `name` field that SHADOWS the constant identifier.
enum EnhancedStatus {
  active('A'),
  paused('P');

  const EnhancedStatus(this.name);
  final String name;
}

final class Item {
  const Item.fromTrusted({
    required this.id,
    required this.status,
    required this.tags,
  });

  final String id;
  final EnhancedStatus status;
  final Set<String?> tags;

  Item copyWith({String? id, EnhancedStatus? status, Set<String?>? tags}) {
    return Item.fromTrusted(
      id: id ?? this.id,
      status: status ?? this.status,
      tags: tags ?? this.tags,
    );
  }

${_indent(_boundaryCodecSource())}
}

${_helperSource()}

${_patchSource()}

$_checks
''';

void main() {
  test(
    'enhanced enum (custom name) and Set<String?> round-trip and analyze clean',
    () {
      final program = _buildProgram();

      final directory = Directory(
        'example/.dart_tool/zorphy_1449_runtime',
      ).absolute..createSync(recursive: true);
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

      final file = File('${directory.path}/enhanced_enum_program.dart')
        ..writeAsStringSync(program);

      final analyze = Process.runSync(
        Platform.resolvedExecutable,
        ['analyze', '--fatal-infos', file.path],
        workingDirectory: 'example',
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      );
      final analyzeOutput = '${analyze.stdout}\n${analyze.stderr}';
      // Reject an analyzer that never ran (startup failure/crash) as "clean".
      expect(
        analyzeOutput,
        contains('No issues found!'),
        reason:
            'analyzer did not complete successfully (no "No issues found!" '
            'marker):\n$analyzeOutput',
      );
      // The fixture may leave an unused element; any OTHER diagnostic — in
      // particular an `unnecessary_null_comparison` on the generated
      // `Set<String?>` toWire — is unexpected and fails the test.
      final unexpected = analyzeOutput
          .split('\n')
          .where(
            (line) =>
                (line.contains(' error ') ||
                    line.contains(' warning ') ||
                    line.contains(' info ')) &&
                !line.contains('unused_element'),
          )
          .join('\n');
      expect(
        unexpected,
        isEmpty,
        reason:
            'generated program reported unexpected diagnostics under '
            '--fatal-infos (only unused_element permitted):\n$unexpected\n'
            '---full---\n$analyzeOutput',
      );
      expect(
        analyze.exitCode,
        0,
        reason: 'generated program failed to analyze:\n$analyzeOutput',
      );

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
        reason: 'generated program failed:\n$output\n---program---\n$program',
      );
      expect(
        output,
        contains('ALL ENHANCED ENUM / Set<String?> CHECKS PASSED'),
      );
    },
  );
}
