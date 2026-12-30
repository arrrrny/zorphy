/// Per-field patch values: [PatchValue] and its variants, including the
/// nested-patch carrier [PatchNested].

part of 'patch.dart';

/// A single field's contribution to a patch: either "leave it alone" or
/// "set it to this value".
///
/// Sealed, so a `switch` over it is exhaustive — the shape a generated patch
/// emits per field. `unchanged` is the default for a field a patch does not
/// touch, which is what keeps an untouched field out of [ZorphyPatch.toWire].
///
/// ```dart
/// switch (patch.name) {
///   case PatchUnchanged<String>():
///     break; // keep the target's value
///   case PatchSet<String>(:final value):
///     target = target.copyWith(name: value);
/// }
/// ```
sealed class PatchValue<V> {
  const PatchValue();

  /// The field is not part of this patch.
  const factory PatchValue.unchanged() = PatchUnchanged<V>;

  /// The field is set to [value] by this patch.
  const factory PatchValue.set(V value) = PatchSet<V>;

  /// The field is edited operationally by [delta] instead of being replaced.
  ///
  /// The delta is the field's own collection delta ([ListPatchDelta] for a
  /// list, [MapPatchDelta] for a map), so a 200-element listing where one
  /// element changed travels as one element operation instead of the whole
  /// collection (#846, #1001).
  const factory PatchValue.delta(ZorphyPatch<V> delta) = PatchDelta<V>;

  /// Whether this value leaves the field alone.
  bool get isUnchanged => this is PatchUnchanged<V>;

  /// Whether this value sets the field.
  bool get isSet => this is PatchSet<V>;

  /// Whether this value edits the field through a [PatchDelta].
  bool get isDelta => this is PatchDelta<V>;

  /// The value this patch sets, or `null` when [isUnchanged] or [isDelta].
  ///
  /// A set value is allowed to be `null` itself — [isSet] is what tells the
  /// two cases apart.
  V? get valueOrNull => switch (this) {
    PatchUnchanged<V>() => null,
    PatchSet<V>(:final value) => value,
    PatchDelta<V>() => null,
  };

  /// The delta this value carries, or `null` when it is not a [PatchDelta].
  ZorphyPatch<V>? get deltaOrNull => switch (this) {
    PatchUnchanged<V>() || PatchSet<V>() => null,
    PatchDelta<V>(:final delta) => delta,
  };

  /// The JSON pointers this field-level value touches, relative to its field.
  ///
  /// An empty pointer is the field itself (a whole-value set), while a delta
  /// contributes its element-level pointers (`/offer-42`) so two deltas that
  /// touch different elements stay disjoint (#846, #1001).
  Set<String> get changedPaths => switch (this) {
    PatchUnchanged<V>() => const <String>{},
    PatchSet<V>() => const <String>{''},
    PatchDelta<V>(:final delta) => _deltaChangedPaths(delta),
  };

  /// Composes [next] over this field value.
  ///
  /// The result satisfies
  /// `apply(x) == next.apply(compose(next).apply(x))` for the field: two
  /// deltas concatenate, a delta after a set is folded eagerly, and a later
  /// set wins over an earlier delta.
  PatchValue<V> compose(PatchValue<V> next) {
    if (next.isUnchanged) return this;
    if (next.isSet) return next;
    final nextDelta = next.deltaOrNull!;
    // The empty delta is the identity: short-circuit it as a no-op. This also
    // means composing it onto a null set never applies, so no null-target
    // type check is needed (#1445).
    if (nextDelta.isEmpty) return this;
    if (isUnchanged) return next;
    if (isDelta) return PatchValue<V>.delta(deltaOrNull!.compose(nextDelta));
    // A non-empty delta onto a null value has no defined result (#1445): the
    // delta was written for a populated collection and applying it to null
    // would throw a raw TypeError/NoSuchMethodError. Fail with a descriptive
    // StateError instead.
    if (valueOrNull == null) {
      throw StateError(
        'cannot compose a non-empty delta onto a null value: '
        'PatchValue<$V>.set(null).compose($next)',
      );
    }
    return PatchValue<V>.set(nextDelta.apply(valueOrNull as V));
  }

