// Runtime fixture for the polymorphic patch emitter's EMPTY-FIELDS branch
// (arrrrny/zorphy#1734, finding 6): a fieldless subtype whose emitted
// `apply` returns the target unchanged. The patch regions below are
// PolymorphicPatchEmitter output — the golden test pins them byte for byte.
//
// The root carries no fields and the leaf is a fieldless subtype, so the
// leaf's patch has an empty field list and its apply is the identity.

import 'package:zorphy_annotation/zorphy_annotation.dart';

abstract class FieldlessRoot {
  const FieldlessRoot();
}

class FieldlessLeaf extends FieldlessRoot {
  const FieldlessLeaf();

  FieldlessLeaf copyWith() => this;
}

// dart format off
// GOLDEN-FIELDLESS-ROOT-START
sealed class FieldlessRootPatch implements ZorphyPatch<FieldlessRoot> {
  const FieldlessRootPatch();

  factory FieldlessRootPatch.shared() {
    return FieldlessRootSharedPatch();
  }

  @override
  bool get isEmpty {
    return true;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  Set<String> get changedPaths;
  @override
  FieldlessRoot apply(covariant FieldlessRoot target);
  @override
  FieldlessRootPatch compose(covariant FieldlessRootPatch next);
  @override
  FieldlessRootPatch invert(FieldlessRoot before);
  @override
  Map<String, Object?> toWire();
  Map<String, Object?> toEnvelope({Object? principalKey});
  static FieldlessRootPatch diff(FieldlessRoot previous, FieldlessRoot next) {
    if (identical(previous, next)) return FieldlessRootSharedPatch();
    return FieldlessRootSharedPatch();
  }

  static ZorphyBoundaryResult<FieldlessRootPatch> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final kind = ZorphyPatchWire.patchKindOf(raw);
    if (kind == null) {
      return BoundaryErr<FieldlessRootPatch>(
        targetType: 'FieldlessRootPatch',
        violations: <FieldViolation>[
          FieldViolation(
            path: '/patchKind',
            expected: 'String (one of: shared, FieldlessLeaf)',
            actual: ZorphyPatchWire.describe(null),
          ),
        ],
      );
    }
    final hierarchy = const <String>['FieldlessRoot', 'FieldlessLeaf'];
    final entityType = ZorphyPatchWire.entityTypeOf(raw);
    if (entityType != null && !hierarchy.contains(entityType)) {
      return BoundaryErr<FieldlessRootPatch>(
        targetType: 'FieldlessRootPatch',
        violations: <FieldViolation>[
          FieldViolation(
            path: '/entityType',
            expected: 'one of: ${hierarchy.join(', ')}',
            actual: ZorphyPatchWire.describe(entityType),
          ),
        ],
      );
    }
    final ops = ZorphyPatchWire.opsOf(raw, '', <FieldViolation>[]);
    if (ops == null) {
      return BoundaryErr<FieldlessRootPatch>(
        targetType: 'FieldlessRootPatch',
        violations: <FieldViolation>[
          FieldViolation(
            path: '/ops',
            expected: 'Map<String, Object?>',
            actual: ZorphyPatchWire.describe(raw['ops']),
          ),
        ],
      );
    }
    if (kind == 'shared' || const <String>['FieldlessLeaf'].contains(kind)) {
      final prefix = ZorphyPatchWire.opsPathOf(raw);
      final decoded = FieldlessRootSharedPatch.fromWire(
        ops,
        mode: mode,
        maxDepth: maxDepth,
        depth: depth,
      );
      final sharedKeys = const <String>[];
      final unknown = <FieldViolation>[];
      for (final key in ops.keys) {
        if (!sharedKeys.contains(key)) {
          unknown.add(
            FieldViolation(
              path: '$prefix/$key',
              expected: 'one of: ${sharedKeys.join(', ')}',
              actual: ZorphyPatchWire.describe(ops[key]),
            ),
          );
        }
      }
      return decoded.fold<ZorphyBoundaryResult<FieldlessRootPatch>>(
        (value) => unknown.isEmpty
            ? BoundaryOk<FieldlessRootPatch>(value)
            : BoundaryErr<FieldlessRootPatch>(
                targetType: 'FieldlessRootPatch',
                violations: unknown,
              ),
        (error) => BoundaryErr<FieldlessRootPatch>(
          targetType: error.targetType,
          violations: <FieldViolation>[
            ...ZorphyPatchWire.prefix(error.violations, prefix),
            ...unknown,
          ],
        ),
      );
    }
    return BoundaryErr<FieldlessRootPatch>(
      targetType: 'FieldlessRootPatch',
      violations: <FieldViolation>[
        FieldViolation(
          path: '/patchKind',
          expected: 'String (one of: shared, FieldlessLeaf)',
          actual: ZorphyPatchWire.describe(kind),
        ),
      ],
    );
  }
}

