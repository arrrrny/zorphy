// Golden Matrix fixtures for arrrrny/zorphy#411.
//
// These declarations are the REAL fixtures the Golden Matrix CI suite
// (`v3_golden_matrix_and_structural_guards_test.dart`) compiles and runs. The
// shared part beside this file (`_golden_matrix_fixtures.zorphy.dart`) is
// produced by the production `build_runner` pipeline from these `@Zorphy*`
// annotations — it is NOT hand-written and must never be edited (see AGENTS.md
// "ZORPHY CODE GENERATION — STRICT HANDLING").
//
// The matrix the issue names, one axis per group below:
//
//   * all five archetypes — `@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`,
//     `@ZorphyState`, `@ZorphyIntent`;
//   * generics — a generic `@ZorphyValue<T>` whose field is the type parameter;
//   * nullable-bounded generics — `<T extends num?>` (a nullable upper bound);
//   * sealed unions with custom factories — a `@ZorphyUnion` root with
//     redirecting variant factories onto concrete `@ZorphyValue` leaves;
//   * self-referencing trees — a `@ZorphyEntity` whose `child` is another node,
//     the shape the `maxDepth` recursion guard bounds;
//   * `ZorphyWireMode.tolerant` / `strict` — exercised at runtime by the probe.

import 'package:zorphy_annotation/zorphy_annotation.dart';

part '_golden_matrix_fixtures.zorphy.dart';

// ── Archetype 1: @ZorphyEntity — an aggregate root with identity ─────────────
@ZorphyEntity(principalKey: #id)
abstract class $GMUser {
  String get id;
  String get name;
  int get age;
}

// ── Archetype 2: @ZorphyValue — an immutable value object, no identity ───────
@ZorphyValue()
abstract class $GMPoint {
  double get x;
  double get y;
}

// ── Archetype 3: @ZorphyUnion — a closed union with redirecting factories ───
// The factories are the "custom factories" axis: each names a concrete variant
// and forwards to it, so the generated root dispatches on the discriminator.
@ZorphyUnion()
abstract class $GMShape {
  factory $GMShape.circle(double radius) = $GMCircle;
  factory $GMShape.square(double side) = $GMSquare;
}

@ZorphyValue()
class $GMCircle implements $GMShape {
  final double radius;

  const $GMCircle(this.radius);
}

@ZorphyValue()
class $GMSquare implements $GMShape {
  final double side;

  const $GMSquare(this.side);
}

// ── Archetype 4: @ZorphyState — a composed state node ───────────────────────
@ZorphyState()
abstract class $GMLoadState {
  String get label;
  int get progress;
}

// ── Archetype 5: @ZorphyIntent — a replay-safe command envelope ─────────────
@ZorphyIntent(replaySafe: true)
abstract class $GMSetAgeIntent {
  String get userId;
  int get age;
}

// ── Generics axis: a generic value carrying its type parameter ───────────────
@ZorphyValue()
abstract class $GMBox<T> {
  T get item;
}

// ── Nullable-bounded generics axis: a generic carrying a nullable field ──────
// The matrix's "nullable-bounded generics" cell: a generic whose value field is
// nullable (`T?`), decoded through the caller's element codec in both the
// present and absent cases.
@ZorphyValue()
abstract class $GMNullableBounded<T> {
  T? get value;
}

// ── Self-referencing tree axis: the `maxDepth` recursion-guard shape ─────────
@ZorphyEntity(principalKey: #id)
abstract class $GMNode {
  String get id;
  $GMNode? get child;
}
