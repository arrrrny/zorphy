// E2E for issue #251 (ZRP-003): the v3 production builder must emit a
// reflection-free `ZorphyEntityDescriptor<T>` (`<Entity>.descriptor`) for every
// emittable `@ZorphyEntity`, and a generic algorithm operating SOLELY on the
// descriptor must round-trip an entity it never names concretely — under AOT,
// with zero reflection.
//
// Before #251 `ArchetypeComposer` composed class shapes, codecs, patches, lenses
// and pointers only, so a generic container (`ZfaStore`, `ZfaDocument<T>`) had
// no seam to reach an entity's principal key, fields, diff, patch or wire codec
// without a `runtimeType` switch — impossible under AOT, which has no
// `dart:mirrors`.
//
// The source under test is the REAL build_runner output: `dart run build_runner
// build` inside example/, provisioned on demand by `provisionExampleFixture`
// (issue #287) so a fresh clone needs no manual build step. The part is a `part
// of` fragment, so the `part of` directive is stripped and the annotation import
// prepended to make a standalone library.
//
// Execution runs under `dart compile exe` (AOT), so the descriptor is exercised
// as a compiled program — the issue's reflection-free / AOT acceptance.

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

  test('every emittable entity root carries a descriptor registry field', () {
    // A standalone entity (Product) and sealed hierarchy roots (Notification,
    // Event, Task) each expose the static `descriptor`. A hierarchy LEAF does
    // not — its patch is typed to the root, so only the root is the generic
    // seam — and neither does an abstract intermediate (SystemEvent), whose
    // patch is a typedef with no reachable static `diff`.
    for (final className in const [
      'Product',
      'Notification',
      'Event',
      'Task',
    ]) {
      expect(
        body,
        contains(
          'static const ZorphySingleKeyDescriptor<$className> descriptor',
        ),
        reason: '$className must expose a descriptor registry field',
      );
    }
    for (final className in const [
      'OrderNotification',
      'DeployEvent',
      'OpenTask',
      'DoneTask',
      'SystemEvent',
    ]) {
      expect(
        body,
        isNot(
          contains(
            'static const ZorphySingleKeyDescriptor<$className> descriptor',
          ),
        ),
        reason: '$className is a leaf/intermediate, not a generic seam root',
      );
    }
  });

  test(
    'a generic algorithm over ZorphyEntityDescriptor<T> round-trips under AOT',
    () {
      final probeParent = Directory('test/.issue_251_$pid')
        ..createSync(recursive: true);
      final probe = probeParent.createTempSync('issue_251_').absolute;
      addTearDown(() {
        final rootDir = probe.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });

      final annotationRoot = Directory.current.parent.uri
          .resolve('zorphy_annotation/')
          .toFilePath();

      File('${probe.path}/pubspec.yaml').writeAsStringSync(
        'name: issue_251_probe\n'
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
            'generated part does not compile:\n'
            '${analyze.stdout}\n${analyze.stderr}',
      );

      final compiled = Process.runSync('dart', [
        'compile',
        'exe',
        'bin/main.dart',
        '-o',
        'main',
      ], workingDirectory: probe.path);
      expect(
        compiled.exitCode,
        0,
        reason:
            'dart compile exe failed:\n'
            '${compiled.stdout}\n${compiled.stderr}',
      );

      final run = Process.runSync(
        '${probe.path}/main',
        const [],
        workingDirectory: probe.path,
      );
      expect(
        run.exitCode,
        0,
        reason:
            'generated descriptor failed at runtime:\n'
            '${run.stdout}\n${run.stderr}',
      );
      expect(run.stdout.toString(), contains('ALL CHECKS PASSED'));
    },
  );

  test('descriptor.patchFromWire and keyDigestFromMap match the concrete seams (issue #1274)', () {
    final probeParent = Directory('test/.issue_1274_$pid')
      ..createSync(recursive: true);
    final probe = probeParent.createTempSync('issue_1274_').absolute;
    addTearDown(() {
      final rootDir = probe.parent;
      if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
    });

    final annotationRoot = Directory.current.parent.uri
        .resolve('zorphy_annotation/')
        .toFilePath();

    File('${probe.path}/pubspec.yaml').writeAsStringSync(
      'name: issue_251_probe\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: $annotationRoot\n',
    );
    writeProbeAnalysisOptions(probe.path);
    Directory('${probe.path}/lib').createSync();
    Directory('${probe.path}/bin').createSync();
    expect(
      body,
      allOf(contains('patchFromWire'), contains('keyDigestFromMap')),
      reason:
          'Stale example fixture: delete '
          'example/lib/v3_archetypes/v3_archetypes.zorphy.dart and rerun '
          'build_runner.',
    );
    File('${probe.path}/lib/generated.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$body",
    );
    File('${probe.path}/bin/main.dart').writeAsStringSync(_patchWireMainSource);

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
          'generated part does not compile:\n'
          '${analyze.stdout}\n${analyze.stderr}',
    );

    final compiled = Process.runSync('dart', [
      'compile',
      'exe',
      'bin/main.dart',
      '-o',
      'main',
    ], workingDirectory: probe.path);
    expect(
      compiled.exitCode,
      0,
      reason:
          'dart compile exe failed:\n'
          '${compiled.stdout}\n${compiled.stderr}',
    );

    final run = Process.runSync(
      '${probe.path}/main',
      const [],
      workingDirectory: probe.path,
    );
    expect(
      run.exitCode,
      0,
      reason:
          'descriptor patch/key seams failed at runtime:\n'
          '${run.stdout}\n${run.stderr}',
    );
    expect(run.stdout.toString(), contains('ALL PATCH WIRE CHECKS PASSED'));
  });
}

