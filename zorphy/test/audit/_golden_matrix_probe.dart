// Deterministic Golden Matrix probe for arrrrny/zorphy#411.
//
// The launcher (`v3_golden_matrix_and_structural_guards_test.dart`) runs
// `build_runner` scoped to `_golden_matrix_fixtures.dart` first, then spawns
// this file's `main`. The probe imports the REAL generated fixtures and
// exercises every cell of the matrix the issue names, with zero timing and
// zero host-load dependence:
//
//   * all five archetypes — `@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`,
//     `@ZorphyState`, `@ZorphyIntent` — construct, round-trip through the wire
//     codecs, and expose their patch / descriptor surface;
//   * generics — `GMBox<T>` decodes its element through the caller's codec;
//   * nullable-bounded generics — `GMNullableBounded<T extends num?>`;
//   * sealed unions with custom factories — `GMShape.circle` / `.square`
//     stamp their discriminator and dispatch back through `fromWire`;
//   * self-referencing trees — `GMNode` is bounded by `maxDepth` on both the
//     decode and encode sides (no StackOverflowError);
//   * `ZorphyWireMode.tolerant` / `strict` — an additive unknown key is ignored
//     under tolerant and rejected with `unknown_field` under strict.
//
// A removed surface fails to COMPILE here — the same loud failure the
// structural guards rely on. Exit 0 = every cell green; exit 1 = a cell failed.

import 'dart:io';

import 'package:zorphy_annotation/zorphy_annotation.dart';

import '_golden_matrix_fixtures.dart';

