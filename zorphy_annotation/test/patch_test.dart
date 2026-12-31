// Paired test for zorphy_annotation/lib/src/patch.dart (§3.9). The
// ZorphyPatchAlgebra extension adds conflictingPaths (JSON-pointer-aware,
// ancestor/descendant conflicts), composePatches (== compose) and
// applyIfPresent (empty is a zero-copy no-op). A minimal fake patch drives
// the extension's real logic; the patch algebra itself lives in the parts.

import 'package:test/test.dart';
import 'package:zorphy_annotation/src/patch.dart';

class _FakePatch<T> implements ZorphyPatch<T> {
  _FakePatch(this._changedPaths, this._apply, {this.empty = false});

  final Set<String> _changedPaths;
  final T Function(T target) _apply;
  final bool empty;

  @override
  bool get isEmpty => empty;

  @override
  bool get isNotEmpty => !isEmpty;

  @override
  T apply(T target) => _apply(target);

  @override
  ZorphyPatch<T> compose(ZorphyPatch<T> next) => this;

  @override
  ZorphyPatch<T> invert(T before) => this;

  @override
  Map<String, Object?> toWire() => const {};

  @override
  Set<String> get changedPaths => _changedPaths;
}

void main() {
  group('ZorphyPatchAlgebra.applyIfPresent', () {
    test('returns the current value unchanged for an empty patch (no-op)', () {
      final current = 'state';
      final empty = _FakePatch<String>({}, (t) => 'applied', empty: true);
      expect(identical(empty.applyIfPresent(current), current), isTrue);
    });

    test('applies when the patch is not empty', () {
      final patch = _FakePatch<String>({'/a'}, (t) => 'applied-$t');
      expect(patch.applyIfPresent('state'), 'applied-state');
    });
  });

  group('ZorphyPatchAlgebra.composePatches', () {
    test('delegates to compose', () {
      final patch = _FakePatch<String>({'/a'}, (t) => t);
      final next = _FakePatch<String>({'/b'}, (t) => t);
      // compose returns `this` for the fake, so composePatches must too
      expect(
        identical(patch.composePatches(next), patch.compose(next)),
        isTrue,
      );
    });
  });

  group('ZorphyPatchAlgebra.conflictingPaths', () {
    test('reports a shared changed path as conflicting', () {
      final a = _FakePatch<String>({'/a/b'}, (t) => t);
      final b = _FakePatch<String>({'/a/b'}, (t) => t);
      expect(a.conflictingPaths(b), contains('/a/b'));
    });

    test('reports disjoint paths as non-conflicting', () {
      final a = _FakePatch<String>({'/a/1'}, (t) => t);
      final b = _FakePatch<String>({'/b/2'}, (t) => t);
      expect(a.conflictingPaths(b), isEmpty);
    });

    test('an ancestor path conflicts with a descendant path', () {
      final a = _FakePatch<String>({'/offers'}, (t) => t);
      final b = _FakePatch<String>({'/offers/offer-42'}, (t) => t);
      expect(a.conflictingPaths(b), isNotEmpty);
    });
  });
}
