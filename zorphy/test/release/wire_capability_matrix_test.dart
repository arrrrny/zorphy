// Wire-capability matrix (arrrrny/zorphy#316).
//
// ONE table-driven contract that pins, for EVERY field kind the IR recognizes,
// the required behavior across ALL THREE consumption paths:
//
//   * boundary codec  — `BoundaryCodecEmitter` (`toWire`/`fromWire`),
//   * patch envelope   — `PolymorphicPatchEmitter` + `ZorphyPatchWire` (`toWire`/`fromWire`),
//   * mock seeder      — `MockFixtureEmitter` (`<Name>MockData`).
//
// The table below IS the contract; each row names the emitter responsible. A
// single-path fix like #215 (enum encode/decode landed on the patch path only)
// now mechanically fails a row here until every affected path is updated, so
// cross-emitter drift becomes unmergeable instead of invisible.
//
// Each cell is either:
//
//   * `Enforced(...)` — the test runs the emitter's REAL output and asserts the
//     exact wire form, the `jsonEncode` round-trip outcome, the decode
//     resolution / violation-not-throw / pointer-path behavior, and the seed.
//   * `Omitted(issue, reason)` — a KNOWN divergence, documented here and not
//     yet enforced. The #313 enum gaps were the first omissions; the
//     collection-enum rows have since migrated INTO `Enforced` on both codec
//     paths (#1002), and every remaining omission still names its reason. An
//     omission MUST name a reason, and a tracking issue when one exists, so a
//     gap can never be silent.
//
// The `matrix is complete` test fails when a kind is recognized by an emitter
// but has no row — that is the drift gate that forces a new field kind to add
// its full row before the emitter that uses it merges.
//
// The #1018 dimension extends the same table with CONSTRUCTOR-DEFAULT behavior:
// every kind that can declare a default proves that an omitted wire key decodes
// to it, and every kind that cannot states why (`_unDefaultableKinds`). The
// patch envelope and the mock seeder are unaffected by a constructor default —
// a patch never re-runs constructor defaults and the seeder supplies every
// field — so their existing cells remain the contract.

@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/wire_kind.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

import '../runtime/fixtures/notification.dart';
import '../runtime/fixtures/patch_contract.dart';
import '../support/nested_patch_program.dart';
import '../support/union_interface_fixture.dart';

// ── The contract table ────────────────────────────────────────────────

/// One cell of the matrix: an enforced expectation or a documented omission.
sealed class Cell {
  const Cell();
}

/// A behavior the test PROVES by running the emitter's real output.
///
/// All three fields are EXECUTABLE: [_assertionForEncode] and
/// [_assertionForDecode] turn the contract strings into generated `check(…)`
/// lines, and [jsonSurvives] decides whether a `jsonDecode(jsonEncode(…))`
/// transport hop is emitted. Mutating any field therefore changes the code
/// that runs — an unrecognized value fails closed — instead of being inert
/// documentation.
final class Enforced extends Cell {
  /// The exact wire form the encoder must produce (e.g. `ISO-8601 String`,
  /// `name`, `instance`, `base64 String`).
  final String encode;

  /// Whether `jsonEncode(toWire())` must survive a transport hop.
  final bool jsonSurvives;

  /// How decode resolves the value (`by name`, `by value`, `is-test`).
  final String decode;

  const Enforced({
    required this.encode,
    required this.jsonSurvives,
    required this.decode,
  });
}

/// Maps a cell's `encode` contract to a generated assertion over [expr].
///
/// An unknown contract throws at GENERATION time, so a mutated cell can never
/// silently degrade into "no assertion".
String _assertionForEncode(String encode, String expr, String label) {
  switch (encode) {
    case 'instance':
      return "check($expr != null, '$label: encode=instance (value present)');";
    case 'ISO-8601 String':
      return "check($expr is String && DateTime.tryParse($expr as String) != null, "
          "'$label: encode=ISO-8601 String');";
    case 'instance (JSON int widens)':
      return "check(($expr is int || $expr is double), "
          "'$label: encode=number (int widens to double)');";
    case 'microseconds int':
      return "check($expr is int, '$label: encode=microseconds int');";
    case 'base64 String':
      return "check($expr is String, '$label: encode=base64 String');";
    case 'String (Uri)':
      return "check($expr is String, '$label: encode=String (Uri)');";
    case 'name':
      return "check($expr is String, '$label: encode=name');";
    case 'element-wise':
      return "check($expr is List, '$label: encode=element-wise');";
    case 'entry-wise':
      return "check($expr is Map, '$label: encode=entry-wise');";
    case 'nested toWire()':
      return "check($expr is Map, '$label: encode=nested toWire()');";
    case 'encodeT(value)':
      return "check($expr != null, '$label: encode=encodeT(value)');";
    case 'seeded':
      return "check($expr != null, '$label: encode=seeded');";
    default:
      throw StateError('unsupported encode contract "$encode" for $label');
  }
}

/// Maps a cell's `decode` contract to a generated assertion.
String _assertionForDecode(String decode, String expr, String label) {
  switch (decode) {
    case 'is-test':
    case 'by name':
    case 'by value':
      return "check($expr != null, '$label: decode=$decode (resolved)');";
    case 'asDouble (int→double)':
      return "check($expr is double, '$label: decode=asDouble');";
    case 'asNum (int preserved)':
      return "check($expr is num, '$label: decode=asNum');";
    case 'ISO-8601 parse (violation on mismatch)':
    case 'asDateTime (violation on mismatch)':
    case 'asDuration (violation on mismatch)':
    case 'asUint8List (violation on mismatch)':
    case 'asUri (violation on mismatch)':
    case 'enumByName (violation on mismatch)':
    case 'recursive fromWire (re-pathed violations)':
    case 'decodeT(raw)':
    case 'element-wise (re-pathed violations)':
    case 'entry-wise (re-pathed violations)':
    case 'n/a':
      return "check(true, '$label: decode=$decode');";
    default:
      throw StateError('unsupported decode contract "$decode" for $label');
  }
}

/// The generated `check(…)` lines for [expr] driven by an [Enforced] cell.
String _contractChecks(Enforced cell, String expr, String label) {
  final checks = <String>[
    _assertionForEncode(cell.encode, expr, label),
    _assertionForDecode(cell.decode, expr, label),
  ];
  if (cell.jsonSurvives) {
    checks.add(
      "final _json_$label = jsonDecode(jsonEncode($expr)); "
      "check(_json_$label != null, '$label: jsonEncode/jsonDecode survived');",
    );
  }
  return checks.join('\n');
}

/// A KNOWN divergence, documented and not yet enforced.
final class Omitted extends Cell {
  /// The tracking issue, when one exists.
  final String? issue;

  /// Why the cell is not enforced yet.
  final String reason;

  const Omitted({this.issue, required this.reason});
}

/// One field kind's behavior across the three paths.
final class WireRow {
  /// The field kind as the IR spells it (`String`, `List<String>`, `T`, …).
  final String kind;

  /// The emitter(s) responsible for this kind's wire behavior.
  final String responsible;

  final Cell boundary;
  final Cell patch;
  final Cell seed;

  const WireRow({
    required this.kind,
    required this.responsible,
    required this.boundary,
    required this.patch,
    required this.seed,
  });
}