  /// Bridges both shapes to a result of type [R]: [onUnchanged] for
  /// [PatchUnchanged], [onSet] with the value for [PatchSet], and [onDelta]
  /// with the delta for [PatchDelta].
  ///
  /// [onDelta] is optional so the two-arm call sites keep working; folding a
  /// delta without it is a loud [UnsupportedError], never a silent drop.
  R fold<R>(
    R Function() onUnchanged,
    R Function(V value) onSet, {
    R Function(ZorphyPatch<V> delta)? onDelta,
  }) => switch (this) {
    PatchUnchanged<V>() => onUnchanged(),
    PatchSet<V>(:final value) => onSet(value),
    PatchDelta<V>(:final delta) =>
      onDelta == null
          ? throw UnsupportedError(
              'fold() without an onDelta arm cannot fold a delta: $delta',
            )
          : onDelta(delta),
  };
}

/// The `unchanged` [PatchValue]: the field is left as it is.
final class PatchUnchanged<V> extends PatchValue<V> {
  const PatchUnchanged();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchUnchanged<V> && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'PatchValue<$V>.unchanged()';
}

/// The `set` [PatchValue]: the field takes [value].
final class PatchSet<V> extends PatchValue<V> {
  const PatchSet(this.value);

  /// The value this patch sets. It may be `null` for a nullable field.
  final V value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchSet<V> &&
          runtimeType == other.runtimeType &&
          other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'PatchValue<$V>.set($value)';
}

/// The `delta` [PatchValue]: the field is edited by [delta] instead of being
/// replaced.
///
/// The delta is a [ZorphyPatch] of the field's own type, so a list field holds
/// a [ListPatchDelta] and a map field a [MapPatchDelta].
final class PatchDelta<V> extends PatchValue<V> {
  const PatchDelta(this.delta);

  /// The element-level delta this patch applies to the field.
  final ZorphyPatch<V> delta;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchDelta<V> &&
          runtimeType == other.runtimeType &&
          other.delta == delta;

  @override
  int get hashCode => delta.hashCode;

  @override
  String toString() => 'PatchValue<$V>.delta($delta)';
}

/// The element-level pointers a delta touches, relative to its field.
///
/// A delta of a known collection kind answers its own `changedPaths`; any
/// other [ZorphyPatch] is treated as a whole-value replacement, whose pointer
/// is the field itself.
Set<String> _deltaChangedPaths(ZorphyPatch<Object?> delta) {
  if (delta is ListPatchDelta<Object?>) return delta.changedPaths;
  if (delta is MapPatchDelta<Object?, Object?>) return delta.changedPaths;
  if (delta is SetPatchDelta<Object?>) return delta.changedPaths;
  return const <String>{''};
}

/// The conflicting JSON pointer of two changed paths, or `null` when they are
/// disjoint.
///
/// Comparison is at JSON-pointer token boundaries: `/a` and `/a/b` conflict
/// (a replacement of `/a` discards the edit beneath it), but `/a/b` and `/a/c`
/// do not. When one path is an ancestor of the other, the ancestor is returned
/// — it names the whole value whose replacement loses the edit.
String? zorphyConflictPath(String a, String b) {
  if (a == b) return a;
  if (a.startsWith('$b/')) return b;
  if (b.startsWith('$a/')) return a;
  return null;
}

