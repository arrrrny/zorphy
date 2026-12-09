// E2E for issue #843 (ZRP-W1): COMPOSITE principal keys.
//
// `@ZorphyEntity(principalKey: [#sellerId, #sku])` declares an ORDERED
// multi-field identity. The generated descriptor must therefore carry
// `principalKeyFields` / `encodeKey` / `validateKey` / `keyDigest` /
// `keyComponent`, and it must NOT carry the scalar `principalKeyField` /
// `principalKeyOf` — a caller that assumes one key is a compile error, not a
// runtime surprise.
//
// The source under test is the REAL build_runner output for the `CatalogItem`
// fixture in `example/lib/v3_archetypes/` (`provisionExampleFixture`, #287), and
// the assertions run under `dart compile exe` (AOT) so the behavior is proven
// the way a consumer runs it — never by text matching alone.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/probe_analysis_options.dart';
import '../support/provision_example_fixture.dart';

void main() {
  late String body;

  setUpAll(() {
    body = provisionExampleFixture();
  });

  test('the composite descriptor emits the key surface, not the scalar one', () {
    // The composite identity is modelled as a descriptor over the ordered list.
    expect(
      body,
      contains('final class _CatalogItemDescriptor'),
      reason: 'a composite-key root still carries a descriptor',
    );
    expect(
      body,
      contains(
        'final class _CatalogItemDescriptor\n'
        '    implements ZorphyEntityDescriptor<CatalogItem> {',
      ),
      reason: 'a composite descriptor is NOT a ZorphySingleKeyDescriptor',
    );
    expect(
      body,
      contains('static const ZorphyEntityDescriptor<CatalogItem> descriptor'),
      reason: 'the registry field is typed with the composite interface',
    );
    // Every composite member is emitted.
    for (final member in const [
      'List<Field<CatalogItem, Object?>> get principalKeyFields',
      'Map<String, Object?> encodeKey(CatalogItem entity)',
      'ZorphyBoundaryResult<void> validateKey(CatalogItem entity)',
      'String keyDigest(CatalogItem entity)',
      'Object? keyComponent(CatalogItem entity, String field)',
    ]) {
      expect(
        body,
        contains(member),
        reason: 'missing composite member: $member',
      );
    }
    // …and the scalar-only accessors are absent for this entity.
    const descriptorStart = 'final class _CatalogItemDescriptor';
    final start = body.indexOf(descriptorStart);
    expect(start, greaterThan(0));
    // The class runs to the NEXT top-level class declaration, so the assertion
    // below never reads a neighbouring descriptor's members.
    final next = body.indexOf('final class _', start + descriptorStart.length);
    final compositeClass = body.substring(
      start,
      next > start ? next : body.length,
    );
    expect(
      compositeClass,
      isNot(contains('Field<CatalogItem, Object?> get principalKeyField')),
      reason: 'a composite identity has no single key field',
    );
    expect(
      compositeClass,
      isNot(contains('principalKeyOf')),
      reason: 'a composite identity has no scalar principalKeyOf',
    );
    // The digest is canonical and hash-free: names and values only.
    expect(compositeClass, contains('_keySegment('));
    expect(compositeClass, isNot(contains('hashCode')));
    expect(compositeClass, isNot(contains('identityHashCode')));
  });

  test('encodeKey/validateKey/keyDigest behave under AOT', () {
    final probeParent = Directory('test/.issue_843_$pid')
      ..createSync(recursive: true);
    final probe = probeParent.createTempSync('issue_843_').absolute;
    addTearDown(() => probe.deleteSync(recursive: true));

    final annotationRoot = Directory.current.parent.uri
        .resolve('zorphy_annotation/')
        .toFilePath();

    File('${probe.path}/pubspec.yaml').writeAsStringSync(
      'name: issue_843_probe\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: $annotationRoot\n',
    );
    writeProbeAnalysisOptions(probe.path);
    Directory('${probe.path}/lib').createSync();
    Directory('${probe.path}/bin').createSync();
    File('${probe.path}/lib/generated.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$body",
    );
    File('${probe.path}/bin/main.dart').writeAsStringSync(_mainSource);

    final pubGet = Process.runSync('dart', [
      'pub',
      'get',
    ], workingDirectory: probe.path);
    expect(
      pubGet.exitCode,
      0,
      reason: 'dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
    );

    final analyze = Process.runSync('dart', [
      'analyze',
      '--no-fatal-warnings',
      'lib/generated.dart',
    ], workingDirectory: probe.path);
    expect(
      analyze.exitCode,
      0,
      reason:
          'the generated composite surface must analyze cleanly:\n'
          '${analyze.stdout}\n${analyze.stderr}',
    );

    final compile = Process.runSync('dart', [
      'compile',
      'exe',
      'bin/main.dart',
      '-o',
      '${probe.path}/probe.exe',
    ], workingDirectory: probe.path);
    expect(
      compile.exitCode,
      0,
      reason: 'dart compile exe failed:\n${compile.stdout}\n${compile.stderr}',
    );

    final run = Process.runSync('${probe.path}/probe.exe', []);
    expect(
      run.exitCode,
      0,
      reason: 'the AOT probe failed:\n${run.stdout}\n${run.stderr}',
    );
    expect(run.stdout, contains('ALL CHECKS PASSED'));
  });
}

