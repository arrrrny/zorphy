/// Type-safe comparison shared by the v3 sort stack and the v2 `Sort`
/// (zorphy#1444).
///
/// Returns the ordering of [left] and [right], or null when they are not
/// comparable: not both [Comparable], or both [Comparable] but of incompatible
/// runtime types (e.g. `int` vs `String`) — a pair the naive `a.compareTo(b)`
/// would reject with a raw [TypeError]. This is the type-safe `_compare`
/// semantics (`query/filter.dart`'s `_compare`) reused by `_cmp`,
/// `ZorphySort.compare`, `ZorphyKeySort.compare` and `Sort.compare`.
///
/// `num` operands compare through `Comparable.compareTo`'s `num` overload
/// (`int` vs `double`), and a `Comparable` subclass is compared by probing the
/// call and treating a rejected operand (a cast [TypeError]) as incomparable —
/// the same semantics as the reference `_compare`, with no separate explicit
/// num/runtime-type clause (the probe already covers those; rule 8 keeps no
/// unobservable mutants). Non-comparable operands yield null, never a throw.
int? compareComparable(Object? left, Object? right) {
  if (left is! Comparable || right is! Comparable) return null;
  try {
    return left.compareTo(right);
  } on TypeError {
    return null;
  }
}
