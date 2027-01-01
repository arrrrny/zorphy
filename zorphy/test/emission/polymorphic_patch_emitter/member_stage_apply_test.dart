// Mirrored pair for
// lib/src/emission/polymorphic_patch_emitter/member_stage_apply.dart
// (AGENTS.md §3.9, issue #1118): the apply/compose/invert half of the member
// builder — the `copyWith`-based `apply` and its covariant narrowing.
//
// The fixture below is BYTE-IDENTICAL to `PolymorphicPatchEmitter`'s output
// (pinned by test/golden/polymorphic_patch_golden_test.dart), so the generated
// `apply` these tests drive IS the code member_stage_apply.dart emits — the
// runtime behavior of the apply stage, not a lookalike.
import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy_annotation/zorphy.dart';

import '../../runtime/fixtures/notification.dart';

const _emitter = PolymorphicPatchEmitter();

/// Collapses formatting whitespace (line wrapping) so the assertion pins the
/// tokens the emitter chooses rather than the shape `dart_style` produces.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

/// The body of the first method whose declaration contains [signature], braces
/// stripped, so an assertion can pin the emitted STATEMENTS rather than the
/// formatting `dart_style` happens to produce.
String _methodBody(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNonNegative, reason: 'no $signature in:\n$source');
  final open = source.indexOf('{', start);
  expect(open, isNonNegative, reason: 'no body for $signature');
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(open + 1, i);
    }
  }
  fail('unbalanced braces for $signature');
}

void main() {
  group('apply — nested subtype patches and sibling fields', () {
    test('applies nested subtype patch without clobbering sibling fields', () {
      final readAt = DateTime.utc(2026, 11, 23, 9);

      // a root-typed shared patch reaches the subtype's shared field and
      // leaves the subtype-only sibling (`itemCount`) intact.
      final patched = NotificationPatch.shared(
        readAt: PatchValue.set(readAt),
      ).apply(OrderNotification(id: 'o1', itemCount: 5)) as OrderNotification;

      expect(patched.readAt, readAt);
      expect(patched.itemCount, 5, reason: 'the subtype-only sibling survives');
      expect(patched.id, 'o1');

      // a subtype patch narrows onto its own entity and preserves its
      // siblings (the shared `readAt` and the `id` root field).
      final narrowed = OrderNotificationPatch(
        itemCount: const PatchValue.set(9),
      ).apply(OrderNotification(id: 'o1', itemCount: 1, readAt: readAt));

      expect(narrowed.itemCount, 9);
      expect(
        narrowed.readAt,
        readAt,
        reason: 'the sibling shared field survives',
      );
      expect(narrowed.id, 'o1');
    });
  });

  group('apply — the typed mismatch guard', () {
    test('throws typed mismatch when applying subtype A patch to subtype B instance', () {
      final NotificationPatch patch = OrderNotificationPatch(
        itemCount: const PatchValue.set(9),
      );

      expect(
        () => patch.apply(PriceDropNotification(id: 'p1', newPrice: 1.0)),
        throwsA(isA<TypeError>()),
        reason:
            'the covariant narrowing must reject a mismatched element instead '
            'of silently skipping it — a skipped element in a bulk update is '
            'data loss nobody sees',
      );
    });
  });

  // The empty-fields branch of _subtypeApplyMethod (member_stage_apply.dart),
  // migrated to the typed idiom zero-drift: a subtype with no fields gets an
  // apply that returns the target directly — no per-field copyWith, no
  // narrowing cast. Emitted, not driven from the runtime fixture: the
  // golden-pinned notification hierarchy has no fieldless subtype, and the
  // review finding names this pair file for the branch (arrrrny/zorphy#1728).
  group('fieldless subtype apply (empty-fields branch, #1580)', () {
    test('a subtype with no fields emits an apply that returns the target '
        'unchanged — no per-field copyWith/narrowing', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Dog',
        rootName: 'Animal',
        fields: const [],
        sharedFields: const ['pet'],
      );
      final body = _tokens(_methodBody(src, 'Dog apply(covariant Dog target)'));
      expect(body, contains('return target;'));
      expect(body, isNot(contains('copyWith')));
      expect(body, isNot(contains('as Dog')));
    });
  });
}
