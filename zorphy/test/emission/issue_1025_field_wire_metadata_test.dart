// Emitter coverage for the first-party field wire metadata (zorphy#1025):
// `@ZorphyField(wireName:)` renames the wire key on both directions, and
// `@ZorphyField(ignore: true)` keeps the constructor field while excluding it
// from the wire surface.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/probe_analysis_options.dart';

ZorphyNodeIr _node() => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'Record',
  replaySafe: null,
  isSyntheticLeaf: false,
);

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

void main() {
  late String codec;

  setUp(() {
    final methods = const BoundaryCodecEmitter().emitCodec(_node(), {
      r'$Record': const [
        BoundaryField(name: 'internalId', type: 'String', wireName: 'id'),
        BoundaryField(
          name: 'cache',
          type: 'String',
          ignore: true,
          defaultValue: "'none'",
        ),
      ],
    });
    codec = _compact(ZorphyEmitter().emitSpecs(methods));
  });

  test('fromWire reads the declared wire key, not the Dart name', () {
    expect(codec, contains("rawMap['id']"));
    expect(codec, isNot(contains("rawMap['internalId']")));
  });

  test('toWire writes the declared wire key, not the Dart name', () {
    expect(codec, contains("map['id']=this.internalId;"));
    expect(codec, isNot(contains("map['internalId']")));
  });

  test('an ignored field is never written nor read off the wire', () {
    expect(codec, isNot(contains("map['cache']")));
    expect(codec, isNot(contains("rawMap['cache']")));
    // It is still constructed, from its declared default.
    expect(codec, contains('cache:_zorphyDefault_cache()'));
  });

  test('the emitted patch with an ignored field analyzes cleanly', () {
    final emitted = const PolymorphicPatchEmitter().emitStandalone(
      name: 'Doc',
      fields: [
        NameTypeClassComment('id', 'String', 'Doc', wireName: 'doc_id'),
        NameTypeClassComment('cache', 'String', 'Doc', ignore: true),
      ],
    );
    final probe = Directory('test/.issue1025_patch_probe').absolute.path;
    Directory(probe).createSync(recursive: true);
    final fixture = Directory(probe).createTempSync('fixture_');
    addTearDown(() {
      fixture.deleteSync(recursive: true);
      final parent = Directory(probe);
      if (parent.existsSync() && parent.listSync().isEmpty) {
        parent.deleteSync();
      }
    });
    File('${fixture.path}/pubspec.yaml').writeAsStringSync(
      'name: probe_1025_patch\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
    );
    writeProbeAnalysisOptions(fixture.path);
    Directory('${fixture.path}/lib').createSync();
    File('${fixture.path}/lib/emitted.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
      'final class Doc {\n'
      '  final String id;\n'
      '  final String cache;\n'
      '  const Doc({required this.id, required this.cache});\n'
      '  Doc copyWith({String? id, String? cache}) =>\n'
      '      Doc(id: id ?? this.id, cache: cache ?? this.cache);\n'
      '}\n\n'
      '$emitted\n',
    );
    final pubGet = Process.runSync('dart', [
      'pub',
      'get',
    ], workingDirectory: fixture.path);
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
    final analyze = Process.runSync('dart', [
      'analyze',
      '--fatal-infos',
      'lib/emitted.dart',
    ], workingDirectory: fixture.path);
    expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