/// The AOT probe: every acceptance criterion of issue #843 that is observable
/// on the generated `CatalogItem` surface.
const String _mainSource = r'''
import 'package:issue_843_probe/generated.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void _check(bool condition, String what) {
  if (!condition) {
    throw StateError('FAILED: $what');
  }
  print('ok: $what');
}

void main() {
  final descriptor = CatalogItem.descriptor;

  // 1. encodeKey carries the ordered component map.
  final item = CatalogItem.fromTrusted(
    sellerId: 'seller-1',
    sku: 'sku-1',
    title: 'Chair',
  );
  _check(
    descriptor.encodeKey(item)['sellerId'] == 'seller-1' &&
        descriptor.encodeKey(item)['sku'] == 'sku-1',
    'encodeKey addresses each component by name',
  );
  _check(descriptor.principalKeyFields.length == 2, 'two key components');
  _check(
    descriptor.principalKeyFields.map((field) => field.name).join(',') ==
        'sellerId,sku',
    'principalKeyFields keeps declaration order',
  );

  // 2. validateKey: a complete identity is Ok, a missing component is a
  //    FieldViolation at its own pointer.
  _check(descriptor.validateKey(item).isOk, 'a complete key validates');
  final partial = CatalogItem.fromTrusted(sellerId: 'seller-1', title: 'Chair');
  final violation = descriptor.validateKey(partial);
  _check(!violation.isOk, 'a missing component fails validation');
  final error = violation as BoundaryErr<void>;
  _check(
    error.violations.single.path == '/sku',
    'the violation points at /sku',
  );
  _check(
    error.violations.single.code == 'missing_principal_key',
    'the violation carries the machine-readable code',
  );

  // 3. keyDigest: deterministic, order-bound, hash-free.
  final sameValues = CatalogItem.fromTrusted(
    sellerId: 'seller-1',
    sku: 'sku-1',
    title: 'Different title does not change identity',
  );
  _check(
    descriptor.keyDigest(item) == descriptor.keyDigest(sameValues),
    'equal components in different instances share a digest',
  );
  final swapped = CatalogItem.fromTrusted(
    sellerId: 'sku-1',
    sku: 'seller-1',
    title: 'x',
  );
  _check(
    descriptor.keyDigest(item) != descriptor.keyDigest(swapped),
    'swapped components never share a digest',
  );
  _check(
    descriptor.keyDigest(item) ==
        '8:sellerId^@=8:seller-1|3:sku^@=5:sku-1|',
    'the digest is length-prefixed, name-bound and canonical',
  );
  final nullSku = CatalogItem.fromTrusted(sellerId: 'seller-1', title: 'Chair');
  final tildeSku = CatalogItem.fromTrusted(
    sellerId: 'seller-1',
    sku: '~null',
    title: 'Chair',
  );
  _check(
    descriptor.keyDigest(nullSku) != descriptor.keyDigest(tildeSku),
    'a null component never collides with the literal text ~null',
  );

  // 4. keyComponent addresses one component; a non-component answers null.
  _check(descriptor.keyComponent(item, 'sku') == 'sku-1', 'keyComponent(sku)');
  _check(
    descriptor.keyComponent(item, 'sellerId') == 'seller-1',
    'keyComponent(sellerId)',
  );
  _check(
    descriptor.keyComponent(item, 'title') == null,
    'keyComponent ignores a non-key field',
  );

  // 5. The patch envelope carries the composite key MAP verbatim and round-trips
  //    through fromWire without narrowing it to a scalar.
  final patch = CatalogItemPatch.diff(item, partial);
  final keyMap = descriptor.encodeKey(item);
  final envelope = patch.toEnvelope(principalKey: keyMap);
  _check(
    ZorphyPatchWire.principalKeyOf(envelope) is Map<String, Object?>,
    'the envelope carries the key map',
  );
  final decoded = CatalogItemPatch.fromWire(envelope);
  _check(decoded.isOk, 'the composite-key envelope decodes');
  final ops = decoded.valueOrNull!;
  _check(ops.apply(item).sku == partial.sku, 'the decoded patch applies');

  print('ALL CHECKS PASSED');
}
''';