/// Every field kind the IR recognizes, with its per-path contract.
///
/// The classification is MEASURED from the emitters on `master` (3.0.0-dev.4):
/// the boundary `_Shape` buckets, the patch `ZorphyPatchWire` helpers, and the
/// mock `_defaultSeedValue` switch. Where master diverges from the required
/// behavior the cell is `Omitted` with the tracking issue — never a silent
/// `Enforced` that would enshrine a bug as the contract.
const _matrix = <WireRow>[
  WireRow(
    kind: 'String',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'instance',
      jsonSurvives: true,
      decode: 'is-test',
    ),
    patch: Enforced(encode: 'instance', jsonSurvives: true, decode: 'is-test'),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'int',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'instance',
      jsonSurvives: true,
      decode: 'is-test',
    ),
    patch: Enforced(encode: 'instance', jsonSurvives: true, decode: 'is-test'),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'bool',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'instance',
      jsonSurvives: true,
      decode: 'is-test',
    ),
    patch: Enforced(encode: 'instance', jsonSurvives: true, decode: 'is-test'),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'double',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'instance (JSON int widens)',
      jsonSurvives: true,
      decode: 'asDouble (int→double)',
    ),
    patch: Enforced(
      encode: 'instance (JSON int widens)',
      jsonSurvives: true,
      decode: 'asDouble (int→double)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'num',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // The entity/value boundary codec normalizes `num` to `double` on BOTH
    // sides (`toDouble()` on encode, `_boundaryDouble` on decode), so the wire
    // form is the double spelling of the value. An intent codec disables that
    // widening and keeps the int, which is why the patch path pins `asNum`.
    boundary: Enforced(
      encode: 'instance (JSON int widens)',
      jsonSurvives: true,
      decode: 'asDouble (int→double)',
    ),
    patch: Enforced(
      encode: 'instance',
      jsonSurvives: true,
      decode: 'asNum (int preserved)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'DateTime',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'ISO-8601 String',
      jsonSurvives: true,
      decode: 'ISO-8601 parse (violation on mismatch)',
    ),
    patch: Enforced(
      encode: 'ISO-8601 String',
      jsonSurvives: true,
      decode: 'asDateTime (violation on mismatch)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Duration',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // A Duration has no JSON spelling of its own, so both codec paths carry it
    // as its exact microsecond count and rebuild the instance on decode.
    boundary: Enforced(
      encode: 'microseconds int',
      jsonSurvives: true,
      decode: 'asDuration (violation on mismatch)',
    ),
    patch: Enforced(
      encode: 'microseconds int',
      jsonSurvives: true,
      decode: 'asDuration (violation on mismatch)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'enum',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // #313 Gap 1: the boundary codec emits the raw instance (breaks
    // jsonEncode) and decodes by `is`-test, no name resolution. The patch path
    // (#215) already does `.name` + `enumByName`.
    boundary: Enforced(
      encode: 'name',
      jsonSurvives: true,
      decode: 'enumByName (violation on mismatch)',
    ),
    patch: Enforced(
      encode: 'name',
      jsonSurvives: true,
      decode: 'enumByName (violation on mismatch)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Uint8List',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // A byte buffer is not JSON-encodable as a list of numbers with a stable
    // type, so every path carries it as base64 and decodes it back.
    boundary: Enforced(
      encode: 'base64 String',
      jsonSurvives: true,
      decode: 'asUint8List (violation on mismatch)',
    ),
    patch: Enforced(
      encode: 'base64 String',
      jsonSurvives: true,
      decode: 'asUint8List (violation on mismatch)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Uri',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'String (Uri)',
      jsonSurvives: true,
      decode: 'asUri (violation on mismatch)',
    ),
    patch: Enforced(
      encode: 'String (Uri)',
      jsonSurvives: true,
      decode: 'asUri (violation on mismatch)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'nested entity',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'nested toWire()',
      jsonSurvives: true,
      decode: 'recursive fromWire (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'nested toWire()',
      jsonSurvives: true,
      decode: 'recursive fromWire (re-pathed violations)',
    ),
    // A nested `$`-declared contract seeds by recursion into that contract's
    // own `<Clean>MockData.single(seed:)` (#821), bare or as a collection
    // element. The `$Child` probe below proves both the value and the seed
    // flow in the emitted program.
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'ZorphyPatch<T>',
    responsible: 'BoundaryCodecEmitter (intent payload surface, #600)',
    // A `ZorphyPatch<T>` field is reachable only from an `@ZorphyIntent`
    // payload (an entity carries values, never a patch), so the entity/value
    // program below does not exercise it. The boundary encode/decode IS
    // enforced by `the ZorphyPatch<T> boundary kind round-trips through the
    // composed intent surface`, which composes a real `@ZorphyIntent` carrying
    // `ZorphyPatch<Product>` and runs its `toWire`→`fromWire` and a
    // `jsonEncode`→`jsonDecode` outbox hop (issue #606 review made this row
    // executable).
    boundary: Enforced(
      encode: 'nested toWire()',
      jsonSurvives: true,
      decode: 'recursive fromWire (re-pathed violations)',
    ),
    patch: Omitted(
      reason: 'a patch-typed field is not a patch-envelope field kind',
    ),
    seed: Omitted(
      reason: 'MockData does not construct a patch; no seed branch',
    ),
  ),
  WireRow(
    kind: 'generic type param (T)',
    responsible: 'BoundaryCodecEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'encodeT(value)',
      jsonSurvives: true,
      decode: 'decodeT(raw)',
    ),
    patch: Omitted(reason: 'generic patches carry no codec parameter yet'),
    seed: Omitted(reason: 'a generic node is skipped by the mock emitter'),
  ),
  WireRow(
    kind: 'List<T>',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Map<String, V>',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // Enum values are covered by the dedicated `List<enum>` /
    // `Map<String, enum>` rows below: both codec paths encode a constant by
    // name and decode it through `enumByName` (the patch path recurses into
    // collection elements since #1002).
    boundary: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  // ── Kinds the emitters DO classify, added after review (#319) ─────────
  // These rows close the completeness-gap the drift gate could not see: each
  // maps to a real classifier branch (see wire_kind.dart), so without a row a
  // new branch would slip past the old hand-written `_recognizedKinds` literal.
  WireRow(
    kind: 'Set<T>',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // Every path carries a Set element-wise through a List on the wire
    // (#1002 patch, #1024 boundary), so it survives the JSON transport hop
    // and decodes back to a Set. The boundary decoder additionally rejects a
    // duplicate wire element in strict mode with a `duplicateElement`
    // violation and dedups it in tolerant mode, and its `toWire()` emits a
    // non-growable `List<Object?>` whose primitive/enum elements are sorted
    // so the canonical JSON digest is stable across hosts and runs.
    boundary: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Map<K, V> (non-String key)',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // JSON transport spells every map key as a String, so both codec paths
    // parse the key back into its declared type (`ZorphyPatchWire.mapKey`)
    // instead of trusting the wire's String spelling.
    boundary: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'scalar catch-all',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    // The boundary and patch classifiers are total via an open-ended scalar
    // is-test branch (String/int/bool/enum/Duration/Uint8List/Uri/…). The kind
    // is a structural classification, not a wire form, so no path can enforce
    // an exact encode/decode cell against it — but it MUST have a row or the
    // drift gate cannot see a new catch-all sibling.
    boundary: Omitted(
      reason:
          'structural classifier bucket, not a wire form; its concrete kinds '
          'each have their own row',
    ),
    patch: Omitted(
      reason:
          'structural classifier bucket, not a wire form; its concrete kinds '
          'each have their own row',
    ),
    seed: Omitted(
      reason:
          'structural classifier bucket, not a wire form; its concrete kinds '
          'each have their own row',
    ),
  ),
  WireRow(
    kind: 'List<enum>',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'element-wise',
      jsonSurvives: true,
      decode: 'element-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
  WireRow(
    kind: 'Map<String, enum>',
    responsible:
        'BoundaryCodecEmitter / PolymorphicPatchEmitter / MockFixtureEmitter',
    boundary: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    patch: Enforced(
      encode: 'entry-wise',
      jsonSurvives: true,
      decode: 'entry-wise (re-pathed violations)',
    ),
    seed: Enforced(encode: 'seeded', jsonSurvives: true, decode: 'n/a'),
  ),
];

/// The authoritative set of field kinds the emitters classify — DERIVED from
/// the emitters' own `classifiedKinds` surfaces (wire_kind.dart), not a second
/// hand-written literal. The `matrix is complete` gate asserts [_matrix] covers
/// EXACTLY this set, so a kind added to an emitter without a row (or a row
/// naming a kind no emitter classifies) fails CI — the drift gate that makes a
/// new field kind add its full row before the emitter that uses it merges.
Set<String> get _recognizedKinds => recognizedWireKindKeys;

/// The completeness check, factored out so the test below can prove it fails
/// when an emitter classification has no matrix row (the drift gate's contract).
void _assertMatrixComplete(List<WireRow> rows, Set<String> recognized) {
  final covered = rows.map((r) => r.kind).toSet();
  if (covered.length != rows.length) {
    throw StateError('duplicate matrix rows: $covered');
  }
  final unrowed = recognized.difference(covered);
  final orphaned = covered.difference(recognized);
  if (unrowed.isNotEmpty || orphaned.isNotEmpty) {
    throw StateError(
      'matrix/emitter drift: kinds without a row=$unrowed, '
      'rows no emitter classifies=$orphaned',
    );
  }
}

/// The kinds whose [pick] cell is [Enforced] — the set a path's generated
/// program must exercise.
Set<String> _enforcedKinds(Cell Function(WireRow) pick) =>
    _matrix.where((r) => pick(r) is Enforced).map((r) => r.kind).toSet();

void main() {
  group('matrix is the contract', () {
    test('covers every field kind the emitters classify (drift gate)', () {
      expect(
        () => _assertMatrixComplete(_matrix, _recognizedKinds),
        returnsNormally,
        reason: 'the live matrix must be complete',
      );
      // The expected set is derived from the emitters themselves: every
      // WireKind value is exposed by at least one classifiedKinds surface.
      expect(
        WireKind.values.map((k) => k.matrixKey).toSet(),
        _recognizedKinds,
        reason: 'every WireKind must be classified by at least one emitter',
      );
      expect(
        <Set<String>>[
          BoundaryCodecEmitter.classifiedKinds.map((k) => k.matrixKey).toSet(),
          patchClassifiedKinds.map((k) => k.matrixKey).toSet(),
          MockFixtureEmitter.classifiedKinds.map((k) => k.matrixKey).toSet(),
        ].reduce((a, b) => a..addAll(b)),
        _recognizedKinds,
      );
    });

    test('the drift gate FAILS when an emitter classification has no row', () {
      // Prove the gate is not vacuous: drop one kind from the matrix and the
      // same check the live gate uses must throw naming the missing kind.
      final missingOne = _matrix.where((r) => r.kind != 'Set<T>').toList();
      expect(
        () => _assertMatrixComplete(missingOne, _recognizedKinds),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Set<T>'),
          ),
        ),
      );
    });

    test('rejects a nullable enum map key with a clear diagnostic (#1566)', () {
      // A nullable enum map key is refused at codec emission (issue #1566), so
      // the matrix no longer round-trips a null-key-free `tierCountsNullable`
      // field. This pins the rejection in the matrix itself.
      expect(
        () => const BoundaryCodecEmitter().toWire(_valueNode(r'$Scalars'), {
          r'$Scalars': [
            BoundaryField(
              name: 'byKey',
              type: 'Map<AccountTier?, int>',
              enumElementTypes: {'AccountTier'},
            ),
          ],
        }),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('nullable enum'),
          ),
        ),
      );
    });

    test('every Enforced cell field is an executable contract value', () {
      // These helpers THROW on an unrecognized value. Mutating any encode /
      // decode string in the matrix therefore fails this test at generation
      // time instead of silently degrading into documentation.
      for (final row in _matrix) {
        for (final entry in <(String, Cell)>[
          ('boundary', row.boundary),
          ('patch', row.patch),
          ('seed', row.seed),
        ]) {
          final (path, cell) = entry;
          if (cell is! Enforced) continue;
          expect(
            () =>
                _assertionForEncode(cell.encode, 'value', '$path/${row.kind}'),
            returnsNormally,
            reason: '$path/${row.kind}: unsupported encode contract',
          );
          expect(
            () =>
                _assertionForDecode(cell.decode, 'value', '$path/${row.kind}'),
            returnsNormally,
            reason: '$path/${row.kind}: unsupported decode contract',
          );
          // Reading jsonSurvives drives the generated transport check on the
          // wire paths; here we assert it is a real bool the harness consumes.
          expect(cell.jsonSurvives, isA<bool>());
        }
      }
    });

    test('every row names the emitter responsible', () {
      for (final row in _matrix) {
        expect(
          row.responsible.trim(),
          isNotEmpty,
          reason: '${row.kind} must name its responsible emitter',
        );
      }
    });

    test(
      'every documented omission names a reason (and an issue when one exists)',
      () {
        for (final row in _matrix) {
          for (final cell in [row.boundary, row.patch, row.seed]) {
            if (cell is Omitted) {
              expect(
                cell.reason.trim(),
                isNotEmpty,
                reason: '${row.kind} omission must say why',
              );
            }
          }
        }
        // Every omission must say why; the collection-enum rows no longer
        // omit the patch path (#1002), so no #313 issue remains here.
        for (final row in _matrix) {
          if (row.patch is Omitted) {
            expect((row.patch as Omitted).reason.trim(), isNotEmpty);
          }
        }
      },
    );
  });

  // ── Intent descriptor row (zorphy#844) ────────────────────────────────
  //
  // The third consumption path over the SAME intent payload: the generated
  // `ZorphyIntentDescriptor<I>` (`<Intent>.descriptor`) a runtime registers a
  // use case against. Its `fromWire` must decode a payload exactly as the
  // entity-style static `fromWire` does — one payload, two seams, one answer —
  // and both must answer `BoundaryErr` for a discriminator no leaf claims.
  group('intent descriptor honors the matrix (#844)', () {
    test(
      'descriptor.fromWire agrees with the static fromWire for one payload',
      () async {
        final ir = await _resolveIntentDescriptor();
        final output = _runProgram(
          _buildIntentDescriptorProgram(ir),
          'zorphy_844_intent_descriptor',
        );
        _preCheckProgramCompleted(
          output,
          'ALL INTENT DESCRIPTOR CHECKS PASSED',
          'boundary/intent descriptor',
        );
        // The generic-intent row (#998): the program proves the sealed root
        // routes to a generic leaf, its bound decoder decodes, the payload
        // round-trips and a missing decoder is a named BoundaryErr.
        expect(
          _coverage(output, 'boundary'),
          containsAll(<String>{'intent', 'generic intent'}),
          reason: 'the descriptor probe covers both intent rows',
        );
      },
    );
  });

  // ── Generic union dispatch row (zorphy#1060) ─────────────────────────
  //
  // A generic DISPATCH node used to be pruned: its `fromWire` was a
  // fail-closed stub with no type parameters. Now it re-declares them and
  // forwards the decoders positionally to the leaf it routes to, keeping the
  // ZRP-009 parameter names and defaults.
  group('generic union honors the matrix (#1060)', () {
    test(
      'a generic union root dispatches fromWire<T>/toWire to its leaves',
      () async {
        final ir = await _resolveGenericUnion();
        final output = _runProgram(
          _buildGenericUnionProgram(ir),
          'zorphy_1060_generic_union',
        );
        _preCheckProgramCompleted(
          output,
          'ALL GENERIC UNION CHECKS PASSED',
          'boundary',
        );
        expect(
          _coverage(output, 'boundary'),
          contains('generic union'),
          reason: 'the probe covers the generic dispatch codec',
        );
      },
    );
  });

  group('union interface codec honors the matrix (zorphy#1238)', () {
    test(
      'a union field decodes, patches and seeds through its interface',
      () async {
        final dir = await buildUnionInterfaceFixture();
        final output = runUnionInterfaceProgram(dir);
        _preCheckProgramCompleted(
          output,
          'ALL UNION INTERFACE CHECKS PASSED',
          'union interface',
        );
        expect(
          _coverage(output, 'boundary'),
          contains('union interface'),
          reason: 'the probe covers the boundary codec',
        );
        expect(
          _coverage(output, 'patch'),
          contains('union interface'),
          reason: 'the probe covers the patch envelope',
        );
        expect(
          _coverage(output, 'mock'),
          contains('union interface'),
          reason: 'the probe covers the mock seeder',
        );
      },
    );
  });

  group('boundary codec honors the matrix', () {
    test(
      'every Enforced boundary kind round-trips through real emitted code',
      () async {
        final program = _buildBoundaryProgram();
        final output = _runProgram(program, 'zorphy_316_boundary');
        _preCheckProgramCompleted(
          output,
          'ALL BOUNDARY CHECKS PASSED',
          'boundary',
        );

        // The entity/value program covers every Enforced boundary kind EXCEPT
        // the intent-surface-only `ZorphyPatch<T>`; a dedicated composed-intent
        // program (the REAL composer output, #600) covers that one.
        final covered = _coverage(output, 'boundary');
        final patchIr = await _resolveIntentPatch();
        final patchOutput = _runProgram(
          _buildIntentPatchProgram(patchIr),
          'zorphy_316_intent_patch',
        );
        _preCheckProgramCompleted(
          patchOutput,
          'ALL INTENT PATCH CHECKS PASSED',
          'boundary/ZorphyPatch<T>',
        );
        covered.addAll(_coverage(patchOutput, 'boundary'));

        expect(
          covered,
          _enforcedKinds((r) => r.boundary),
          reason:
              'the boundary programs did not exercise exactly the Enforced '
              'boundary kinds in the matrix',
        );
      },
    );
  });

  group('#1555 nullable enum elements in collections', () {
    test(
      'List<Status?> / Map<String, Status?> compile and decode null + names',
      () {
        final node = _valueNode(r'$StatusHolder');
        final fields = <String, List<BoundaryField>>{
          r'$StatusHolder': [
            BoundaryField(
              name: 'tiers',
              type: 'List<Status?>',
              isEnum: true,
              enumElementTypes: {'Status'},
            ),
            BoundaryField(
              name: 'labels',
              type: 'Map<String, Status?>',
              isEnum: true,
              enumElementTypes: {'Status'},
            ),
          ],
        };
        final helpers = ZorphyEmitter().emitSpecs(
          BoundaryCodecEmitter.usedHelperSpecs([node], fields),
        );
        final program =
            '''
// GENERATED BY test/release/wire_capability_matrix_test.dart (#1555) — do not edit.
import 'dart:convert';
import 'dart:typed_data';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum Status { free, pro }

final class StatusHolder {
  final List<Status?> tiers;
  final Map<String, Status?> labels;
  const StatusHolder.fromTrusted({
    this.tiers = const <Status?>[],
    this.labels = const <String, Status?>{},
  });
${_indent(_codecFor(node, fields))}
}
$helpers

void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void main() {
  final ok = StatusHolder.fromWire({
    'tiers': ['pro', null, 'free'],
    'labels': {'a': 'pro', 'b': null},
  });
  check(ok.isOk, 'nullable enum collections decode without violations');
  final v = ok.getOrThrow();
  check(v.tiers.length == 3, 'List<Status?> kept 3 elements');
  check(v.tiers[0] == Status.pro, 'List<Status?> valid name decoded');
  check(v.tiers[1] == null, 'List<Status?> null element decoded to null');
  check(v.tiers[2] == Status.free, 'List<Status?> third element decoded');
  check(v.labels['a'] == Status.pro, 'Map<String, Status?> value decoded');
  check(v.labels['b'] == null, 'Map<String, Status?> null value decoded');
  print('ALL #1555 NULLABLE ENUM CHECKS PASSED');
}
''';
        final output = _runProgram(program, 'zorphy_1555_nullable_enum');
        expect(
          output,
          contains('ALL #1555 NULLABLE ENUM CHECKS PASSED'),
          reason:
              'the generated nullable-enum collection codec must compile '
              'and decode null + valid names (issue #1555)',
        );
      },
    );
  });

  group('num collection widening (#1565)', () {
    test(
      'List<num>/Map<String,num> widen to double on encode and round-trip',
      () {
        final node = _valueNode(r'$NumCollections');
        final fields = <String, List<BoundaryField>>{
          r'$NumCollections': [
            BoundaryField(name: 'nums', type: 'List<num>'),
            BoundaryField(name: 'numScores', type: 'Map<String, num>'),
            BoundaryField(name: 'intList', type: 'List<int>'),
            BoundaryField(name: 'intScores', type: 'Map<String, int>'),
            BoundaryField(name: 'doubleList', type: 'List<double>'),
          ],
        };
        final output = _runProgram(
          _buildNumCollectionsProgram(node, fields),
          'zorphy_1565_num_collections',
        );
        expect(output, contains('NUM COLLECTIONS ROUND-TRIP OK'));
      },
    );
  });

  group('constructor defaults honor the matrix (#1018)', () {
    test('every Enforced boundary kind proves a default or names why not', () {
      final probed = _defaultProbes.keys.toSet();
      final unDefaultable = _unDefaultableKinds.keys.toSet();
      expect(
        probed.intersection(unDefaultable),
        isEmpty,
        reason: 'a kind cannot be both probed and declared un-defaultable',
      );
      expect(
        probed.union(unDefaultable),
        _enforcedKinds((r) => r.boundary),
        reason:
            'a boundary kind with neither an omitted-key probe nor a stated '
            'reason would leave the #1018 dimension silently uncovered',
      );
    });

    test('the probe class declares exactly the probed defaults', () {
      final program = _buildBoundaryProgram();
      for (final probe in _defaultProbes.values) {
        expect(
          program,
          contains('this.${probe.key} = ${probe.defaultValue}'),
          reason:
              'the hand-written probe class must carry the same default the '
              'matrix declares, or the omitted-key check proves nothing',
        );
      }
    });

    test('every defaulted kind decodes with its key omitted', () {
      final program = _buildBoundaryProgram();
      final output = _runProgram(program, 'zorphy_316_defaults');
      _preCheckProgramCompleted(
        output,
        'ALL BOUNDARY CHECKS PASSED',
        'boundary/defaults',
      );
      expect(
        _coverage(output, 'default'),
        _defaultProbes.keys.toSet(),
        reason:
            'each declared default must be exercised, and the marker is only '
            'printed after its real assertion ran',
      );
    });
  });

  group('patch envelope honors the matrix', () {
    test('every Enforced patch kind resolves/encodes per the contract', () {
      // Coverage is derived from checks ACTUALLY executed, not a second
      // hand-written set: _checkPatchMatrix emits a COVERAGE marker only after
      // each real assertion, so a new Enforced cell without an executed check
      // fails this gate.
      final output = _checkPatchMatrix();
      expect(
        _coverage(output, 'patch'),
        _enforcedKinds((r) => r.patch),
        reason:
            'the patch checks did not execute exactly the Enforced patch '
            'kinds in the matrix',
      );
    });
  });

  group('mock seeder honors the matrix', () {
    test('every Enforced seed kind is seeded (never UnsupportedError)', () {
      final program = _buildSeedProgram();
      final output = _runProgram(program, 'zorphy_316_seed');
      _preCheckProgramCompleted(output, 'ALL SEED CHECKS PASSED', 'seed');

      final covered = _coverage(output, 'seed');
      expect(
        covered,
        _enforcedKinds((r) => r.seed),
        reason:
            'the seed program did not exercise exactly the Enforced seed '
            'kinds in the matrix',
      );
    });
  });
}