/// The executed program: a single generic helper that operates ONLY on
/// `ZorphyEntityDescriptor<T>` and verifies `principalKeyOf`, `diff`,
/// `applyPatch`, `conflictingPaths`, `composePatches`, `fieldByPath`, `toWire`
/// and `fromWire` — over two different entity types, with no `runtimeType`
/// switch and no reflective access.
const _mainSource = r'''
import 'dart:io';

import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:issue_251_probe/generated.dart';

void _check(bool condition, String label) {
  if (!condition) throw StateError('FAILED: $label');
}

/// Exact set equality — a subset check alone cannot tell intersection from
/// union, which is the whole point of the conflict cases below.
bool _sameSet(Set<String> actual, Set<String> expected) =>
    actual.length == expected.length && actual.containsAll(expected);

/// Conflict detection over DISTINCT patches: the result must be the exact
/// intersection of the wire keys both patches change, rendered as JSON
/// pointers. A union or a self-only implementation fails these cases.
void conflictsGeneric<T extends ZorphyEntityBase>(
  ZorphyEntityDescriptor<T> desc,
  ZorphyPatch<T> a,
  ZorphyPatch<T> b,
  Set<String> expected,
  String label,
) {
  final actual = desc.conflictingPaths(a, b);
  _check(
    _sameSet(actual, expected),
    '$label conflict set: expected $expected, got $actual',
  );
  _check(
    actual.every((p) => p.startsWith('/')),
    '$label conflict paths are JSON pointers',
  );
}

/// The issue's mandated generic helper — reflection-free, AOT-safe, names no
/// concrete entity type. It exercises every descriptor member for any entity.
void roundTripGeneric<T extends ZorphyEntityBase>(
  ZorphySingleKeyDescriptor<T> desc,
  T a,
  T b,
) {
  final label = desc.typeName;

  // typeName is the entity's clean name.
  _check(desc.typeName.isNotEmpty, '$label typeName non-empty');

  // principalKeyOf agrees with the principal-key field's own extractor.
  final pkField = desc.principalKeyField;
  _check(
    desc.principalKeyOf(a) == pkField.getValue!(a),
    '$label principalKeyOf matches principalKeyField',
  );

  // The ordered identity surface every descriptor carries (issue #843): a
  // scalar identity is one component, so the list and the scalar agree.
  _check(
    desc.principalKeyFields.single.name == pkField.name,
    '$label principalKeyFields is the scalar field',
  );
  _check(
    desc.encodeKey(a).length == 1 &&
        desc.encodeKey(a)[pkField.name] == pkField.getValue!(a),
    '$label encodeKey carries the scalar component',
  );
  _check(desc.validateKey(a).isOk, '$label validateKey passes a complete key');
  _check(
    desc.keyDigest(a).startsWith('${pkField.name.length}:${pkField.name}^@'),
    '$label keyDigest is length-prefixed and name-bound',
  );
  _check(
    desc.keyComponent(a, pkField.name) == pkField.getValue!(a),
    '$label keyComponent reads the scalar component',
  );

  // fields lists the principal key, and fieldByPath resolves it by pointer and
  // by bare name, and misses cleanly.
  _check(
    desc.fields.any((f) => f.name == pkField.name),
    '$label fields carries the principal key',
  );
  _check(
    desc.fieldByPath('/${pkField.name}')?.name == pkField.name,
    '$label fieldByPath /pointer',
  );
  _check(
    desc.fieldByPath(pkField.name)?.name == pkField.name,
    '$label fieldByPath bare name',
  );
  _check(desc.fieldByPath('/__nope__') == null, '$label fieldByPath miss');

  // zorphy#301: descriptor field accessors must write through too — every
  // path the issue names (fields / principalKeyField / fieldByPath) carries
  // a setValue bridge, a correctly typed value writes through, and a mistyped
  // one fails as TypeError rather than silently coercing.
  _check(
    desc.fields.every((f) => f.setValue != null),
    '$label every descriptor field has a write bridge',
  );
  _check(
    desc.principalKeyField.setValue != null,
    '$label principalKeyField has a write bridge',
  );
  final pkWrite = desc.fieldByPath('/${pkField.name}')!;
  final written = pkWrite.setValue!(a, 'written');
  _check(
    pkWrite.getValue!(written) == 'written',
    '$label descriptor fieldByPath writes through',
  );
  final pkWritten = desc.principalKeyField.setValue!(a, 'pk-written');
  _check(
    desc.principalKeyOf(pkWritten) == 'pk-written',
    '$label principalKeyField writes through',
  );
  var descriptorWriteRejected = false;
  try {
    pkWrite.setValue!(a, 42); // int into a String principal key
  } on TypeError {
    descriptorWriteRejected = true;
  }
  _check(descriptorWriteRejected, '$label mistyped descriptor write is TypeError');

  // diff + applyPatch: applying diff(a, b) to a reproduces b.
  final patch = desc.diff(a, b);
  _check(desc.applyPatch(a, patch) == b, '$label applyPatch(diff(a,b), a)==b');

  // toWire + fromWire round-trip b through the trust boundary.
  final wire = desc.toWire(b);
  final decoded = desc.fromWire(wire);
  _check(decoded.isOk, '$label fromWire(toWire(b)) is Ok');
  _check(decoded.valueOrNull == b, '$label fromWire(toWire(b))==b');

  // The descriptor forwards the wire mode to the entity decode
  // (arrrrny/zorphy#892): the transport default ignores an additive key, while
  // a persistence caller asks for strict and has the drift rejected.
  final withUnknown = <String, Object?>{...wire, '__unknown__': 1};
  _check(
    desc.fromWire(withUnknown).isOk,
    '$label tolerant (default) accepts an unknown key',
  );
  _check(
    !desc.fromWire(withUnknown, mode: ZorphyWireMode.strict).isOk,
    '$label strict rejects an unknown key',
  );

  // conflictingPaths: self-comparison yields EXACTLY the paths it changes.
  conflictsGeneric(
    desc,
    patch,
    patch,
    patch.toWire().keys.map((k) => '/$k').toSet(),
    '$label self',
  );

  // composePatches: composing with an empty (no-op) patch behaves like the
  // original — the identity law the three-way name relies on.
  final empty = desc.diff(b, b);
  final composed = desc.composePatches(patch, empty);
  _check(
    desc.applyPatch(a, composed) == b,
    '$label composePatches(patch, empty)==patch',
  );
}

void main() {
  // Two distinct root shapes: a flat standalone entity and a sealed hierarchy
  // root — so the generic helper is proved over more than one payload shape. A
  // hierarchy is stored by its ROOT type, so the Notification descriptor is
  // exercised with OrderNotification leaves (which ARE Notifications). The
  // changed field is a SHARED root field (title): the generated root patch
  // diffs the shared payload, which is the root descriptor's contract. Scalar
  // fields keep the round-trip `==` honest (the generated `==` compares
  // collection fields by identity, orthogonal to the descriptor).
  roundTripGeneric<Product>(
    Product.descriptor,
    const Product.fromTrusted(id: 'p1', name: 'Widget'),
    const Product.fromTrusted(id: 'p1', name: 'Gadget'),
  );

  roundTripGeneric<Notification>(
    Notification.descriptor,
    const OrderNotification.fromTrusted(
      id: 'n1',
      title: 'Hello',
      orderId: 'o1',
    ),
    const OrderNotification.fromTrusted(
      id: 'n1',
      title: 'Hi',
      orderId: 'o1',
    ),
  );

  // Issue #266 review finding: a hierarchy ROOT descriptor's diff must not
  // drop leaf-only changes. The root shared patch diffs only shared fields,
  // so a change confined to `orderId` used to produce an empty patch and
  // `applyPatch` returned the original value with no error.
  const leafBefore = OrderNotification.fromTrusted(
    id: 'n1',
    title: 'Hello',
    orderId: 'o1',
  );
  const leafAfter = OrderNotification.fromTrusted(
    id: 'n1',
    title: 'Hello',
    orderId: 'o2',
  );
  final leafPatch = Notification.descriptor.diff(leafBefore, leafAfter);
  _check(
    Notification.descriptor.applyPatch(leafBefore, leafPatch) == leafAfter,
    'Notification leaf-only change survives descriptor diff/apply',
  );

  // A runtime subtype replacement cannot be expressed by a patch: a patch
  // rebuilds its target through that target's own copyWith, so it can never
  // turn an OpenTask into a DoneTask. The descriptor must FAIL rather than
  // return a patch that silently keeps the original subtype.
  var subtypeChangeFailed = false;
  try {
    Task.descriptor.diff(
      OpenTask.fromTrusted(
        id: 't1',
        createdAt: DateTime.utc(2026),
        tags: ['a'],
        assignee: 'x',
      ),
      DoneTask.fromTrusted(
        id: 't1',
        createdAt: DateTime.utc(2026),
        tags: ['a'],
        result: 'ok',
      ),
    );
  } on ArgumentError {
    subtypeChangeFailed = true;
  }
  _check(subtypeChangeFailed, 'subtype replacement fails loudly');

  // Issue #542: schemaVersion envelope + migrateWire upcaster.
  _check(Product.descriptor.schemaVersion == 1, 'Product schemaVersion == 1');
  _check(Product.descriptor.migrateWire == null, 'Product migrateWire == null');
  const v1Product = <String, Object?>{'id': 'p1', 'name': 'Widget'};
  final v1Decoded = Product.descriptor.fromWire(v1Product);
  _check(v1Decoded.isOk, 'v1 payload decodes on v1 entity');
  _check(
    v1Decoded.valueOrNull == const Product.fromTrusted(id: 'p1', name: 'Widget'),
    'v1 payload preserved without data loss',
  );

  // Conflict detection on DISTINCT patches: exact intersection, not union
  // and not a self-comparison that accepts any nonempty set.
  const productDesc = Product.descriptor;
  final pName = productDesc.diff(
    const Product.fromTrusted(id: 'p1', name: 'Widget'),
    const Product.fromTrusted(id: 'p1', name: 'Gadget'),
  );
  final pId = productDesc.diff(
    const Product.fromTrusted(id: 'p1', name: 'Widget'),
    const Product.fromTrusted(id: 'p2', name: 'Widget'),
  );
  conflictsGeneric(productDesc, pName, pId, const {}, 'Product disjoint');
  final pNameOther = productDesc.diff(
    const Product.fromTrusted(id: 'p9', name: 'Widget'),
    const Product.fromTrusted(id: 'p9', name: 'Gadget'),
  );
  conflictsGeneric(
    productDesc,
    pName,
    pNameOther,
    const {'/name'},
    'Product overlap',
  );

  // The same exact-set cases through a hierarchy root, including a LEAF-only
  // field: a union would wrongly report both `/title` and `/orderId`.
  const notificationDesc = Notification.descriptor;
  final nTitle = notificationDesc.diff(
    const OrderNotification.fromTrusted(id: 'n1', title: 'Hello', orderId: 'o1'),
    const OrderNotification.fromTrusted(id: 'n1', title: 'Hi', orderId: 'o1'),
  );
  conflictsGeneric(
    notificationDesc,
    nTitle,
    leafPatch,
    const {},
    'Notification disjoint leaf fields',
  );
  final nBoth = notificationDesc.diff(
    const OrderNotification.fromTrusted(id: 'n1', title: 'Hello', orderId: 'o1'),
    const OrderNotification.fromTrusted(id: 'n1', title: 'Hi', orderId: 'o2'),
  );
  conflictsGeneric(
    notificationDesc,
    nTitle,
    nBoth,
    const {'/title'},
    'Notification partial overlap',
  );

  print('ALL CHECKS PASSED');
}
''';

