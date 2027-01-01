import 'compare.dart';
import 'field.dart';

/// Represents a sort operation on a field
class Sort<TEntity> {
  final ZorphyDescriptorField<TEntity, Object?> field;
  final bool descending;

  /// Creates a sort configuration for [field].
  const Sort(this.field, {this.descending = false});

  /// Creates an ascending sort for [field].
  const Sort.asc(this.field) : descending = false;

  /// Creates a descending sort for [field].
  const Sort.desc(this.field) : descending = true;

  /// Serializes this sort configuration to JSON.
  Map<String, Object?> toJson() => {
    'field': field.name,
    'descending': descending,
  };

  /// Compares two items based on this sort configuration.
  ///
  /// Reads each value through the shared safe field read ([readField]), so a
  /// descriptor without a getter throws a [StateError] naming the field instead
  /// of a null-check [TypeError] from dereferencing `getValue!` (zorphy#1574).
  int compare(TEntity a, TEntity b) {
    final valA = readField(field, a);
    final valB = readField(field, b);

    if (valA == valB) return 0;
    if (valA == null) return descending ? 1 : -1;
    if (valB == null) return descending ? -1 : 1;

    final result = compareComparable(valA, valB) ?? 0;
    return descending ? -result : result;
  }
}

/// Extension methods for sorting on fields
extension FieldSortOps<TEntity, TValue>
    on ZorphyDescriptorField<TEntity, TValue> {
  /// Builds an ascending sort for this field.
  Sort<TEntity> asc() => Sort(this, descending: false);

  /// Builds a descending sort for this field.
  Sort<TEntity> desc() => Sort(this, descending: true);
}