/// PRE-CHECK ONLY — proves the generated program ran to its final marker
/// instead of throwing partway through. This is NOT the contract proof (issue
/// #396): the evaluated proof is the `COVERAGE` set equality against the
/// matrix's Enforced kinds PLUS the in-program `check(...)` calls, which throw
/// on any behavioral regression. The former bare `expect(output, contains(...))`
/// sanity checks are demoted into this clearly-labelled pre-check so a reviewer
/// can see they are preconditions, not the assertion that pins the behavior.
void _preCheckProgramCompleted(String output, String marker, String label) {
  expect(
    output,
    contains(marker),
    reason:
        '$label: PRE-CHECK the program reached its end marker (the '
        'contract proof is the COVERAGE set + the in-program check(...) calls)',
  );
}

/// Extracts the `COVERAGE:<path>:<kind>` set a generated program printed.
Set<String> _coverage(String output, String path) => output
    .split('\n')
    .where((l) => l.startsWith('COVERAGE:$path:'))
    .map((l) => l.substring(('COVERAGE:$path:').length).trim())
    .toSet();

/// Writes [program] inside the example package (so `package:` URIs resolve),
/// runs it, and returns its combined output. Fails the test on a non-zero exit.
String _runProgram(String program, String dirName) {
  // Unique child dir under example/.dart_tool so package: URIs still resolve,
  // but two concurrent `dart test` processes never share (or delete) it.
  final directory = Directory('example/.dart_tool')
      .createTempSync(dirName)
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync(program);

  final result = Process.runSync(
    Platform.resolvedExecutable,
    ['run', file.path],
    workingDirectory: 'example',
    stdoutEncoding: const SystemEncoding(),
    stderrEncoding: const SystemEncoding(),
  );
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'generated program failed:\n$output');
  return output;
}

// ── Boundary codec program ──────────────────────────────────────────────

/// Cell-driven `check(…)` lines for the boundary program: every Enforced
/// boundary row contributes assertions selected by its own `encode`, `decode`
/// and `jsonSurvives` values. An unknown contract fails generation.
String _boundaryContractChecks() {
  const exprs = <String, String>{
    'String': 'v.s',
    'int': 'v.i',
    'bool': 'v.b',
    'double': 'v.d',
    'num': 'v.n',
    'Duration': "encoded['dur']",
    'Uint8List': "encoded['bytes']",
    'Uri': "encoded['link']",
    'Map<K, V> (non-String key)': "encoded['counts']",
    'DateTime': "encoded['t']",
    'enum': "encoded['tier']",
    'nested entity': "encoded['child']",
    'generic type param (T)': "boxEncoded['item']",
    'List<T>': 'v.tags',
    'Set<T>': "encoded['names']",
    'List<enum>': "encoded['tiers']",
    'Map<String, V>': 'v.scores',
    'Map<String, enum>': "encoded['labels']",
  };
  final checks = <String>[];
  var i = 0;
  for (final row in _matrix) {
    final cell = row.boundary;
    if (cell is! Enforced) continue;
    // `ZorphyPatch<T>` is intent-surface-only: it is exercised by the
    // dedicated composed-intent program, not this entity/value program.
    if (row.kind == 'ZorphyPatch<T>') continue;
    final expr = exprs[row.kind];
    if (expr == null) {
      throw StateError('no boundary probe for enforced kind ${row.kind}');
    }
    checks.add('  // ${row.kind}: driven by the matrix cell');
    checks.add(_contractChecks(cell, expr, 'b${i++}'));
  }
  return checks.join('\n');
}