final class FieldlessRootSharedPatch extends FieldlessRootPatch {
  FieldlessRootSharedPatch();

  @override
  bool get isEmpty {
    return true;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    return paths;
  }

  @override
  FieldlessRoot apply(FieldlessRoot target) {
    if (isEmpty) return target;
    if (target is FieldlessLeaf) {
      return target.copyWith();
    }
    throw ArgumentError.value(
      target,
      'target',
      'FieldlessRootPatch cannot apply to ${target.runtimeType}',
    );
  }

  @override
  FieldlessRootPatch compose(covariant FieldlessRootPatch next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    if (next is! FieldlessRootSharedPatch) {
      throw ArgumentError.value(
        next,
        'next',
        'FieldlessRootSharedPatch cannot compose ${next.runtimeType}',
      );
    }
    return this;
  }

  @override
  FieldlessRootSharedPatch invert(FieldlessRoot before) {
    return this;
  }

  @override
  Map<String, Object?> toWire() {
    return const {};
  }

  Map<String, Object?> toEnvelope({Object? principalKey}) {
    return <String, Object?>{
      'entityType': 'FieldlessRoot',
      'patchKind': 'shared',
      'principalKey': principalKey,
      'ops': toWire(),
    };
  }

  static ZorphyBoundaryResult<FieldlessRootSharedPatch> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    if (violations.isNotEmpty) {
      return BoundaryErr<FieldlessRootSharedPatch>(
        targetType: 'FieldlessRootSharedPatch',
        violations: violations,
      );
    }
    return BoundaryOk<FieldlessRootSharedPatch>(FieldlessRootSharedPatch());
  }
}
// GOLDEN-FIELDLESS-ROOT-END

// GOLDEN-FIELDLESS-LEAF-START
final class FieldlessLeafPatch extends FieldlessRootPatch {
  FieldlessLeafPatch();

  @override
  bool get isEmpty {
    return true;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    return paths;
  }

  @override
  FieldlessLeaf apply(covariant FieldlessLeaf target) {
    return target;
  }

  @override
  FieldlessRootPatch compose(covariant FieldlessRootPatch next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    if (next is! FieldlessLeafPatch) {
      throw ArgumentError.value(
        next,
        'next',
        'FieldlessLeafPatch cannot compose ${next.runtimeType}',
      );
    }
    return this;
  }

  @override
  FieldlessLeafPatch invert(FieldlessRoot before) {
    return this;
  }

  @override
  Map<String, Object?> toWire() {
    return const {};
  }

  Map<String, Object?> toEnvelope({Object? principalKey}) {
    return <String, Object?>{
      'entityType': 'FieldlessLeaf',
      'patchKind': 'FieldlessLeaf',
      'principalKey': principalKey,
      'ops': toWire(),
    };
  }

  static FieldlessLeafPatch diff(FieldlessLeaf previous, FieldlessLeaf next) {
    if (identical(previous, next)) return FieldlessLeafPatch();
    return FieldlessLeafPatch();
  }

  static ZorphyBoundaryResult<FieldlessLeafPatch> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    if (violations.isNotEmpty) {
      return BoundaryErr<FieldlessLeafPatch>(
        targetType: 'FieldlessLeafPatch',
        violations: violations,
      );
    }
    return BoundaryOk<FieldlessLeafPatch>(FieldlessLeafPatch());
  }
}
// GOLDEN-FIELDLESS-LEAF-END
// dart format on
