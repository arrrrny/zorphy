import 'field.dart';
import '../equality.dart';
import 'compare.dart';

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

/// Structural equality for the collection values a filter can hold.
///
/// Collection comparison delegates to the hardened [ZorphyCollections.equals]
/// (cycle- and depth-guarded, #1443/#1467) instead of the stale divergent copy
/// (#1548). Scalars keep Dart's `==` so `NaN` never equals itself — routing
/// scalars through the equalizer would let its identity fast path treat two
/// identical `NaN` doubles as equal and regress that scalar contract.
bool _deepEquals(Object? a, Object? b) {
  final aIsCollection = a is List || a is Map || a is Set;
  final bIsCollection = b is List || b is Map || b is Set;
  if (!aIsCollection || !bIsCollection) return a == b;
  return ZorphyCollections.equals(a, b);
}

/// Compares [left] with [right], or returns null when their types are not
/// comparable: same runtime type, both [num] (so `int` and `double` mix), or a
/// Comparable subclass whose inherited `compareTo` accepts the other operand.
/// Delegates to the shared type-safe [compareComparable] (`query/compare.dart`,
/// zorphy#1444); the probe already covers the num/runtime-type cases.
int? _compare(Object? left, Object? right) => compareComparable(left, right);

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
