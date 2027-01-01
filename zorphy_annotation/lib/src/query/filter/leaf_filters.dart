// The leaf filters and builder extensions of filter.dart.
///
// Part of filter.dart; see the facade for the core filters and the
// structural-equality helpers.
part of '../filter.dart';

/// Contains filter (e.g., for strings or lists)
class Contains<TEntity, TValue> extends Filter<TEntity> {
  final ZorphyDescriptorField<TEntity, TValue> field;
  final TValue value;

  /// Creates a filter that matches when [field] contains [value].
  const Contains(this.field, this.value);

  @override
  /// Serializes the contains predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'contains': value},
  };

  @override
  /// Returns true when the field value contains [value].
  bool matches(TEntity item) {
    final val = readField(field, item);
    if (val is String && value is String) {
      return val.contains(value as String);
    }
    if (val is Iterable) {
      return val.any((element) => _deepEquals(element, value));
    }
    return false;
  }
}

/// In list filter
class InList<TEntity, TValue> extends Filter<TEntity> {
  final ZorphyDescriptorField<TEntity, TValue> field;
  final List<TValue> value;

  /// Creates a filter that matches when [field] is in [value].
  const InList(this.field, this.value);

  @override
  /// Serializes the inclusion predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'in': value},
  };

  @override
  /// Returns true when the field value is contained in [value].
  bool matches(TEntity item) {
    final fieldValue = readField(field, item);
    return value.any((candidate) => _deepEquals(candidate, fieldValue));
  }
}

/// Logical AND combining multiple filters
class And<TEntity> extends Filter<TEntity> {
  final List<Filter<TEntity>> filters;

  /// Creates a filter that matches when all [filters] match.
  const And(this.filters);

  @override
  /// Serializes the logical AND predicate to JSON.
  Map<String, Object?> toJson() => {
    'and': filters.map((f) => f.toJson()).toList(),
  };

  @override
  /// Returns true when every filter matches the [item].
  bool matches(TEntity item) => filters.every((f) => f.matches(item));
}

/// Logical OR combining multiple filters
class Or<TEntity> extends Filter<TEntity> {
  final List<Filter<TEntity>> filters;

  /// Creates a filter that matches when any of the [filters] match.
  const Or(this.filters);

  @override
  /// Serializes the logical OR predicate to JSON.
  Map<String, Object?> toJson() => {
    'or': filters.map((f) => f.toJson()).toList(),
  };

  @override
  /// Returns true when any filter matches the [item].
  bool matches(TEntity item) => filters.any((f) => f.matches(item));
}

/// Nested object or collection filter
class Nested<TEntity, TValue> extends Filter<TEntity> {
  final ZorphyDescriptorField<TEntity, TValue> field;
  final Filter<dynamic> filter;

  /// Creates a filter that matches when [field] matches [filter].
  /// If [TValue] is an [Iterable], matches if any element in the collection matches the [filter].
  /// If [TValue] is a single object, matches if the object matches the [filter].
  const Nested(this.field, this.filter);

  @override
  /// Serializes the nested filter to JSON.
  Map<String, Object?> toJson() => {field.name: filter.toJson()};

  @override
  /// Returns true when the nested value (or any value in its collection) matches [filter].
  bool matches(TEntity item) {
    final value = readField(field, item);
    if (value == null) return false;

    if (value is Iterable) {
      return value.any((element) => filter.matches(element));
    } else {
      return filter.matches(value);
    }
  }
}

/// Logical NOT negating a filter
class Not<TEntity> extends Filter<TEntity> {
  final Filter<TEntity> filter;

  /// Creates a filter that matches when [filter] does not match.
  const Not(this.filter);

  @override
  /// Serializes the logical NOT predicate to JSON.
  Map<String, Object?> toJson() => {'not': filter.toJson()};

  @override
  /// Returns true when the inner filter does not match the [item].
  bool matches(TEntity item) => !filter.matches(item);
}

/// Extension methods for easier filter creation
extension FieldOps<TEntity, TValue> on ZorphyDescriptorField<TEntity, TValue> {
  /// Builds an equality filter for this field.
  Eq<TEntity, TValue> eq(TValue value) => Eq(this, value);

  /// Builds an inequality filter for this field.
  Neq<TEntity, TValue> neq(TValue value) => Neq(this, value);

  /// Builds a greater-than filter for this field.
  Gt<TEntity, TValue> gt(TValue value) => Gt(this, value);

  /// Builds a greater-than-or-equal filter for this field.
  Gte<TEntity, TValue> gte(TValue value) => Gte(this, value);

  /// Builds a less-than filter for this field.
  Lt<TEntity, TValue> lt(TValue value) => Lt(this, value);

  /// Builds a less-than-or-equal filter for this field.
  Lte<TEntity, TValue> lte(TValue value) => Lte(this, value);

  /// Builds an inclusion filter for this field.
  InList<TEntity, TValue> isIn(List<TValue> values) => InList(this, values);

  /// Builds a nested filter for this field.
  Nested<TEntity, TValue> filter(Filter<dynamic> filter) =>
      Nested<TEntity, TValue>(this, filter);
}

/// List-contains-element filter (e.g., `List<T>.contains(value)`)
class Has<TEntity, TElement> extends Filter<TEntity> {
  final ZorphyDescriptorField<TEntity, List<TElement>> field;
  final TElement value;

  /// Creates a filter that matches when [field] (a list) contains [value].
  const Has(this.field, this.value);

  @override
  /// Serializes the has predicate to JSON.
  Map<String, Object?> toJson() => {
    field.name: {'has': value},
  };

  @override
  /// Returns true when the list field contains [value], comparing elements
  /// deeply so a structurally equal-but-not-identical collection (a nested
  /// list, set, or map) matches (zorphy#1574).
  bool matches(TEntity item) =>
      readField(field, item).any((element) => _deepEquals(element, value));
}

extension CollectionFieldOps<TEntity, TElement>
    on ZorphyDescriptorField<TEntity, List<TElement>> {
  /// Builds a nested filter for a collection field.
  Nested<TEntity, List<TElement>> filter(Filter<dynamic> filter) =>
      Nested<TEntity, List<TElement>>(this, filter);

  /// Builds a has filter that matches when the list contains [value].
  Has<TEntity, TElement> has(TElement value) => Has(this, value);
}

extension StringFieldOps<TEntity> on ZorphyDescriptorField<TEntity, String> {
  /// Builds a contains filter for string fields.
  Contains<TEntity, String> contains(String value) => Contains(this, value);
}

extension NullableStringFieldOps<TEntity>
    on ZorphyDescriptorField<TEntity, String?> {
  /// Builds a contains filter for nullable string fields.
  Contains<TEntity, String?> contains(String value) => Contains(this, value);
}

extension FilterOps<TEntity> on Filter<TEntity> {
  /// Negates this filter.
  Not<TEntity> not() => Not(this);
}