/// The executed program for the issue-#1274 seam: generic code holding ONLY
/// [ZorphyEntityDescriptor] must (a) decode `patch.toWire()` identically to
/// the concrete `<Entity>Patch.fromWire` and (b) digest an encoded key map
/// byte-for-byte like `keyDigest(entity)` — for a single key and a composite
/// one with a nullable component.
const _patchWireMainSource = r'''
import 'dart:convert';
import 'dart:io';

import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:issue_251_probe/generated.dart';

void _check(bool condition, String label) {
  if (!condition) throw StateError('FAILED: $label');
}

void main() {
  // AC1 — a standalone single-key entity: the descriptor's patchFromWire
  // decodes exactly what the concrete static decodes, on the happy path AND
  // on a corrupt envelope.
  const alpha = Product.fromTrusted(id: 'p1', name: 'alpha');
  const beta = Product.fromTrusted(id: 'p1', name: 'beta');
  // The single-key static type: principalKeyOf and the keyDigestOf extension
  // resolve on the KEY family, while patchFromWire/keyDigestFromMap resolve
  // through the entity-descriptor extensions it inherits.
  final ZorphySingleKeyDescriptor<Product> productDesc = Product.descriptor;
  final productWire = productDesc.diff(alpha, beta).toWire();
  final viaDescriptor = productDesc.patchFromWire(productWire).getOrThrow();
  final viaConcrete = ProductPatch.fromWire(productWire).getOrThrow();
  _check(
    jsonEncode(viaDescriptor.toWire()) == jsonEncode(viaConcrete.toWire()),
    'Product patch round-trip decodes identically',
  );
  const corrupt = <String, Object?>{'patchKind': 'bogus'};
  final descriptorCorrupt = productDesc.patchFromWire(corrupt);
  final concreteCorrupt = ProductPatch.fromWire(corrupt);
  _check(!descriptorCorrupt.isOk, 'descriptor rejects corrupt');
  _check(!concreteCorrupt.isOk, 'concrete rejects corrupt');
  // Same failure shape as the concrete decoder: target type and violation
  // count, not just the ok/err bit.
  if (descriptorCorrupt
      case BoundaryErr(:final targetType, :final violations)) {
    if (concreteCorrupt
        case BoundaryErr(
          targetType: final expectedType,
          violations: final expectedViolations,
        )) {
      _check(
        targetType == expectedType &&
            violations.length == expectedViolations.length,
        'descriptor corrupt error matches the concrete one',
      );
    } else {
      throw StateError('FAILED: concrete decoder must reject corrupt');
    }
  } else {
    throw StateError('FAILED: descriptor must reject corrupt');
  }

  // AC2 — keyDigestFromMap parity, single key.
  _check(
    productDesc.keyDigestFromMap(productDesc.encodeKey(alpha)).getOrThrow() ==
        productDesc.keyDigest(alpha),
    'Product keyDigestFromMap matches keyDigest byte-for-byte',
  );

  // AC2 — composite key incl. a NULLABLE component, null and non-null.
  const nullSku = CatalogItem.fromTrusted(
    sellerId: 's1',
    sku: null,
    title: 't',
  );
  const knownSku = CatalogItem.fromTrusted(
    sellerId: 's1',
    sku: 'sku-9',
    title: 't',
  );
  final ZorphyCompositeKeyDescriptor<CatalogItem, CatalogItemKey>
  catalogDesc = CatalogItem.descriptor;
  for (final item in const [nullSku, knownSku]) {
    _check(
      catalogDesc.keyDigestFromMap(catalogDesc.encodeKey(item)).getOrThrow() ==
          catalogDesc.keyDigest(item),
      'CatalogItem(${item.sku == null ? "null" : "non-null"} sku) '
      'keyDigestFromMap matches keyDigest byte-for-byte',
    );
  }

  // keyDigestOf parity, single and composite.
  _check(
    productDesc.keyDigestOf(productDesc.principalKeyOf(alpha)) ==
        productDesc.keyDigest(alpha),
    'Product keyDigestOf matches keyDigest',
  );
  // A wrongly typed single key is rejected like decodeKey rejects it, never
  // hashed through toString into the valid String key's digest.
  var wrongTypeRejected = false;
  try {
    productDesc.keyDigestOf(42);
  } on ArgumentError {
    wrongTypeRejected = true;
  }
  _check(wrongTypeRejected, 'Product keyDigestOf rejects a wrongly typed key');
  final compositeKey = catalogDesc
      .decodeKey(catalogDesc.encodeKey(knownSku))
      .getOrThrow();
  _check(
    catalogDesc.keyDigestOf(compositeKey) == catalogDesc.keyDigest(knownSku),
    'CatalogItem keyDigestOf matches keyDigest',
  );
  final nullCompositeKey = catalogDesc
      .decodeKey(catalogDesc.encodeKey(nullSku))
      .getOrThrow();
  _check(
    catalogDesc.keyDigestOf(nullCompositeKey) == catalogDesc.keyDigest(nullSku),
    'CatalogItem null sku keyDigestOf matches keyDigest',
  );

  // A missing non-nullable component is a boundary error, not a throw.
  _check(
    !catalogDesc.keyDigestFromMap(const {'sku': 'sku-9'}).isOk,
    'CatalogItem keyDigestFromMap rejects a missing component',
  );

  stdout.writeln('ALL PATCH WIRE CHECKS PASSED');
}
''';