/// A patch for one nested field of a parent patch: it carries the patch that
/// applies to the nested value instead of the nested value itself.
///
/// [Sub] is the nested value's type and [SubPatch] the patch type applied to
/// it; the bound `SubPatch extends ZorphyPatch<Sub>` is what lets a parent
/// patch declare a precise nested patch type and still treat the field as an
/// ordinary [ZorphyPatch] of the nested value. Every member delegates to
/// [patch], so a nested patch composes, inverts and renders exactly like the
/// patch it wraps.
///
/// It also implements [ZorphyPatch], because that is the interface a
/// generated `patchWith` resolves a carried field through: the parent patch
/// puts one of these in its field map and the entity applies it to its own
/// sub-value (ISSUE-008).
final class PatchNested<Sub, SubPatch extends ZorphyPatch<Sub>>
    implements ZorphyPatch<Sub> {
  const PatchNested(this.patch);

  /// The patch applied to the nested value.
  final SubPatch patch;

  @override
  bool get isEmpty => patch.isEmpty;

  @override
  bool get isNotEmpty => patch.isNotEmpty;

  @override
  Sub apply(Sub target) => patch.apply(target);

  /// Composes exactly like the wrapped patch, keeping the [PatchNested]
  /// wrapper.
  ///
  /// The composed inner is carried as a [ZorphyPatch] rather than cast to
  /// [SubPatch]: a nested patch's `compose` need not narrow to its concrete
  /// type, so the unchecked `as` that used to sit here surfaced as a raw
  /// TypeError. The result is still a [PatchNested] — and therefore still
  /// resolves through the [ZorphyPatch] interface — whatever the inner patch
  /// type.
  @override
  PatchNested<Sub, ZorphyPatch<Sub>> compose(ZorphyPatch<Sub> next) =>
      PatchNested<Sub, ZorphyPatch<Sub>>(
        patch.compose(
          next is PatchNested<Sub, ZorphyPatch<Sub>> ? next.patch : next,
        ),
      );

  /// Composes another carry of the same nested field, keeping THIS wrapper's
  /// static type parameters.
  ///
  /// The inner `compose` result is cast to [SubPatch] through a checked test:
  /// a generated patch narrows its compose to its own type, but an arbitrary
  /// [SubPatch] need not, and the unchecked cast used to surface as a raw
  /// TypeError. When the inner patch does not narrow, a descriptive [StateError]
  /// is thrown instead.
  PatchNested<Sub, SubPatch> composeNested(
    covariant PatchNested<Sub, SubPatch> next,
  ) => PatchNested<Sub, SubPatch>(_asSubPatch(patch.compose(next.patch)));

  /// The composed patch as [SubPatch], or a descriptive [StateError] when the
  /// inner compose produced a different patch type (issue #1445).
  SubPatch _asSubPatch(ZorphyPatch<Sub> composed) {
    if (composed is SubPatch) return composed;
    throw StateError(
      'PatchNested.composeNested: composed a ${composed.runtimeType}, '
      'not the expected $SubPatch; the nested patch type cannot be preserved',
    );
  }

  @override
  ZorphyPatch<Sub> invert(Sub before) => patch.invert(before);

  /// The inverse as a nested patch of the same shape.
  ///
  /// The inner patch narrows its own `invert` covariantly (a generated
  /// `<Sub>Patch` returns a `<Sub>Patch`), but [PatchNested] cannot require
  /// that of an arbitrary [SubPatch], so the inverse is carried as a
  /// [ZorphyPatch] of [Sub]. It stays a [PatchNested] — and therefore still
  /// resolves through the [ZorphyPatch] interface — whatever the inner patch
  /// returns.
  PatchNested<Sub, ZorphyPatch<Sub>> invertNested(Sub before) =>
      PatchNested<Sub, ZorphyPatch<Sub>>(patch.invert(before));

  @override
  Map<String, Object?> toWire() => patch.toWire();

  @override
  Set<String> get changedPaths => patch.changedPaths;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchNested<Sub, SubPatch> &&
          runtimeType == other.runtimeType &&
          other.patch == patch;

  @override
  int get hashCode => patch.hashCode;

  @override
  String toString() => 'PatchNested<$Sub, $SubPatch>($patch)';
}
