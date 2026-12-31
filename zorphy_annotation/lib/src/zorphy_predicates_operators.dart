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

  /// Cached scalar membership index for large candidate lists (issue #1589).
  ///
  /// Built once on the first [matches] call, so membership is O(1) after the
  /// first evaluation instead of a linear scan per call; `null` for lists of
  /// 8 or fewer, which keep the original linear deep-equality scan. Scalar
  /// candidates are indexed for O(1) lookup; collection candidates
  /// ([List]/[Map]/[Set]) are excluded and keep deep-equality membership via
  /// [ZorphyCollections.equals].
  late final ({Set<V> scalars, bool hasCollection})? _scalarIndex =
      _buildScalarIndex(values);

  ZorphyIn(this.field, List<V> values) : values = List<V>.unmodifiable(values);

  ({Set<V> scalars, bool hasCollection})? _buildScalarIndex(List<V> values) {
    if (values.length <= 8) return null;
    final scalars = <V>{};
    var hasCollection = false;
    for (final candidate in values) {
      if (candidate is List || candidate is Map || candidate is Set) {
        hasCollection = true;
      } else {
        scalars.add(candidate);
      }
    }
    return (scalars: scalars, hasCollection: hasCollection);
  }

  @override
  bool matches(T instance) {
    final actual = field.get(instance);
    final index = _scalarIndex;
    if (index != null) {
      if (index.scalars.contains(actual)) return true;
      if (!index.hasCollection) return false;
    }
    return values.any(
      (candidate) => ZorphyCollections.equals(candidate, actual),
    );
  }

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
