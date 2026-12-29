/// Atomic query predicates: the operator classes built on [ZorphyFilter] —
/// equality, inequality, membership, null checks, ordering, containment and
/// prefix (issue #247, #303). Each owns its [ZorphyFilter.matches] evaluation
/// and its [ZorphyFilter.toWire] encoding; the sealed [ZorphyFilter] decoder
/// and the logical combinators/sorts live in the main library and the
/// combinators part respectively.

part of 'zorphy_query_predicates.dart';

final class ZorphyEquals<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyEquals(this.field, this.value);

  @override
  bool matches(T instance) =>
      ZorphyCollections.equals(field.get(instance), value);

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'eq',
    'value': value,
  };
}

final class ZorphyNotEquals<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyNotEquals(this.field, this.value);

  @override
  bool matches(T instance) =>
      !ZorphyCollections.equals(field.get(instance), value);

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'neq',
    'value': value,
  };
}

final class ZorphyIn<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final List<V> values;

  ZorphyIn(this.field, List<V> values) : values = List<V>.unmodifiable(values);

  @override
  bool matches(T instance) => values.any(
    (candidate) => ZorphyCollections.equals(candidate, field.get(instance)),
  );

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'in',
    'value': values,
  };
}

final class ZorphyIsNull<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;

  const ZorphyIsNull(this.field);

  @override
  bool matches(T instance) => field.get(instance) == null;

  @override
  Map<String, Object?> toWire() => {'field': field.pointer, 'op': 'isNull'};
}

final class ZorphyIsNotNull<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;

  const ZorphyIsNotNull(this.field);

  @override
  bool matches(T instance) => field.get(instance) != null;

  @override
  Map<String, Object?> toWire() => {'field': field.pointer, 'op': 'isNotNull'};
}

final class ZorphyLessThan<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyLessThan(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order < 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'lt',
    'value': value,
  };
}

final class ZorphyLessThanOrEqual<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyLessThanOrEqual(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order <= 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'lte',
    'value': value,
  };
}

final class ZorphyGreaterThan<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyGreaterThan(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order > 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'gt',
    'value': value,
  };
}

final class ZorphyGreaterThanOrEqual<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyGreaterThanOrEqual(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order >= 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'gte',
    'value': value,
  };
}

final class ZorphyContains<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;
  final String substring;
  final bool caseSensitive;

  const ZorphyContains(this.field, this.substring, {this.caseSensitive = true});

  @override
  bool matches(T instance) {
    final value = field.get(instance);
    if (value is! String) return false;
    if (caseSensitive) return value.contains(substring);
    return value.toLowerCase().contains(substring.toLowerCase());
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'contains',
    'value': substring,
    if (!caseSensitive) 'caseSensitive': false,
  };
}

final class ZorphyStartsWith<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;
  final String prefix;

  const ZorphyStartsWith(this.field, this.prefix);

  @override
  bool matches(T instance) {
    final value = field.get(instance);
    return value is String && value.startsWith(prefix);
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'startsWith',
    'value': prefix,
  };
}
