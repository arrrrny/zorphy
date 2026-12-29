import 'field.dart';

part 'filter/leaf_filters.dart';

/// Reads [field]'s value from [item].
///
/// A descriptor without a getter cannot be evaluated in memory; that is a
/// [StateError] naming the field, never a raw null-check [TypeError].
TValue _readField<TEntity, TValue>(Field<TEntity, TValue> field, TEntity item) {
  final getValue = field.getValue;
  if (getValue == null) {
    throw StateError(
      'Field "${field.name}" has no getValue; it cannot be evaluated in memory.',
    );
  }
  return getValue(item);
}

/// Identity-keyed pair of objects, used to track collection comparisons.
class _ObjectPair {
  final Object a;
  final Object b;

  const _ObjectPair(this.a, this.b);

  @override
  bool operator ==(Object other) =>
      other is _ObjectPair && identical(a, other.a) && identical(b, other.b);

  @override
  int get hashCode => Object.hash(identityHashCode(a), identityHashCode(b));
}

bool _isCollection(Object? value) =>
    value is List || value is Map || value is Set;

/// Structural equality for the collection values a filter can hold.
///
/// Scalars keep Dart's `==` semantics (so `NaN` never equals itself);
/// collections compare structurally. Cyclic and shared structure are handled
/// by remembering the pairs on the current path and the pairs already decided,
/// so independently built equal cycles terminate and shared subtrees are
/// compared once.
bool _deepEquals(Object? a, Object? b) {
  if (!_isCollection(a) || !_isCollection(b)) return a == b;
  return _deepCollectionEquals(a!, b!, <_ObjectPair>{}, <_ObjectPair, bool>{});
}

bool _deepCollectionEquals(
  Object a,
  Object b,
  Set<_ObjectPair> inProgress,
  Map<_ObjectPair, bool> completed,
) {
  if (identical(a, b)) return true;
  final pair = _ObjectPair(a, b);
  final decided = completed[pair];
  if (decided != null) return decided;
  // A pair already on the path is a cycle: both sides repeat the same
  // structure, so assume them equal; the rest of the comparison can still
  // falsify the assumption.
  if (!inProgress.add(pair)) return true;

  bool result;
  try {
    result = _compareCollections(a, b, inProgress, completed);
  } finally {
    inProgress.remove(pair);
  }
  completed[pair] = result;
  return result;
}

bool _compareCollections(
  Object a,
  Object b,
  Set<_ObjectPair> inProgress,
  Map<_ObjectPair, bool> completed,
) {
  bool elementEquals(Object? left, Object? right) {
    if (!_isCollection(left) || !_isCollection(right)) return left == right;
    return _deepCollectionEquals(left!, right!, inProgress, completed);
  }

  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!elementEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !elementEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    if (a.length != b.length) return false;
    final remaining = b.toList();
    for (final element in a) {
      final index = remaining.indexWhere(
        (other) => elementEquals(element, other),
      );
      if (index < 0) return false;
      remaining.removeAt(index);
    }
    return true;
  }
  return a == b;
}

/// Compares [left] with [right], or returns null when their types are not
/// comparable: same runtime type, both [num] (so `int` and `double` mix), or a
/// Comparable subclass whose inherited `compareTo` accepts the other operand.
int? _compare(Object? left, Object? right) {
  if (left is! Comparable || right is! Comparable) return null;
  if (left.runtimeType == right.runtimeType || (left is num && right is num)) {
    return left.compareTo(right);
  }
  // Different runtime types can still be comparable: a subclass inherits its
  // base's compareTo, so the call is valid when the operand satisfies it.
  // Probe it and treat a rejected operand (a cast TypeError) as incomparable.
  try {
    return left.compareTo(right);
  } on TypeError {
    return null;
  }
}

/// Base class for all filters
sealed class Filter<TEntity> {
  const Filter();

  /// Serializes the filter to a JSON-compatible map.
  Map<String, Object?> toJson();

  /// Evaluates the filter against an [item].
  /// Requires [Field.getValue] to be defined for all fields in the filter.
  bool matches(TEntity item);

  /// A filter that matches everything.
  static Filter<T> always<T>() => AlwaysMatch<T>();
}

/// A filter that always evaluates to true.
class AlwaysMatch<TEntity> extends Filter<TEntity> {
  /// Creates a filter that matches any input.
  const AlwaysMatch();

  @override
  /// Returns an empty JSON representation.
  Map<String, Object?> toJson() => {};

  @override
  /// Always returns true for any [item].
  bool matches(TEntity item) => true;
}

/// Equality filter (e.g., field == value)
class Eq<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] equals [value].
  const Eq(this.field, this.value);

  @override
  /// Serializes the equality predicate to JSON.
  Map<String, Object?> toJson() => {field.name: value};

  @override
  /// Returns true when the field value equals [value].
  bool matches(TEntity item) => _deepEquals(_readField(field, item), value);
}

/// Not equal filter (e.g., field != value)
class Neq<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] does not equal [value].
  const Neq(this.field, this.value);

  @override
  /// Serializes the inequality predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'neq': value},
  };

  @override
  /// Returns true when the field value differs from [value].
  bool matches(TEntity item) => !_deepEquals(_readField(field, item), value);
}

/// Greater than filter
class Gt<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] is greater than [value].
  const Gt(this.field, this.value);

  @override
  /// Serializes the greater-than predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'gt': value},
  };

  @override
  /// Returns true when the field value is greater than [value].
  bool matches(TEntity item) {
    final comparison = _compare(_readField(field, item), value);
    return comparison != null && comparison > 0;
  }
}

/// Greater than or equal filter
class Gte<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] is at least [value].
  const Gte(this.field, this.value);

  @override
  /// Serializes the greater-than-or-equal predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'gte': value},
  };

  @override
  /// Returns true when the field value is greater than or equal to [value].
  bool matches(TEntity item) {
    final comparison = _compare(_readField(field, item), value);
    return comparison != null && comparison >= 0;
  }
}

/// Less than filter
class Lt<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] is less than [value].
  const Lt(this.field, this.value);

  @override
  /// Serializes the less-than predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'lt': value},
  };

  @override
  /// Returns true when the field value is less than [value].
  bool matches(TEntity item) {
    final comparison = _compare(_readField(field, item), value);
    return comparison != null && comparison < 0;
  }
}

/// Less than or equal filter
class Lte<TEntity, TValue> extends Filter<TEntity> {
  final Field<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] is at most [value].
  const Lte(this.field, this.value);

  @override
  /// Serializes the less-than-or-equal predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'lte': value},
  };

  @override
  /// Returns true when the field value is less than or equal to [value].
  bool matches(TEntity item) {
    final comparison = _compare(_readField(field, item), value);
    return comparison != null && comparison <= 0;
  }
}