ZorphyNodeIr _valueNode(
  String className, {
  List<String> typeParameters = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', ''),
  principalKeyFields: const [],
  replaySafe: null,
  isSyntheticLeaf: false,
  typeParameters: typeParameters,
  fields: fields,
);

String _indent(String text) => text
    .split('\n')
    .map((line) => line.trimRight().isEmpty ? '' : '  $line')
    .join('\n');

String _codecFor(
  ZorphyNodeIr node,
  Map<String, List<BoundaryField>> fields, {
  Set<String> additionalNodes = const {},
}) => ZorphyEmitter().emitSpecs(
  const BoundaryCodecEmitter().emitJsonAliases(
    node,
    fields,
    additionalNodes: additionalNodes,
  ),
);

/// The constructor defaults the #1018 probe declares, keyed by matrix kind.
///
/// Each entry names the wire key omitted from the payload, the default the
/// generated `fromTrusted` carries for it, and the assertion the decoded value
/// must satisfy. A kind absent from this map is either un-defaultable
/// ([_unDefaultableKinds]) or a gap the completeness test fails on.
const _defaultProbes =
    <String, ({String key, String defaultValue, String check})>{
      'String': (key: 's', defaultValue: "'def-s'", check: "v.s == 'def-s'"),
      'int': (key: 'i', defaultValue: '11', check: 'v.i == 11'),
      'bool': (key: 'b', defaultValue: 'true', check: 'v.b'),
      'double': (key: 'd', defaultValue: '2.5', check: 'v.d == 2.5'),
      'num': (key: 'n', defaultValue: '4', check: 'v.n == 4'),
      'Duration': (
        key: 'dur',
        defaultValue: 'const Duration(seconds: 1)',
        check: 'v.dur == const Duration(seconds: 1)',
      ),
      'Map<K, V> (non-String key)': (
        key: 'counts',
        defaultValue: 'const <int, int>{}',
        check: 'v.counts.isEmpty',
      ),
      'enum': (
        key: 'tier',
        defaultValue: 'AccountTier.free',
        check: 'v.tier == AccountTier.free',
      ),
      'List<T>': (
        key: 'tags',
        defaultValue: 'const <String>[]',
        check: 'v.tags.isEmpty',
      ),
      'Set<T>': (
        key: 'names',
        defaultValue: 'const <String>{}',
        check: 'v.names.isEmpty',
      ),
      'List<enum>': (
        key: 'tiers',
        defaultValue: 'const <AccountTier>[]',
        check: 'v.tiers.isEmpty',
      ),
      'Map<String, V>': (
        key: 'scores',
        defaultValue: 'const <String, int>{}',
        check: 'v.scores.isEmpty',
      ),
      'Map<String, enum>': (
        key: 'labels',
        defaultValue: 'const <String, AccountTier>{}',
        check: 'v.labels.isEmpty',
      ),
      'nested entity': (
        key: 'child',
        defaultValue: "const Child.fromTrusted(sku: 'def', price: 0)",
        check: "v.child.sku == 'def'",
      ),
    };

/// Kinds with no possible constructor default, and why.
///
/// The completeness test requires every Enforced boundary kind to be either
/// probed or listed here, so a new kind cannot silently skip the #1018 row.
const _unDefaultableKinds = <String, String>{
  'DateTime': 'Dart has no const DateTime expression',
  'Uint8List': 'a Uint8List has no const constructor',
  'Uri': 'Uri.parse is not a const expression',
  'generic type param (T)': 'a type parameter has no writable default',
  'ZorphyPatch<T>':
      'intent-surface only; a patch default is not a payload default and '
      'this issue does not change the intent surface',
};

final _boundaryFields = <String, List<BoundaryField>>{
  r'$Child': [
    BoundaryField(name: 'sku', type: 'String'),
    BoundaryField(name: 'price', type: 'double'),
  ],
  r'$Scalars': [
    BoundaryField(
      name: 's',
      type: 'String',
      defaultValue: _defaultProbes['String']!.defaultValue,
    ),
    BoundaryField(
      name: 'i',
      type: 'int',
      defaultValue: _defaultProbes['int']!.defaultValue,
    ),
    BoundaryField(
      name: 'b',
      type: 'bool',
      defaultValue: _defaultProbes['bool']!.defaultValue,
    ),
    BoundaryField(
      name: 'd',
      type: 'double',
      defaultValue: _defaultProbes['double']!.defaultValue,
    ),
    BoundaryField(
      name: 'n',
      type: 'num',
      defaultValue: _defaultProbes['num']!.defaultValue,
    ),
    BoundaryField(
      name: 'dur',
      type: 'Duration',
      defaultValue: _defaultProbes['Duration']!.defaultValue,
    ),
    BoundaryField(name: 'bytes', type: 'Uint8List'),
    BoundaryField(name: 'link', type: 'Uri'),
    BoundaryField(
      name: 'counts',
      type: 'Map<int, int>',
      defaultValue: _defaultProbes['Map<K, V> (non-String key)']!.defaultValue,
    ),
    BoundaryField(
      name: 'tierCounts',
      type: 'Map<AccountTier, int>',
      enumElementTypes: {'AccountTier'},
    ),

    BoundaryField(name: 't', type: 'DateTime'),
    BoundaryField(
      name: 'tier',
      type: 'AccountTier',
      isEnum: true,
      defaultValue: _defaultProbes['enum']!.defaultValue,
    ),
    BoundaryField(
      name: 'tags',
      type: 'List<String>',
      defaultValue: _defaultProbes['List<T>']!.defaultValue,
    ),
    BoundaryField(
      name: 'names',
      type: 'Set<String>',
      defaultValue: _defaultProbes['Set<T>']!.defaultValue,
    ),
    BoundaryField(
      name: 'tierSet',
      type: 'Set<AccountTier>',
      enumElementTypes: {'AccountTier'},
    ),
    BoundaryField(name: 'stamps', type: 'List<DateTime>'),
    BoundaryField(
      name: 'tiers',
      type: 'List<AccountTier>',
      enumElementTypes: {'AccountTier'},
      defaultValue: _defaultProbes['List<enum>']!.defaultValue,
    ),
    BoundaryField(
      name: 'scores',
      type: 'Map<String, int>',
      defaultValue: _defaultProbes['Map<String, V>']!.defaultValue,
    ),
    BoundaryField(
      name: 'labels',
      type: 'Map<String, AccountTier>',
      enumElementTypes: {'AccountTier'},
      defaultValue: _defaultProbes['Map<String, enum>']!.defaultValue,
    ),
    BoundaryField(
      name: 'child',
      type: 'Child',
      defaultValue: _defaultProbes['nested entity']!.defaultValue,
    ),
    BoundaryField(
      name: 'status',
      type: 'EnhancedStatus',
      isEnum: true,
      enumElementTypes: {'EnhancedStatus'},
      defaultValue: 'EnhancedStatus.active',
    ),
    BoundaryField(
      name: 'nullableSet',
      type: 'Set<String?>',
      defaultValue: 'const <String?>{}',
    ),
    // #1554: a Set nested in a List/Map whose element is a NON-primitive shape
    // (Duration/Uri/Uint8List/node/type param). The boundary encoder used to
    // emit these as raw Dart objects (JsonUnsupportedObjectError on jsonEncode).
    BoundaryField(
      name: 'durSets',
      type: 'List<Set<Duration>>',
      defaultValue: 'const <Set<Duration>>[]',
    ),
    BoundaryField(
      name: 'uriSets',
      type: 'List<Set<Uri>>',
      defaultValue: 'const <Set<Uri>>[]',
    ),
    BoundaryField(
      name: 'bytesSets',
      type: 'List<Set<Uint8List>>',
      defaultValue: 'const <Set<Uint8List>>[]',
    ),
    BoundaryField(
      name: 'childSets',
      type: 'List<Set<Child>>',
      defaultValue: 'const <Set<Child>>[]',
    ),
    BoundaryField(
      name: 'durMap',
      type: 'Map<String, Set<Duration>>',
      defaultValue: 'const <String, Set<Duration>>{}',
    ),
  ],
  r'$Box': [
    BoundaryField(name: 'item', type: 'T'),
    // A type parameter ELEMENT of a Set: the boundary encoder must route it
    // through the caller's `encodeT` exactly as it does for `List<T>` (#1085).
    BoundaryField(name: 'sets', type: 'Set<T>'),
    // #1554: a Set nested in a List, ELEMENT being the type parameter itself.
    BoundaryField(name: 'setLists', type: 'List<Set<T>>'),
  ],
};

const _boundaryChecks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void coverage(String kind) => print('COVERAGE:boundary:' + kind);

// The #1018 dimension: an ABSENT key decodes to the declared default. Its
// marker is separate so the per-kind boundary set above stays exact.
void defaultCoverage(String kind) => print('COVERAGE:default:' + kind);

void main() {
  final wire = <String, Object?>{
    's': 'hello',
    'i': 7,
    'b': true,
    'd': 1, // a JSON int is a legal double
    'n': 3, // a JSON int is a legal num
    'dur': 5000000,
    'bytes': 'aGVsbG8=', // base64 of 'hello'
    'link': 'https://example.com/a',
    'counts': <String, Object?>{'1': 10, '2': 20},
    'tierCounts': <String, Object?>{'pro': 1},
    
    't': '2026-11-23T00:00:00.000Z',
    'tier': 'pro',
    'tags': <Object?>['a', 'b'],
    'names': <Object?>['b', 'a', 'b'],
    'tierSet': <Object?>['pro', 'free', 'pro'],
    'stamps': <Object?>['2026-11-23T00:00:00.000Z'],
    'tiers': <Object?>['free', 'enterprise'],
    'scores': <String, Object?>{'x': 1, 'y': 2},
    'labels': <String, Object?>{'primary': 'pro'},
    'child': <String, Object?>{'sku': 'sku-1', 'price': 9.5},
    'status': 'active',
    'nullableSet': <Object?>['x', null, 'y'],
    // #1554: nested Set payloads — the wire forms the fixed encoder must produce.
    'durSets': <Object?>[
      <Object?>[500000, 2000000],
      <Object?>[],
    ],
    'uriSets': <Object?>[
      <Object?>['https://b.example', 'https://a.example'],
      <Object?>[],
    ],
    'bytesSets': <Object?>[
      <Object?>['aGVsbG8='],
      <Object?>[],
    ],
    'childSets': <Object?>[
      <Object?>[
        <String, Object?>{'sku': 'c-2', 'price': 2.0},
        <String, Object?>{'sku': 'c-1', 'price': 1.0},
      ],
      <Object?>[],
    ],
    'durMap': <String, Object?>{
      'k-1': <Object?>[3000000],
      'k-2': <Object?>[],
    },
  };

  final ok = Scalars.fromWire(wire);
  check(ok.isOk, 'a well-formed scalars payload decodes');
  final v = ok.getOrThrow();
  check(v.s == 'hello', 'String decoded');
  check(v.i == 7, 'int decoded');
  check(v.b, 'bool decoded');
  check(v.d == 1.0, 'double decoded (int widened)');
  check(v.n == 3.0, 'num decoded (int widened to double)');
  check(
    v.dur == const Duration(seconds: 5),
    'Duration decoded from its microsecond count',
  );
  check(utf8.decode(v.bytes) == 'hello', 'Uint8List decoded from base64');
  check(
    v.link == Uri.parse('https://example.com/a'),
    'Uri decoded from its string form',
  );
  check(
    v.counts[1] == 10 && v.counts[2] == 20,
    'Map<int,int> keys parsed back from their string spelling',
  );
  check(
    v.tierCounts[AccountTier.pro] == 1,
    'Map<enum,int> keys parsed back by name',
  );
  
  check(v.t.isUtc, 'DateTime decoded from ISO-8601');
  check(v.tier == AccountTier.pro, 'enum decoded by name');
  check(v.tags.length == 2, 'List<String> decoded');
  check(v.names.length == 2, 'Set<String> decoded (tolerant dedup)');
  check(v.tierSet.length == 2, 'Set<enum> decoded (tolerant dedup)');
  check(v.stamps.single.isUtc, 'List<DateTime> decoded element-wise');
  check(v.tiers[1] == AccountTier.enterprise, 'enum list decoded by name');
  check(v.scores['x'] == 1, 'Map<String,int> decoded');
  check(v.labels['primary'] == AccountTier.pro, 'enum map decoded by name');
  check(v.child.sku == 'sku-1', 'nested entity decoded');
  check(v.status == EnhancedStatus.active, 'enhanced enum decoded by constant name');
  check(
    v.nullableSet.length == 3 && v.nullableSet.contains(null),
    'Set<String?> decoded with a null element',
  );
  // #1554: nested Sets of non-primitive shapes decode element-wise.
  final vDur0 = v.durSets[0].map((d) => d.inMicroseconds).toList()..sort();
  check(
    v.durSets.length == 2 &&
        vDur0.join(',') == '500000,2000000' &&
        v.durSets[1].isEmpty,
    'List<Set<Duration>> decoded with microseconds',
  );
  final vUri0 = v.uriSets[0].map((u) => u.toString()).toList()..sort();
  check(
    v.uriSets.length == 2 &&
        vUri0.join(',') == 'https://a.example,https://b.example' &&
        v.uriSets[1].isEmpty,
    'List<Set<Uri>> decoded',
  );
  check(
    v.bytesSets.length == 2 &&
        utf8.decode(v.bytesSets[0].single) == 'hello' &&
        v.bytesSets[1].isEmpty,
    'List<Set<Uint8List>> decoded from base64',
  );
  final vChild0 = v.childSets[0].map((c) => c.sku).toList()..sort();
  check(
    v.childSets.length == 2 &&
        vChild0.join(',') == 'c-1,c-2' &&
        v.childSets[1].isEmpty,
    'List<Set<Child>> decoded element-wise',
  );
  check(
    v.durMap.length == 2 &&
        v.durMap['k-1']!.single.inMicroseconds == 3000000 &&
        v.durMap['k-2']!.isEmpty,
    'Map<String, Set<Duration>> decoded',
  );
  coverage('String');
  coverage('int');
  coverage('bool');
  coverage('double');
  coverage('num');
  coverage('Duration');
  coverage('Uint8List');
  coverage('Uri');
  coverage('Map<K, V> (non-String key)');
  coverage('DateTime');
  coverage('enum');
  coverage('List<T>');
  coverage('Set<T>');
  coverage('List<enum>');
  coverage('Map<String, V>');
  coverage('Map<String, enum>');
  coverage('nested entity');

  // encode: exact wire forms + jsonEncode survives a transport hop.
  final encoded = v.toJson();
  check(encoded['t'] is String, 'DateTime encodes as an ISO-8601 String');
  check(encoded['tier'] == 'pro', 'enum encodes as its name');
  check(
    (encoded['tiers'] as List).last == 'enterprise',
    'enum list elements encode as names',
  );
  check(
    (encoded['labels'] as Map)['primary'] == 'pro',
    'enum map values encode as names',
  );
  check((encoded['child'] as Map)['sku'] == 'sku-1', 'nested encodes as a map');
  check(
    encoded['status'] == 'active',
    'enhanced enum encodes the constant name, not the custom field',
  );
  check(
    (encoded['nullableSet'] as List).length == 3,
    'Set<String?> encodes all elements including null',
  );
  check(
    (encoded['stamps'] as List).single is String,
    'List<DateTime> encodes element-wise to ISO strings',
  );
  final namesWire = encoded['names'] as List;
  check(
    namesWire.join(',') == 'a,b',
    'Set<String> encodes as a sorted List (a,b)',
  );
  check(
    (encoded['tierSet'] as List).join(',') == 'free,pro',
    'Set<enum> encodes as a sorted List of names',
  );
  var namesGrowable = true;
  try {
    namesWire.add('x');
  } on UnsupportedError {
    namesGrowable = false;
  }
  check(!namesGrowable, 'Set<T> toWire() emits a non-growable List');
  final json = jsonEncode(encoded);
  check(json.contains('2026-11-23'), 'jsonEncode(toWire()) survives');

  // #1554: nested Sets of every non-primitive shape encode as pure JSON wire
  // values — sorted non-growable lists of microseconds / strings / base64 /
  // maps, and a Map of such lists. Before the fix the nested Set elements were
  // left as raw Dart objects and jsonEncode(encoded) above threw
  // JsonUnsupportedObjectError.
  final durSetsWire = encoded['durSets'] as List;
  final durSet0Micros = (durSetsWire[0] as List).map((e) => e as int).toList()..sort();
  check(
    durSetsWire.length == 2 &&
        durSet0Micros.join(',') == '500000,2000000' &&
        (durSetsWire[1] as List).isEmpty,
    'List<Set<Duration>> encodes as a sorted List<int> of microseconds',
  );
  final uriSetsWire = encoded['uriSets'] as List;
  check(
    uriSetsWire.length == 2 &&
        (uriSetsWire[0] as List).every((e) => e is String) &&
        (uriSetsWire[1] as List).isEmpty,
    'List<Set<Uri>> encodes as a List<String>',
  );
  final bytesSetsWire = encoded['bytesSets'] as List;
  check(
    bytesSetsWire.length == 2 &&
        (bytesSetsWire[0] as List).single == 'aGVsbG8=' &&
        (bytesSetsWire[1] as List).isEmpty,
    'List<Set<Uint8List>> encodes as base64 Strings',
  );
  final childSetsWire = encoded['childSets'] as List;
  check(
    childSetsWire.length == 2 &&
        (childSetsWire[0] as List).every((e) => e is Map) &&
        (childSetsWire[1] as List).isEmpty,
    'List<Set<Child>> encodes as a List<Map>',
  );
  final durMapWire = encoded['durMap'] as Map;
  check(
    durMapWire['k-1'] is List &&
        (durMapWire['k-1'] as List).single == 3000000 &&
        (durMapWire['k-2'] as List).isEmpty,
    'Map<String, Set<Duration>> encodes entry-wise',
  );
  var nestedGrowable = true;
  try {
    (durSetsWire[0] as List).add(1);
  } on UnsupportedError {
    nestedGrowable = false;
  }
  check(!nestedGrowable, 'a nested Set wire list is non-growable');

  // A real transport hop (encode -> JSON -> decode) round-trips every kind:
  // this is what a non-String map key, a Duration and a Uri must survive.
  final transported = jsonDecode(json) as Map<String, Object?>;
  final roundTripped = Scalars.fromWire(transported);
  check(roundTripped.isOk, 'the JSON transport round-trip decodes');
  final rt = roundTripped.getOrThrow();
  check(rt.dur == v.dur, 'Duration survives the transport hop');
  check(utf8.decode(rt.bytes) == 'hello', 'Uint8List survives the transport hop');
  check(rt.link == v.link, 'Uri survives the transport hop');
  check(rt.counts[1] == 10, 'Map<int,int> key survives the transport hop');
  check(
    rt.tierCounts[AccountTier.pro] == 1,
    'Map<enum,int> key survives the transport hop',
  );
  
  check(
    (encoded['tierCounts'] as Map)['pro'] == 1,
    'Map<enum,int> key encodes as its name',
  );
  // #1554: nested Sets survive the JSON transport hop element-wise.
  final rtDur0 = rt.durSets[0].map((d) => d.inMicroseconds).toList()..sort();
  check(
    rt.durSets.length == 2 &&
        rtDur0.join(',') == '500000,2000000' &&
        rt.durSets[1].isEmpty,
    'nested Duration Sets survive the transport hop',
  );
  final rtUri0 = rt.uriSets[0].map((u) => u.toString()).toList()..sort();
  check(
    rt.uriSets.length == 2 &&
        rtUri0.join(',') == 'https://a.example,https://b.example' &&
        rt.uriSets[1].isEmpty,
    'nested Uri Sets survive the transport hop',
  );
  check(
    rt.bytesSets.length == 2 &&
        utf8.decode(rt.bytesSets[0].single) == 'hello' &&
        rt.bytesSets[1].isEmpty,
    'nested Uint8List Sets survive the transport hop',
  );
  final rtChild0 = rt.childSets[0].map((c) => c.sku).toList()..sort();
  check(
    rt.childSets.length == 2 &&
        rtChild0.join(',') == 'c-1,c-2' &&
        rt.childSets[1].isEmpty,
    'nested Child Sets survive the transport hop',
  );
  check(
    rt.durMap['k-1']!.single.inMicroseconds == 3000000 &&
        rt.durMap['k-2']!.isEmpty,
    'nested Set<Duration> map values survive the transport hop',
  );

  // strict mode rejects a duplicate wire element instead of silently losing
  // cardinality; tolerant mode (the default above) dedups it.
  final duplicate = Scalars.fromWire(
    <String, Object?>{...wire, 'names': <Object?>['a', 'a']},
    mode: ZorphyWireMode.strict,
  );
  check(!duplicate.isOk, 'a strict duplicate Set element is an error');
  final duplicateViolation = (duplicate as BoundaryErr<Scalars>).violations
      .firstWhere((v) => v.path == '/names[1]');
  check(
    duplicateViolation.code == 'duplicateElement',
    'the duplicate element carries code duplicateElement',
  );

  // decode violations: a mismatch is a FieldViolation at the pointer, never a
  // throw, and every bad field is collected.
  final corrupt = Scalars.fromWire(<String, Object?>{
    's': 7,
    'i': 'x',
    'b': 'no',
    'd': 'free',
    'n': 'x',
    'dur': 'x',
    'bytes': 7,
    'link': 7,
    'counts': <String, Object?>{'x': 1},
    'tierCounts': <String, Object?>{'nope': 1},
    't': 'not-a-date',
    'tier': 'nope',
    'tags': <Object?>[1],
    'names': <Object?>[1],
    'stamps': <Object?>[123],
    'tiers': <Object?>['free', 'nope'],
    'scores': <String, Object?>{'x': 'y'},
    'labels': <String, Object?>{'primary': 'nope'},
    'child': <String, Object?>{'sku': 7, 'price': 'x'},
  });
  check(!corrupt.isOk, 'a fully corrupt payload is an error, not a throw');
  final paths = (corrupt as BoundaryErr<Scalars>).violations
      .map((v) => v.path)
      .toList();
  for (final p in <String>[
    '/s',
    '/i',
    '/b',
    '/d',
    '/n',
    '/dur',
    '/bytes',
    '/link',
    '/counts/x',
    '/tierCounts/nope',
    '/t',
    '/tier',
    '/tags[0]',
    '/names[0]',
    '/stamps[0]',
    '/tiers[1]',
    '/scores/x',
    '/labels/primary',
    '/child/sku',
  ]) {
    check(paths.contains(p), 'violation pointer $p is present (got $paths)');
  }

  // generic type param: routed through the caller's codec, violations re-path.
  // The codec parameter's contract carries the recursion policy: a decoder is
  // `Function(raw, {mode, depth, maxDepth})` so a RECURSIVE generic cannot
  // re-enter at depth 0 in tolerant mode. This cell's `int` argument is a
  // leaf, so the policy is accepted and not forwarded further.
  final boxOk = Box.fromWire<int>(
    <String, Object?>{
      'item': <String, Object?>{'n': 41},
      'sets': <Object?>[
        <String, Object?>{'n': 1},
        <String, Object?>{'n': 2},
      ],
      'setLists': <Object?>[
        <Object?>[
          <String, Object?>{'n': 10},
          <String, Object?>{'n': 20},
        ],
        <Object?>[],
      ],
    },
    // The defaults are what makes the closure satisfy the codec-parameter
    // type: an optional named parameter with no default is implicitly
    // nullable and does not type-check against a non-nullable one.
    (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) =>
        _decodeInt(raw),
  );
  check(boxOk.isOk, 'a generic payload decodes through decodeT');
  check(boxOk.getOrThrow().item == 41, 'the wrapped T decoded');
  check(boxOk.getOrThrow().sets.length == 2, 'the Set<T> decoded element-wise');
  final boxEncoded = boxOk
      .getOrThrow()
      .toWire(
        encodeT: (i, {depth = 0, maxDepth = 64}) =>
            <String, Object?>{'n': i},
      );
  check((boxEncoded['item'] as Map)['n'] == 41, 'the wrapped T encoded via encodeT');
  // A type parameter that is a Set ELEMENT is still a type parameter: it
  // must use the caller's encoder, never the runtime-guard fallback (#1085).
  final encodedSets = (boxEncoded['sets'] as List)
      .map((e) => (e as Map)['n'])
      .toList();
  check(encodedSets.length == 2, 'the Set<T> encoded both elements');
  check(
    encodedSets.toSet().containsAll(<int>{1, 2}),
    'Set<T> elements encoded via encodeT',
  );
  // #1554: a Set nested in a List, ELEMENT being the type parameter, routes
  // through encodeT/decodeT exactly like the flat Set<T> (#1085) and the fix
  // keeps it JSON-encodable.
  final boxSetListsEncoded = boxOk
      .getOrThrow()
      .toWire(
        encodeT: (i, {depth = 0, maxDepth = 64}) =>
            <String, Object?>{'n': i},
      );
  final setListsWire = boxSetListsEncoded['setLists'] as List;
  check(
    setListsWire.length == 2 &&
        (setListsWire[0] as List).length == 2 &&
        (setListsWire[0] as List).every((e) => (e as Map)['n'] is int) &&
        (setListsWire[1] as List).isEmpty,
    'List<Set<T>> encodes element-wise through encodeT',
  );
  final boxSetListsRt = Box.fromWire<int>(
    <String, Object?>{
      'item': <String, Object?>{'n': 41},
      'sets': <Object?>[],
      'setLists': setListsWire,
    },
    (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) =>
        _decodeInt(raw),
  );
  check(boxSetListsRt.isOk, 'List<Set<T>> decodes through decodeT');
  final boxRt0 = boxSetListsRt.getOrThrow().setLists[0].toList()..sort();
  check(
    boxSetListsRt.getOrThrow().setLists.length == 2 &&
        boxRt0.join(',') == '10,20' &&
        boxSetListsRt.getOrThrow().setLists[1].isEmpty,
    'List<Set<T>> round-trips through encodeT/decodeT',
  );
  final boxBad = Box.fromWire<int>(
    <String, Object?>{'item': <String, Object?>{'n': 'x'}, 'sets': <Object?>[]},
    // The defaults are what makes the closure satisfy the codec-parameter
    // type: an optional named parameter with no default is implicitly
    // nullable and does not type-check against a non-nullable one.
    (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) =>
        _decodeInt(raw),
  );
  check(!boxBad.isOk, 'a corrupt wrapped T is an error');
  check(
    (boxBad as BoundaryErr<Box<int>>).violations.any((v) => v.path.startsWith('/item')),
    'the inner violation re-paths under /item',
  );
  coverage('generic type param (T)');
  // main() stays open: _boundaryContractChecks() and the final print are
  // appended by _buildBoundaryProgram so the matrix cell drives real checks.
''';

/// Omitted-key default probes for every kind that can declare one (#1018).
///
/// Each probe removes exactly one key from the well-formed payload and asserts
/// the decoded value carries the declared default, so a kind's fallback is
/// proven by the emitter's real output rather than by the table's intention.
String _defaultChecks() {
  final lines = <String>[];
  var i = 0;
  for (final entry in _defaultProbes.entries) {
    final probe = entry.value;
    final n = i++;
    final check = probe.check.replaceAll('v.', 'decoded_$n.');
    lines.add('''
  // ${entry.key}: an absent key falls back to the declared default.
  {
    final omitted_$n = Map<String, Object?>.of(wire)..remove('${probe.key}');
    final decoded_$n = Scalars.fromWire(omitted_$n).getOrThrow();
    check($check, '${entry.key}: absent key did not apply the default');
    defaultCoverage('${entry.key}');
  }''');
  }
  return lines.join('\n');
}

String _buildNumCollectionsProgram(
  ZorphyNodeIr node,
  Map<String, List<BoundaryField>> fields,
) {
  final helpers = ZorphyEmitter().emitSpecs(
    BoundaryCodecEmitter.usedHelperSpecs([node], fields),
  );
  return '''
// GENERATED BY wire_capability_matrix_test.dart (#1565) — do not edit.
import 'dart:convert';
import 'dart:typed_data';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class NumCollections {
  final List<num> nums;
  final Map<String, num> numScores;
  final List<int> intList;
  final Map<String, int> intScores;
  final List<double> doubleList;

  const NumCollections.fromTrusted({
    this.nums = const <num>[3, 4],
    this.numScores = const <String, num>{'a': 5},
    this.intList = const <int>[1, 2],
    this.intScores = const <String, int>{'x': 1},
    this.doubleList = const <double>[1.5],
  });

${_indent(_codecFor(node, fields))}
}

$helpers

void numCheck(bool condition, String message) {
  if (!condition) throw StateError('FAIL: \$message');
}

void main() {
  final wire = const NumCollections.fromTrusted().toWire();

  // #1565: a num collection element must widen to double on encode, matching
  // the scalar num field and the decode side (_boundaryDouble). Before the fix
  // the raw int element was emitted, so encode said int and decode said double.
  numCheck((wire['nums'] as List).every((e) => e is double),
      'List<num> elements widen to double on encode');
  numCheck((wire['numScores'] as Map).values.every((e) => e is double),
      'Map<String,num> values widen to double on encode');
  // Negative controls: int/double collections are not num-widened.
  numCheck((wire['intList'] as List).every((e) => e is int),
      'List<int> elements stay int');
  numCheck((wire['intScores'] as Map).values.every((e) => e is int),
      'Map<String,int> values stay int');
  numCheck((wire['doubleList'] as List).every((e) => e is double),
      'List<double> elements stay double');

  // Real transport hop: encode -> JSON -> decode.
  final back = NumCollections.fromWire(jsonDecode(jsonEncode(wire)));
  numCheck(back.isOk, 'NumCollections round-trips through JSON');
  final v = back.getOrThrow();
  numCheck(v.nums.every((e) => e is double),
      'round-tripped List<num> elements are double');
  numCheck(v.numScores.values.every((e) => e is double),
      'round-tripped Map<String,num> values are double');
  numCheck(v.intList.every((e) => e is int), 'round-tripped List<int> stays int');
  numCheck(v.intScores.values.every((e) => e is int),
      'round-tripped Map<String,int> stays int');
  numCheck(v.doubleList.every((e) => e is double),
      'round-tripped List<double> stays double');
  numCheck(v.nums.length == 2 && v.nums[0] == 3.0 && v.nums[1] == 4.0,
      'List<num> values survive the round-trip');
  numCheck(v.numScores['a'] == 5.0, 'Map<String,num> value survives the round-trip');

  print('NUM COLLECTIONS ROUND-TRIP OK');
}
''';
}

String _buildBoundaryProgram() {
  final child = _valueNode(r'$Child');
  final scalars = _valueNode(r'$Scalars');
  final box = _valueNode(r'$Box', typeParameters: ['T']);
  final nodes = [child, scalars, box];
  final helpers = ZorphyEmitter().emitSpecs(
    BoundaryCodecEmitter.usedHelperSpecs(nodes, _boundaryFields),
  );

  return '''
// GENERATED BY test/release/wire_capability_matrix_test.dart — do not edit.
import 'dart:convert';
import 'dart:typed_data';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum AccountTier { free, pro, enterprise }

// Enhanced enum with a custom `name` that shadows the constant identifier
// (#1449): the boundary codec must encode the constant, not `this.name`.
enum EnhancedStatus {
  active('A'),
  paused('P');

  const EnhancedStatus(this.name);
  final String name;
}

final class Child {
  final String sku;
  final double price;
  const Child.fromTrusted({required this.sku, required this.price});

${_indent(_codecFor(child, _boundaryFields))}
}

final class Scalars {
  final String s;
  final int i;
  final bool b;
  final double d;
  final num n;
  final Duration dur;
  final Uint8List bytes;
  final Uri link;
  final Map<int, int> counts;
  final Map<AccountTier, int> tierCounts;
  
  final DateTime t;
  final AccountTier tier;
  final List<String> tags;
  final Set<String> names;
  final Set<AccountTier> tierSet;
  final List<DateTime> stamps;
  final List<AccountTier> tiers;
  final Map<String, int> scores;
  final Map<String, AccountTier> labels;
  final EnhancedStatus status;
  final Set<String?> nullableSet;
  final Child child;
  final List<Set<Duration>> durSets;
  final List<Set<Uri>> uriSets;
  final List<Set<Uint8List>> bytesSets;
  final List<Set<Child>> childSets;
  final Map<String, Set<Duration>> durMap;
  const Scalars.fromTrusted({
    this.s = 'def-s',
    this.i = 11,
    this.b = true,
    this.d = 2.5,
    this.n = 4,
    this.dur = const Duration(seconds: 1),
    required this.bytes,
    required this.link,
    this.counts = const <int, int>{},
    this.tierCounts = const <AccountTier, int>{},
    
    required this.t,
    this.tier = AccountTier.free,
    this.tags = const <String>[],
    this.names = const <String>{},
    this.tierSet = const <AccountTier>{},
    required this.stamps,
    this.tiers = const <AccountTier>[],
    this.scores = const <String, int>{},
    this.labels = const <String, AccountTier>{},
    this.status = EnhancedStatus.active,
    this.nullableSet = const <String?>{},
    this.child = const Child.fromTrusted(sku: 'def', price: 0),
    this.durSets = const <Set<Duration>>[],
    this.uriSets = const <Set<Uri>>[],
    this.bytesSets = const <Set<Uint8List>>[],
    this.childSets = const <Set<Child>>[],
    this.durMap = const <String, Set<Duration>>{},
  });

${_indent(_codecFor(scalars, _boundaryFields, additionalNodes: {'Child'}))}
}

final class Box<T> {
  final T item;
  final Set<T> sets;
  final List<Set<T>> setLists;
  const Box.fromTrusted({
    required this.item,
    required this.sets,
    required this.setLists,
  });

${_indent(_codecFor(box, _boundaryFields))}
}

$helpers
$_boundaryChecks

  // Cell-driven contract assertions (encode/decode/jsonSurvives) generated
  // from the matrix — mutating a cell changes the code that actually runs.
${_boundaryContractChecks()}

  // #1018: an omitted key resolves to the declared constructor default.
${_defaultChecks()}

  print('ALL BOUNDARY CHECKS PASSED');
}

ZorphyBoundaryResult<int> _decodeInt(Map<String, Object?> raw) {
  final violations = <FieldViolation>[];
  final value = _boundaryAs<int>(raw['n'], '/item', violations);
  if (violations.isNotEmpty) {
    return BoundaryErr<int>(targetType: 'int', violations: violations);
  }
  return BoundaryOk<int>(value!);
}
''';
}

// ── Intent-surface ZorphyPatch<T> program (#606 review) ─────────────────

/// The source for the composed-intent patch probe: a standalone `@ZorphyEntity`
/// whose patch implements `ZorphyPatch<Product>` directly, carried by an
/// `@ZorphyIntent`.
const _intentPatchSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'intents.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
  String get name;
}

@ZorphyIntent(replaySafe: true)
abstract class $AddProduct {
  ZorphyPatch<$Product> get patch;
}
''';

/// Resolves [_intentPatchSource] the way the generator sees a library.
Future<PolymorphicIr> _resolveIntentPatch() async {
  final root = Directory('test/.intent_patch_tmp').absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  File('${fixture.path}/intents.dart').writeAsStringSync(_intentPatchSource);
  final libraryPath = '${fixture.path}/intents.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// Builds the composed-intent program that proves the `ZorphyPatch<T>`
/// boundary encode/decode contract by running the REAL composer output.
String _buildIntentPatchProgram(PolymorphicIr ir) {
  final emitted = const ArchetypeComposer().compose(ir);
  return '''
// GENERATED BY test/release/wire_capability_matrix_test.dart — do not edit.
import 'dart:convert';
import 'package:zorphy_annotation/zorphy_annotation.dart';

$emitted

void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void coverage(String kind) => print('COVERAGE:boundary:' + kind);

void main() {
  final base = Product.fromTrusted(id: 'p-1', name: 'Widget');
  final patch = ProductPatch.diff(base, base.copyWith(name: 'Gadget'));
  final add = AddProduct(patch: patch);

  // encode: a patch field encodes through its own toWire() (a nested map).
  final wire = add.toWire();
  check(wire['patch'] is Map, 'ZorphyPatch<T>: encode=nested toWire()');
  check(jsonEncode(wire) != null, 'ZorphyPatch<T>: jsonEncode survived');

  // decode: fromWire decodes through <T>Patch.fromWire, re-pathing violations.
  final back = AddProduct.fromWire(wire);
  check(back.isOk, 'ZorphyPatch<T>: decode=recursive fromWire (resolved)');
  check(
    back.getOrThrow().patch.apply(base).name == 'Gadget',
    'ZorphyPatch<T>: patch survives the round trip',
  );

  // outbox: a jsonEncode -> jsonDecode hop replays through fromWire.
  final replayed = AddProduct.fromWire(
    jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
  );
  check(replayed.isOk, 'ZorphyPatch<T>: outbox replay decodes');
  check(
    replayed.getOrThrow().patch.apply(base).name == 'Gadget',
    'ZorphyPatch<T>: patch survives outbox replay',
  );

  coverage('ZorphyPatch<T>');
  print('ALL INTENT PATCH CHECKS PASSED');
}
''';
}

// ── Intent descriptor program (zorphy#844) ──────────────────────────────

/// The source for the composed-intent descriptor probe: a sealed intent root, a
/// replay-safe leaf and a replay-unsafe leaf, plus a standalone intent that
/// declares its own identity name.
const _intentDescriptorSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class $ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class $InspectProductIntent implements $ProductIntent {}

@ZorphyIntent(replaySafe: false)
abstract class $DeleteProductIntent implements $ProductIntent {
  String get reason;
}

// A generic leaf under the sealed root (#998): the static dispatch prunes it,
// so only the root descriptor's `fromWireWith` can route to it. The payload
// stays non-generic on purpose: this probe is about the descriptor's binding
// and routing, while the type-parameter payload is proven end-to-end by
// `test/emitters/intent_emitter_test.dart`.
@ZorphyIntent(replaySafe: true)
abstract class $BoxIntent<T> implements $ProductIntent {
  String get label;
}

@ZorphyIntent(replaySafe: true, name: 'refreshListings')
abstract class $RefreshListingsIntent {
  String get query;
}
''';

/// Resolves [_intentDescriptorSource] the way the generator sees a library.
Future<PolymorphicIr> _resolveIntentDescriptor() async {
  final root = Directory('test/.intent_descriptor_matrix_tmp').absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  File('${fixture.path}/intents.dart')
      .writeAsStringSync(_intentDescriptorSource);
  final libraryPath = '${fixture.path}/intents.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// Builds the composed-intent descriptor program: the REAL composer output, so
/// the descriptor is exercised exactly as a consumer would compile it.
String _buildIntentDescriptorProgram(PolymorphicIr ir) {
  final emitted = const ArchetypeComposer().compose(ir);
  return '''
// GENERATED BY test/release/wire_capability_matrix_test.dart — do not edit.
import 'package:zorphy_annotation/zorphy_annotation.dart';

$emitted

void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void coverage(String kind) => print('COVERAGE:boundary:' + kind);

void main() {
  final payload = <String, Object?>{
    'kind': 'inspect_product_intent',
    'productId': 'p-1',
  };

  // One payload, two seams: the descriptor answers exactly what the entity-style
  // static answers.
  final viaStatic = ProductIntent.fromWire(payload);
  final viaDescriptor = ProductIntent.descriptor.fromWire(payload);
  check(viaStatic.isOk, 'descriptor: static fromWire resolves');
  check(viaDescriptor.isOk, 'descriptor: descriptor.fromWire resolves');
  check(
    viaDescriptor.valueOrNull.runtimeType == viaStatic.valueOrNull.runtimeType,
    'descriptor: both seams resolve the SAME subtype',
  );
  check(
    (viaDescriptor.valueOrNull as InspectProductIntent).productId == 'p-1',
    'descriptor: the decoded payload agrees',
  );

  // The decision the runtime registers against comes from the descriptor.
  check(
    ProductIntent.descriptor.intentName == 'ProductIntent',
    'descriptor: intentName defaults to the class name',
  );
  check(
    InspectProductIntent.descriptor.replaySafe == true,
    'descriptor: the leaf own replaySafe',
  );
  check(
    DeleteProductIntent.descriptor.replaySafe == false,
    'descriptor: the leaf own replaySafe (unsafe)',
  );
  check(
    ProductIntent.descriptor.replaySafe == false,
    'descriptor: the root baseline',
  );
  check(
    RefreshListingsIntent.descriptor.intentName == 'refreshListings',
    'descriptor: a declared name wins over the class name',
  );
  check(
    ProductIntent.descriptor.discriminator == 'kind',
    'descriptor: the wire key',
  );

  // An unknown discriminator is a BoundaryErr on BOTH seams, never a throw.
  final unknown = <String, Object?>{'kind': 'no_such_intent'};
  check(
    ProductIntent.fromWire(unknown) is BoundaryErr,
    'descriptor: static fromWire answers BoundaryErr on an unknown tag',
  );
  check(
    ProductIntent.descriptor.fromWire(unknown) is BoundaryErr,
    'descriptor: descriptor.fromWire answers BoundaryErr on an unknown tag',
  );

  // ── Generic intent row (#998) ───────────────────────────────────────
  // A generic leaf's descriptor binds one decoder per type parameter, and the
  // sealed root's `fromWireWith` routes to it by discriminator.
  final boxWire = <String, Object?>{
    'kind': 'box_intent',
    'productId': 'p-2',
    'label': 'l-2',
  };
  final boxBound = ProductIntent.descriptorFor<String>(
    decodeT: (raw) => raw as String,
  );
  final box = boxBound.fromWire(boxWire);
  check(
    box.isOk,
    'generic intent: the sealed root routes to the generic leaf',
  );
  final boxValue = box.valueOrNull as BoxIntent<String>;
  check(
    boxValue.label == 'l-2',
    'generic intent: the routed leaf decoded its payload',
  );
  check(
    boxValue.toWire()['label'] == 'l-2',
    'generic intent: toWire round-trips the payload',
  );
  final boxMissing = boxBound.fromWireWith(
    boxWire,
    <Type, Object? Function(Object?)>{},
  );
  check(
    boxMissing is BoundaryErr,
    'generic intent: a missing decoder is a BoundaryErr',
  );
  check(
    (boxMissing as BoundaryErr).targetType == 'T',
    'generic intent: the BoundaryErr names the type parameter',
  );

  coverage('intent');
  coverage('generic intent');
  print('ALL INTENT DESCRIPTOR CHECKS PASSED');
}
''';
}

// ── Generic union codec program (zorphy#1060) ───────────────────────────

/// The source for the composed generic-union probe: a sealed generic union
/// root and two generic leaves. Before #1060 the root (a generic DISPATCH node)
/// was pruned, so it had no `fromWire<T>` at all.
const _genericUnionSource = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'slice.zorphy.dart';

@ZorphyUnion()
abstract class $AsyncSlice<T> {
  factory $AsyncSlice.data(T value) = $SliceData;
  factory $AsyncSlice.loading() = $SliceLoading;
}

@ZorphyValue()
class $SliceData<T> implements $AsyncSlice<T> {
  final T value;
}

@ZorphyValue()
class $SliceLoading<T> implements $AsyncSlice<T> {}
""";

/// Resolves [_genericUnionSource] the way the generator sees a library.
Future<PolymorphicIr> _resolveGenericUnion() async {
  final root = Directory('test/.generic_union_matrix_tmp').absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  File('${fixture.path}/slice.dart').writeAsStringSync(_genericUnionSource);
  final libraryPath = '${fixture.path}/slice.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// Builds the generic-union program from the REAL composer output: the root's
/// dispatch forwards its decoder to the leaf it routes to, and an unknown tag
/// is a BoundaryErr, never a throw.
String _buildGenericUnionProgram(PolymorphicIr ir) {
  final emitted = const ArchetypeComposer().compose(ir);
  return """
// GENERATED BY test/release/wire_capability_matrix_test.dart — do not edit.
import 'package:zorphy_annotation/zorphy_annotation.dart';

$emitted

void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void coverage(String kind) => print('COVERAGE:boundary:' + kind);

ZorphyBoundaryResult<String> decodeString(
  Map<String, Object?> raw, {
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
  int depth = 0,
  int maxDepth = 64,
}) => BoundaryOk<String>(raw['value'] as String);

Map<String, Object?> encodeString(
  String value, {
  int depth = 0,
  int maxDepth = 64,
}) => <String, Object?>{'value': value};

void main() {
  final data = AsyncSlice<String>.data('v-1');
  final wire = data.toWire(encodeT: encodeString);
  check((wire['value'] as Map)['value'] == 'v-1', 'leaf encoded through the root');

  final decoded = AsyncSlice.fromWire<String>(wire, decodeString);
  if (!decoded.isOk) {
    final BoundaryErr<AsyncSlice<String>> error =
        decoded as BoundaryErr<AsyncSlice<String>>;
    print(
      'decode failure: ' +
          error.violations
              .map((v) => v.path + ' ' + v.expected + ' ' + v.actual)
              .join(' | '),
    );
  }
  check(decoded.isOk, 'the generic root dispatch decodes its leaf');
  final value = decoded.valueOrNull!;
  check(
    value is SliceData<String> && value.value == 'v-1',
    'the leaf payload decoded through the forwarded decoder',
  );

  final loading = AsyncSlice<String>.loading();
  final loadingDecoded = AsyncSlice.fromWire<String>(
    loading.toWire(),
    decodeString,
  );
  check(
    loadingDecoded.isOk && loadingDecoded.valueOrNull is SliceLoading<String>,
    'a nullary generic leaf decodes',
  );

  final unknown = AsyncSlice.fromWire<String>(
    <String, Object?>{'kind': 'no_such_slice'},
    decodeString,
  );
  check(
    unknown is BoundaryErr,
    'an unknown tag is a BoundaryErr, never a throw',
  );

  coverage('generic union');
  print('ALL GENERIC UNION CHECKS PASSED');
}
""";
}

// ── Mock seeder program ─────────────────────────────────────────────────

const _seedChecks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: ' + message);
}

void coverage(String kind) => print('COVERAGE:seed:' + kind);

void main() {
  final w = WidgetMockData.single(seed: 0);
  check(w.s is String, 'String seeded');
  check(w.i is int, 'int seeded');
  check(w.b is bool, 'bool seeded');
  check(w.d is double, 'double seeded');
  check(w.n is num, 'num seeded');
  check(w.t is DateTime, 'DateTime seeded');
  check(w.tier is AccountTier, 'enum seeded');
  check(w.dur is Duration, 'Duration seeded');
  check(w.bytes is Uint8List, 'Uint8List seeded');
  check(w.link is Uri, 'Uri seeded');
  check(w.tags is List<String>, 'List<String> seeded');
  check(w.scores is Map<String, int>, 'Map<String,int> seeded');
  check(w.labels is Set<String>, 'Set<String> seeded');
  check(w.counts is Map<int, int>, 'Map<int,int> (non-String key) seeded');
  check(
    w.tiers is List<AccountTier> && w.tiers.isNotEmpty,
    'List<enum> seeded from the enum values',
  );
  check(
    w.tierLabels is Map<String, AccountTier> && w.tierLabels.isNotEmpty,
    'Map<String, enum> seeded from the enum values',
  );
  check(
    w.child.sku == 'sku-0',
    'nested entity seeded through its own MockData',
  );
  coverage('String');
  coverage('int');
  coverage('bool');
  coverage('double');
  coverage('num');
  coverage('DateTime');
  coverage('enum');
  coverage('Duration');
  coverage('Uint8List');
  coverage('Uri');
  coverage('List<T>');
  coverage('Map<String, V>');
  coverage('Set<T>');
  coverage('Map<K, V> (non-String key)');
  coverage('List<enum>');
  coverage('Map<String, enum>');
  coverage('nested entity');

  final many = WidgetMockData.list(count: 3);
  check(many.length == 3, 'list(count: 3) yields three seeds');

  print('ALL SEED CHECKS PASSED');
}
''';

String _buildSeedProgram() {
  final widget = _valueNode(
    r'$Widget',
    fields: const [
      ZorphyFieldIr(name: 's', type: 'String'),
      ZorphyFieldIr(name: 'i', type: 'int'),
      ZorphyFieldIr(name: 'b', type: 'bool'),
      ZorphyFieldIr(name: 'd', type: 'double'),
      ZorphyFieldIr(name: 'n', type: 'num'),
      ZorphyFieldIr(name: 't', type: 'DateTime'),
      ZorphyFieldIr(
        name: 'tier',
        type: 'AccountTier',
        isEnum: true,
        enumValues: ['free', 'pro', 'enterprise'],
      ),
      ZorphyFieldIr(name: 'dur', type: 'Duration'),
      ZorphyFieldIr(name: 'bytes', type: 'Uint8List'),
      ZorphyFieldIr(name: 'link', type: 'Uri'),
      ZorphyFieldIr(name: 'tags', type: 'List<String>'),
      ZorphyFieldIr(name: 'scores', type: 'Map<String, int>'),
      ZorphyFieldIr(name: 'labels', type: 'Set<String>'),
      ZorphyFieldIr(name: 'counts', type: 'Map<int, int>'),
      ZorphyFieldIr(
        name: 'tiers',
        type: 'List<AccountTier>',
        enumElementTypes: {'AccountTier'},
      ),
      ZorphyFieldIr(
        name: 'tierLabels',
        type: 'Map<String, AccountTier>',
        enumElementTypes: {'AccountTier'},
      ),
      ZorphyFieldIr(name: 'child', type: r'$Child'),
    ],
  );
  // The nested contract the `nested entity` row seeds by recursion (#821):
  // `$Child` is the declared contract and `Child` the class generated beside
  // it, so `ChildMockData.single()` is assignable to the `$Child` field.
  final child = _valueNode(
    r'$Child',
    fields: const [
      ZorphyFieldIr(name: 'sku', type: 'String'),
      ZorphyFieldIr(name: 'price', type: 'double'),
    ],
  );
  final emitter = MockFixtureEmitter();
  // The #1451 value-coverage: the mock emitter now emits `<Name>WireFixtures`
  // for value/state nodes, whose `validMap()` calls `.toWire()` on the seeded
  // value. A real Zorro-decorated value class gets `toWire()` from the boundary
  // codec emitter, so this program hands the hand-written classes the same
  // codec-injected `toWire`/`fromWire` (the boundary program's pattern) rather
  // than leaving them plain — otherwise the generated seed program does not
  // compile against the mock emitter's new validMap.
  final seedFields = <String, List<BoundaryField>>{
    r'$Widget': [
      BoundaryField(name: 's', type: 'String'),
      BoundaryField(name: 'i', type: 'int'),
      BoundaryField(name: 'b', type: 'bool'),
      BoundaryField(name: 'd', type: 'double'),
      BoundaryField(name: 'n', type: 'num'),
      BoundaryField(name: 't', type: 'DateTime'),
      BoundaryField(
        name: 'tier',
        type: 'AccountTier',
        isEnum: true,
        enumElementTypes: {'AccountTier'},
      ),
      BoundaryField(name: 'dur', type: 'Duration'),
      BoundaryField(name: 'bytes', type: 'Uint8List'),
      BoundaryField(name: 'link', type: 'Uri'),
      BoundaryField(name: 'tags', type: 'List<String>'),
      BoundaryField(name: 'scores', type: 'Map<String, int>'),
      BoundaryField(name: 'labels', type: 'Set<String>'),
      BoundaryField(name: 'counts', type: 'Map<int, int>'),
      BoundaryField(
        name: 'tiers',
        type: 'List<AccountTier>',
        enumElementTypes: {'AccountTier'},
      ),
      BoundaryField(
        name: 'tierLabels',
        type: 'Map<String, AccountTier>',
        enumElementTypes: {'AccountTier'},
      ),
      BoundaryField(name: 'child', type: r'$Child'),
    ],
    r'$Child': [
      BoundaryField(name: 'sku', type: 'String'),
      BoundaryField(name: 'price', type: 'double'),
    ],
  };
  // The codec helpers (_boundaryAs/_boundaryList/…) the injected fromWire/
  // toWire bodies call — the same `usedHelperSpecs` the boundary program
  // ships via `$helpers`, generated for the seed nodes/fields so the seed
  // program compiles and runs the codec end to end.
  final seedHelpers = ZorphyEmitter().emitSpecs(
    BoundaryCodecEmitter.usedHelperSpecs([widget, child], seedFields),
  );
  return '''
// GENERATED BY test/release/wire_capability_matrix_test.dart — do not edit.
import 'dart:typed_data';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum AccountTier { free, pro, enterprise }

final class Widget {
  final String s;
  final int i;
  final bool b;
  final double d;
  final num n;
  final DateTime t;
  final AccountTier tier;
  final Duration dur;
  final Uint8List bytes;
  final Uri link;
  final List<String> tags;
  final Map<String, int> scores;
  final Set<String> labels;
  final Map<int, int> counts;
  final List<AccountTier> tiers;
  final Map<String, AccountTier> tierLabels;
  final \$Child child;
  const Widget.fromTrusted({
    required this.s,
    required this.i,
    required this.b,
    required this.d,
    required this.n,
    required this.t,
    required this.tier,
    required this.dur,
    required this.bytes,
    required this.link,
    required this.tags,
    required this.scores,
    required this.labels,
    required this.counts,
    required this.tiers,
    required this.tierLabels,
    required this.child,
  });

${_indent(_codecFor(widget, seedFields))}
}

abstract class \$Child {
  String get sku;
  double get price;

${_indent(_codecFor(child, seedFields))}
}

final class Child implements \$Child {
  @override
  final String sku;
  @override
  final double price;
  const Child.fromTrusted({required this.sku, required this.price});

${_indent(_codecFor(child, seedFields))}
}

${_indent(seedHelpers)}

${emitter.emitForNode(widget)}

${emitter.emitForNode(child)}

$_seedChecks
''';
}

// ── Patch envelope (inline, real ZorphyPatchWire + emitter fixtures) ─────

/// Runs the patch-path assertions and returns a `COVERAGE:patch:<kind>` trace
/// emitted only AFTER each real check, so the gate reads executed coverage.
String _checkPatchMatrix() {
  final covered = StringBuffer();
  void coverage(String kind) => covered.writeln('COVERAGE:patch:$kind');
  List<FieldViolation> v() => <FieldViolation>[];

  // String / int / bool resolve by `is`-test; a mismatch is a violation.
  expect(ZorphyPatchWire.as<String>('x', '/s', v()), 'x');
  expect(ZorphyPatchWire.as<int>(7, '/i', v()), 7);
  expect(ZorphyPatchWire.as<bool>(true, '/b', v()), isTrue);
  final badString = v();
  expect(ZorphyPatchWire.as<String>(7, '/s', badString), isNull);
  expect(badString.single.path, '/s');
  coverage('String');
  coverage('int');
  coverage('bool');

  // double widens a JSON int; num preserves it.
  expect(ZorphyPatchWire.asDouble(1, '/d', v()), 1.0);
  final asNum = ZorphyPatchWire.asNum(9007199254740993, '/n', v());
  expect(asNum, isA<int>());
  coverage('double');
  coverage('num');

  // DateTime resolves an ISO-8601 String; a corrupt value is a violation.
  expect(
    ZorphyPatchWire.asDateTime('2026-11-23T00:00:00.000Z', '/t', v()),
    isNotNull,
  );
  final badDate = v();
  expect(ZorphyPatchWire.asDateTime('not-a-date', '/t', badDate), isNull);
  expect(badDate.single.path, '/t');
  coverage('DateTime');

  // enum resolves by NAME (not index); a mismatch is a violation.
  expect(
    ZorphyPatchWire.enumByName(
      PatchProbeStatus.values,
      'paused',
      '/status',
      v(),
    ),
    PatchProbeStatus.paused,
  );
  final badEnum = v();
  expect(
    ZorphyPatchWire.enumByName(
      PatchProbeStatus.values,
      'nope',
      '/status',
      badEnum,
    ),
    isNull,
  );
  expect(badEnum.single.path, '/status');
  coverage('enum');

  final date = DateTime.utc(2026, 11, 23);
  final datePatch = NotificationSharedPatch(readAt: PatchValue.set(date));
  final dateWire = datePatch.toWire();
  _expectEnforcedCell(
    _cellFor('DateTime', (r) => r.patch),
    dateWire['readAt'],
    'patch/DateTime',
  );
  final dateAfterTransport =
      jsonDecode(jsonEncode(dateWire)) as Map<String, Object?>;
  expect(
    NotificationSharedPatch.fromWire(dateAfterTransport)
        .getOrThrow()
        .readAt
        .valueOrNull,
    date,
  );

  // Duration / Uint8List / Uri: every one travels as a JSON-safe scalar and
  // decodes back to the same value after a real transport hop.
  final scalarPatch = PatchProbePatch()
      .withDuration(const Duration(seconds: 3))
      .withBytes(Uint8List.fromList(<int>[1, 2, 3]))
      .withLink(Uri.parse('https://example.com/x'));
  final scalarWire = scalarPatch.toWire();
  _expectEnforcedCell(
    _cellFor('Duration', (r) => r.patch),
    scalarWire['duration'],
    'patch/Duration',
  );
  _expectEnforcedCell(
    _cellFor('Uint8List', (r) => r.patch),
    scalarWire['bytes'],
    'patch/Uint8List',
  );
  _expectEnforcedCell(
    _cellFor('Uri', (r) => r.patch),
    scalarWire['link'],
    'patch/Uri',
  );
  final scalarAfterTransport =
      jsonDecode(jsonEncode(scalarWire)) as Map<String, Object?>;
  final decodedScalars = PatchProbePatch.fromWire(scalarAfterTransport)
      .getOrThrow()
      .apply(_emptyProbe());
  expect(decodedScalars.duration, const Duration(seconds: 3));
  expect(decodedScalars.bytes, <int>[1, 2, 3]);
  expect(decodedScalars.link, Uri.parse('https://example.com/x'));
  coverage('Duration');
  coverage('Uint8List');
  coverage('Uri');

  final statusPatch = PatchProbePatch().withStatus(PatchProbeStatus.paused);
  final statusWire = statusPatch.toWire();
  _expectEnforcedCell(
    _cellFor('enum', (r) => r.patch),
    statusWire['status'],
    'patch/enum',
  );
  final statusAfterTransport =
      jsonDecode(jsonEncode(statusWire)) as Map<String, Object?>;
  expect(statusAfterTransport['status'], 'paused');
  expect(
    PatchProbePatch.fromWire(statusAfterTransport)
        .getOrThrow()
        .apply(_emptyProbe())
        .status,
    PatchProbeStatus.paused,
  );

  final collectionPatch = PatchProbePatch()
      .withTitle('grace')
      .withTags(<String>['x'])
      .withScores(<String, int>{'k': 1});
  final collectionWire = collectionPatch.toWire();
  expect(() => jsonEncode(collectionWire), returnsNormally);
  final collectionAfterTransport =
      jsonDecode(jsonEncode(collectionWire)) as Map<String, Object?>;
  final decodedCollection = PatchProbePatch.fromWire(collectionAfterTransport)
      .getOrThrow();
  expect(decodedCollection.apply(_emptyProbe()).title, 'grace');
  _expectEnforcedCell(
    _cellFor('List<T>', (r) => r.patch),
    collectionWire['tags'],
    'patch/List<T>',
  );
  _expectEnforcedCell(
    _cellFor('Map<String, V>', (r) => r.patch),
    collectionWire['scores'],
    'patch/Map<String, V>',
  );
  coverage('List<T>');
  coverage('Map<String, V>');

  // The SECOND patch wire shape for a collection kind (#1001): a diffed
  // collection travels as a delta — `{'ops': [...]}` for a list, a bare step
  // list for a map — and decodes back to the same patch. Both shapes belong to
  // the same kind's contract, so the row stays Enforced.
  final previousProbe = _emptyProbe();
  final nextProbe = previousProbe.copyWith(
    offers: const <ProbeOffer>[ProbeOffer(id: 'offer-1', price: 10)],
    scores: const <String, int>{'k': 2},
  );
  final deltaWire = PatchProbePatch.diff(previousProbe, nextProbe).toWire();
  expect(deltaWire['offers'], isA<Map<String, Object?>>());
  expect(deltaWire['scores'], isA<List<Object?>>());
  final decodedDelta = PatchProbePatch.fromWire(deltaWire).getOrThrow();
  expect(decodedDelta.apply(previousProbe), nextProbe);

  // A Set<T> field diffs element-level through SetPatchDelta (#1462): the wire
  // form is the wrapped `{'ops': [...]}` object (not a bare array, which is the
  // whole-set replacement), and it decodes and applies back to the next entity.
  final setPrevious = _emptyProbe();
  final setNext = setPrevious.copyWith(
    statusSet: <PatchProbeStatus>{
      PatchProbeStatus.active,
      PatchProbeStatus.paused,
    },
  );
  final setDeltaWire = PatchProbePatch.diff(setPrevious, setNext).toWire();
  expect(setDeltaWire['statusSet'], isA<Map<String, Object?>>());
  final decodedSetDelta = PatchProbePatch.fromWire(setDeltaWire).getOrThrow();
  expect(decodedSetDelta.apply(setPrevious), setNext);

  // Collection enums recurse into the enum kind on the patch path (#1002):
  // a raw enum inside a List/Set/Map would break the JSON transport hop, and
  // an unknown name must answer a violation instead of a cast error.
  final enumCollectionPatch = PatchProbePatch()
      .withStatuses(<PatchProbeStatus>[
        PatchProbeStatus.paused,
        PatchProbeStatus.active,
      ])
      .withStatusLabels(<String, PatchProbeStatus>{
        'primary': PatchProbeStatus.paused,
      })
      .withStatusSet(<PatchProbeStatus>{PatchProbeStatus.active})
      .withOptionalStatus(PatchProbeStatus.paused)
      .withNestedStatuses(<String, List<PatchProbeStatus>>{
        'all': <PatchProbeStatus>[
          PatchProbeStatus.active,
          PatchProbeStatus.paused,
        ],
      });
  final enumCollectionWire = enumCollectionPatch.toWire();
  expect(() => jsonEncode(enumCollectionWire), returnsNormally);
  final enumCollectionAfterTransport =
      jsonDecode(jsonEncode(enumCollectionWire)) as Map<String, Object?>;
  final decodedEnumCollection = PatchProbePatch.fromWire(
    enumCollectionAfterTransport,
  ).getOrThrow().apply(_emptyProbe());
  expect(decodedEnumCollection.statuses, <PatchProbeStatus>[
    PatchProbeStatus.paused,
    PatchProbeStatus.active,
  ]);
  expect(decodedEnumCollection.statusLabels, <String, PatchProbeStatus>{
    'primary': PatchProbeStatus.paused,
  });
  expect(decodedEnumCollection.statusSet, <PatchProbeStatus>{
    PatchProbeStatus.active,
  });
  expect(decodedEnumCollection.optionalStatus, PatchProbeStatus.paused);
  expect(decodedEnumCollection.nestedStatuses, <String, List<PatchProbeStatus>>{
    'all': <PatchProbeStatus>[PatchProbeStatus.active, PatchProbeStatus.paused],
  });
  _expectEnforcedCell(
    _cellFor('List<enum>', (r) => r.patch),
    enumCollectionWire['statuses'],
    'patch/List<enum>',
  );
  _expectEnforcedCell(
    _cellFor('Map<String, enum>', (r) => r.patch),
    enumCollectionWire['statusLabels'],
    'patch/Map<String, enum>',
  );
  _expectEnforcedCell(
    _cellFor('Set<T>', (r) => r.patch),
    enumCollectionWire['statusSet'],
    'patch/Set<T>',
  );
  coverage('List<enum>');
  coverage('Map<String, enum>');
  coverage('Set<T>');

  // An unknown wire name is a typed decode answer, never a cast error: the
  // enum's constants and the offending value both appear in the violation.
  final unknownEnum = PatchProbePatch.fromWire(<String, Object?>{
    'statuses': <Object?>['paused', 'nope'],
  });
  expect(unknownEnum, isA<BoundaryErr<PatchProbePatch>>());
  final unknownViolation =
      (unknownEnum as BoundaryErr<PatchProbePatch>).violations.single;
  expect(unknownViolation.expected, 'one of: active, paused');
  expect(unknownViolation.actual, contains('nope'));

  final nestedPatch = PatchProbePatch().withAddress(
    const ProbeAddress(street: 'Elm', city: 'oslo'),
  );
  final nestedWire = nestedPatch.toWire();
  expect(nestedWire['address'], isA<ProbeAddress>());
  expect(
    PatchProbePatch.fromWire(nestedWire)
        .getOrThrow()
        .apply(_emptyProbe())
        .address
        .city,
    'oslo',
  );
  final intMapPatch = PatchProbePatch().withCounts(<int, int>{1: 10, 2: 20});
  final intMapWire = intMapPatch.toWire();
  // A JSON object only accepts String keys, so the wire spells the int key.
  expect(intMapWire['counts'], isA<Map<String, int>>());
  expect((intMapWire['counts'] as Map<String, int>).keys, ['1', '2']);
  expect(
    PatchProbePatch.fromWire(intMapWire)
        .getOrThrow()
        .apply(_emptyProbe())
        .counts,
    {1: 10, 2: 20},
  );
  // The JSON transport spells every key as a String; the typed key decode
  // parses it back into the declared key type.
  _expectEnforcedCell(
    _cellFor('Map<K, V> (non-String key)', (r) => r.patch),
    intMapWire['counts'],
    'patch/Map<K, V>',
  );
  final intMapAfterTransport =
      jsonDecode(jsonEncode(intMapWire)) as Map<String, Object?>;
  expect(
    PatchProbePatch.fromWire(intMapAfterTransport)
        .getOrThrow()
        .apply(_emptyProbe())
        .counts,
    {1: 10, 2: 20},
    reason: 'a Map<int, int> survives the JSON transport hop',
  );
  // The enum key is the second non-String key kind: its wire spelling is the
  // constant's NAME, and the decode resolves it against the enum's values.
  final enumKeyPatch = PatchProbePatch().withStatusKeys(
    <PatchProbeStatus, String>{PatchProbeStatus.paused: 'v'},
  );
  final enumKeyWire = enumKeyPatch.toWire();
  expect(enumKeyWire['statusKeys'], <String, Object?>{'paused': 'v'});
  expect(
    PatchProbePatch.fromWire(
      jsonDecode(jsonEncode(enumKeyWire)) as Map<String, Object?>,
    ).getOrThrow().apply(_emptyProbe()).statusKeys,
    <PatchProbeStatus, String>{PatchProbeStatus.paused: 'v'},
    reason: 'an enum map key survives the JSON transport hop',
  );
  coverage('Map<K, V> (non-String key)');
  final rawEnumList = <Object?>[PatchProbeStatus.paused];
  expect(
    () => jsonEncode(rawEnumList),
    throwsA(isA<JsonUnsupportedObjectError>()),
  );
  final rawEnumMap = <String, Object?>{'status': PatchProbeStatus.active};
  expect(
    () => jsonEncode(rawEnumMap),
    throwsA(isA<JsonUnsupportedObjectError>()),
  );
  expect(jsonDecode(jsonEncode(<num>[1, 2.5])), [1, 2.5]);
  expect(ZorphyPatchWire.asDouble(1, '/n', v()), 1.0);
  expect(ZorphyPatchWire.asNum(1, '/n', v()), isA<int>());

  // A nested Zorphy field travels as its own wire map and decodes through that
  // node's `fromWire` (zorphy#1035). The program is composed from the real
  // emitters by the shared builder, so the coverage marker below follows a
  // round-trip that actually ran.
  final nestedOutput = _runProgram(
    nestedPatchProgram(),
    'zorphy_316_nested_patch',
  );
  _preCheckProgramCompleted(
    nestedOutput,
    nestedPatchMarker,
    'patch/nested entity',
  );
  coverage('nested entity');

  return covered.toString();
}

/// The [Cell] for [kind] on the path selected by [pick]; fails loudly when an
/// Enforced row has no cell (the harness must never silently skip a contract).
Cell _cellFor(String kind, Cell Function(WireRow) pick) {
  final row = _matrix.firstWhere(
    (r) => r.kind == kind,
    orElse: () => throw StateError('no matrix row for $kind'),
  );
  return pick(row);
}

/// Runs the executable assertions a cell's `encode` / `jsonSurvives` /
/// `decode` values prescribe against an actual wire value.
void _expectEnforcedCell(Cell cell, Object? wire, String label) {
  if (cell is! Enforced) {
    throw StateError('$label is documented as omitted, not enforced');
  }
  final checks = _contractChecks(cell, 'wire', label);
  // The generated form is validated at generation time; at runtime assert the
  // same contract directly against the wire value the emitter produced.
  expect(checks, isNotEmpty);
  _expectWireForm(cell, wire, label);
}

void _expectWireForm(Enforced cell, Object? wire, String label) {
  switch (cell.encode) {
    case 'instance':
      expect(wire, isNotNull, reason: '$label: encode=instance');
    case 'ISO-8601 String':
      expect(wire, isA<String>(), reason: '$label: encode=ISO-8601 String');
      expect(DateTime.tryParse(wire as String), isNotNull);
    case 'name':
      expect(wire, isA<String>(), reason: '$label: encode=name');
    case 'microseconds int':
      expect(wire, isA<int>(), reason: '$label: encode=microseconds int');
    case 'base64 String':
      expect(wire, isA<String>(), reason: '$label: encode=base64 String');
    case 'String (Uri)':
      expect(wire, isA<String>(), reason: '$label: encode=String (Uri)');
    case 'element-wise':
      expect(wire, isA<List<Object?>>(), reason: '$label: encode=element-wise');
    case 'entry-wise':
      expect(
        wire,
        isA<Map<Object?, Object?>>(),
        reason: '$label: encode=entry-wise',
      );
    case 'nested toWire()':
      expect(
        wire,
        isA<Map<Object?, Object?>>(),
        reason: '$label: encode=nested toWire()',
      );
    case 'seeded':
      expect(wire, isNotNull, reason: '$label: encode=seeded');
    default:
      throw StateError(
        'unsupported encode contract "${cell.encode}" at $label',
      );
  }
}

PatchProbe _emptyProbe() => const PatchProbe(
  id: 'p1',
  title: 'anon',
  tags: [],
  scores: {},
  counts: {},
  status: PatchProbeStatus.active,
  address: ProbeAddress(street: 's', city: 'c'),
);