void main() {
  final failures = <String>[];

  void check(String name, bool ok, String detail) {
    if (ok) {
      stdout.writeln('  ok  $name — $detail');
    } else {
      stdout.writeln('  FAIL $name — $detail');
      failures.add(name);
    }
  }

  stdout.writeln('Golden Matrix (zorphy#411)');
  stdout.writeln('');

  // ── Archetype 1: @ZorphyEntity — identity + patch + descriptor ───────────
  stdout.writeln('Archetype 1: @ZorphyEntity');
  final user = GMUser.fromTrusted(id: 'u1', name: 'Ada', age: 30);
  final userWire = user.toWire();
  final userBack = GMUser.fromWire(userWire).getOrThrow();
  check(
    'entity round-trips through the wire codec',
    userBack.id == 'u1' && userBack.name == 'Ada' && userBack.age == 30,
    'id=${userBack.id}, name=${userBack.name}, age=${userBack.age}',
  );
  final userPatch = GMUserPatch.diff(
    user,
    GMUser.fromTrusted(id: 'u1', name: 'Ada', age: 31),
  );
  check(
    'entity patch changedPaths names /age',
    userPatch.changedPaths.contains('/age'),
    'changedPaths=${userPatch.changedPaths}',
  );
  final patchedUser = userPatch.apply(user);
  check(
    'entity patch applies the changed field',
    patchedUser.age == 31 && patchedUser.name == 'Ada',
    'age=${patchedUser.age}',
  );
  check(
    'entity exposes a reflection-free descriptor',
    GMUser.descriptor.fields.isNotEmpty,
    'fields=${GMUser.descriptor.fields.length}',
  );

  // ── Archetype 2: @ZorphyValue — no identity, wire round-trip ─────────────
  stdout.writeln('');
  stdout.writeln('Archetype 2: @ZorphyValue');
  final point = GMPoint.fromTrusted(x: 1.5, y: -2.0);
  final pointBack = GMPoint.fromWire(point.toWire()).getOrThrow();
  check(
    'value round-trips through the wire codec',
    pointBack.x == 1.5 && pointBack.y == -2.0,
    'x=${pointBack.x}, y=${pointBack.y}',
  );

  // ── Archetype 3: @ZorphyUnion — custom factories + discriminator ─────────
  stdout.writeln('');
  stdout.writeln('Archetype 3: @ZorphyUnion (custom factories)');
  final circle = GMShape.circle(2.0);
  final circleWire = circle.toWire();
  check(
    'union variant stamps its discriminator',
    circleWire['kind'] == 'g_m_circle',
    'kind=${circleWire['kind']}',
  );
  final dispatched = GMShape.fromWire(circleWire).getOrThrow();
  check(
    'union dispatches back to the variant',
    dispatched is GMCircle && dispatched.radius == 2.0,
    'runtimeType=${dispatched.runtimeType}',
  );
  final square = GMShape.square(3.0);
  final squareBack = GMShape.fromWire(square.toWire()).getOrThrow();
  check(
    'the second factory dispatches to its variant',
    squareBack is GMSquare && squareBack.side == 3.0,
    'runtimeType=${squareBack.runtimeType}',
  );

  // ── Archetype 4: @ZorphyState — composed state node ──────────────────────
  stdout.writeln('');
  stdout.writeln('Archetype 4: @ZorphyState');
  final state = GMLoadState.fromTrusted(label: 'loading', progress: 42);
  final stateBack = GMLoadState.fromWire(state.toWire()).getOrThrow();
  check(
    'state round-trips through the wire codec',
    stateBack.label == 'loading' && stateBack.progress == 42,
    'label=${stateBack.label}, progress=${stateBack.progress}',
  );

  // ── Archetype 5: @ZorphyIntent — replay-safe command envelope ────────────
  stdout.writeln('');
  stdout.writeln('Archetype 5: @ZorphyIntent');
  final intent = GMSetAgeIntent(userId: 'u1', age: 21);
  final intentBack = GMSetAgeIntent.fromWire(intent.toWire()).getOrThrow();
  check(
    'intent round-trips through the wire codec',
    intentBack.userId == 'u1' && intentBack.age == 21,
    'userId=${intentBack.userId}, age=${intentBack.age}',
  );

  // ── Generics axis: GMBox<T> decodes its element through the caller ───────
  stdout.writeln('');
  stdout.writeln('Generics: GMBox<T>');
  final box = GMBox<int>.fromTrusted(item: 7);
  final boxBack = GMBox.fromWire<int>(
    box.toWire(encodeT: _encodeInt),
    _decodeInt,
  ).getOrThrow();
  check(
    'generic value decodes its element',
    boxBack.item == 7,
    'item=${boxBack.item}',
  );

  // ── Nullable-bounded generics axis: <T extends num?> ─────────────────────
  stdout.writeln('');
  stdout.writeln('Nullable generics: GMNullableBounded<T> (nullable field)');
  final bounded = GMNullableBounded<int>.fromTrusted(value: 5);
  final boundedBack = GMNullableBounded.fromWire<int>(
    bounded.toWire(encodeT: _encodeInt),
    _decodeInt,
  ).getOrThrow();
  check(
    'nullable-bounded value decodes a present value',
    boundedBack.value == 5,
    'value=${boundedBack.value}',
  );
  final boundedNull = GMNullableBounded<int>.fromTrusted();
  final boundedNullBack = GMNullableBounded.fromWire<int>(
    boundedNull.toWire(encodeT: _encodeInt),
    _decodeInt,
  ).getOrThrow();
  check(
    'nullable-bounded value decodes an absent value',
    boundedNullBack.value == null,
    'value=${boundedNullBack.value}',
  );

  // ── Self-referencing tree axis: maxDepth bounds both directions ──────────
  stdout.writeln('');
  stdout.writeln('Self-referencing tree: GMNode (maxDepth)');
  final leaf = GMNode.fromTrusted(id: 'leaf');
  final root = GMNode.fromTrusted(id: 'root', child: leaf);
  final rootBack = GMNode.fromWire(root.toWire()).getOrThrow();
  check(
    'a shallow tree round-trips',
    rootBack.id == 'root' && rootBack.child?.id == 'leaf',
    'child=${rootBack.child?.id}',
  );

  Object? deep = leaf.toWire();
  for (var i = 0; i < 100; i++) {
    deep = <String, Object?>{'id': 'n-$i', 'child': deep};
  }
  final boundedTree = GMNode.fromWire(
    deep as Map<String, Object?>,
    maxDepth: 64,
  );
  check(
    'a 100-level tree with maxDepth 64 is rejected',
    !boundedTree.isOk,
    'isOk=${boundedTree.isOk}',
  );
  final deepErr = boundedTree as BoundaryErr<GMNode>;
  check(
    'the recursion guard reports max_depth_exceeded',
    deepErr.violations.any((v) => v.code == 'max_depth_exceeded'),
    'codes=${deepErr.violations.map((v) => v.code).toList()}',
  );

  Object? encodeFailure;
  GMNode chain = leaf;
  for (var i = 0; i < 20000; i++) {
    chain = GMNode.fromTrusted(id: 'c-$i', child: chain);
  }
  try {
    chain.toWire(maxDepth: 64);
  } on StateError catch (error) {
    encodeFailure = error;
  }
  check(
    'a 20 000-node chain does not overflow toWire',
    encodeFailure != null &&
        encodeFailure.toString().contains('max_depth_exceeded'),
    'encodeFailure=${encodeFailure != null}',
  );

  // ── ZorphyWireMode.tolerant / strict axis ────────────────────────────────
  stdout.writeln('');
  stdout.writeln('ZorphyWireMode: tolerant vs strict');
  final withExtra = Map<String, Object?>.of(userWire)..['futureField'] = 123;
  final tolerant = GMUser.fromWire(withExtra);
  check(
    'tolerant (default) ignores an additive unknown key',
    tolerant.isOk && tolerant.getOrThrow().id == 'u1',
    'isOk=${tolerant.isOk}',
  );
  final strict = GMUser.fromWire(withExtra, mode: ZorphyWireMode.strict);
  check(
    'strict rejects an additive unknown key',
    !strict.isOk,
    'isOk=${strict.isOk}',
  );
  final strictErr = strict as BoundaryErr<GMUser>;
  check(
    'strict reports unknown_field at the offending pointer',
    strictErr.violations.any(
      (v) => v.code == 'unknown_field' && v.path == '/futureField',
    ),
    'violations=${strictErr.violations.map((v) => '${v.code}@${v.path}').toList()}',
  );
  final strictClean = GMUser.fromWire(userWire, mode: ZorphyWireMode.strict);
  check(
    'strict accepts a payload with only declared keys',
    strictClean.isOk,
    'isOk=${strictClean.isOk}',
  );

  stdout.writeln('');
  if (failures.isEmpty) {
    stdout.writeln('ALL GOLDEN MATRIX CHECKS GREEN');
    exit(0);
  } else {
    stdout.writeln('GOLDEN MATRIX FAILURES: ${failures.join(', ')}');
    exit(1);
  }
}

/// The `int` element codec `GMBox<int>` / `GMNullableBounded<int>` decode with.
ZorphyBoundaryResult<int> _decodeInt(
  Map<String, Object?> raw, {
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
  int depth = 0,
  int maxDepth = 64,
}) {
  final value = raw['n'];
  if (value is int) return BoundaryOk<int>(value);
  return BoundaryErr<int>(
    targetType: 'int',
    violations: <FieldViolation>[
      FieldViolation(
        path: '/n',
        expected: 'int',
        actual: '${value.runtimeType}',
      ),
    ],
  );
}

/// The matching `int` encoder: wraps the scalar in a single-key map so the
/// generic element travels as a `Map<String, Object?>` like every other codec.
Map<String, Object?> _encodeInt(
  int value, {
  int depth = 0,
  int maxDepth = 64,
}) => <String, Object?>{'n': value};
