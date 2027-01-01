/// Represents a field in a Zorphy entity [TEntity] with value type [TValue].
/// Used for type-safe query construction and descriptor field entries.
///
/// Named `ZorphyDescriptorField` rather than bare `Field` to avoid colliding
/// with `code_builder.Field` whenever `package:code_builder/code_builder.dart`
/// and `package:zorphy_annotation/zorphy_annotation.dart` (directly or via
/// `package:zuraffa_core/zuraffa_core.dart`) are imported in the same library
/// (issues #1667, #1746). It is distinct from [ZorphyField], the v3 metadata
/// annotation and `<Entity>Fields` descriptor in `zorphy_field.dart`.
class ZorphyDescriptorField<TEntity, TValue> {
  final String name;

  /// Function to extract the field value from an entity instance.
  /// Optional, but required for in-memory filtering/sorting.
  final TValue Function(TEntity)? getValue;

  /// Rebuilds an entity with this field replaced by [value].
  ///
  /// The generated descriptor widens every field to [Object?], so the closure
  /// casts [value] to the field's real type itself: a correctly typed value
  /// writes through and a mistyped one fails as a [TypeError] — the same
  /// contract `ZorphyField.set` and `copyWith` have (zorphy#301). `null` when
  /// this field carries no write bridge.
  final TEntity Function(TEntity entity, Object? value)? setValue;

  /// Creates a field descriptor with optional read/write accessors.
  const ZorphyDescriptorField(this.name, [this.getValue, this.setValue]);
}

/// Reads [field]'s value from [item] through the descriptor's getter.
///
/// A descriptor without a getter cannot be evaluated in memory; this throws a
/// [StateError] naming the field instead of a raw null-check [TypeError] from
/// `field.getValue!`. The query filters and `Sort` share this read, so a
/// getter-less field fails the same way everywhere (zorphy#1574).
TValue readField<TEntity, TValue>(
  ZorphyDescriptorField<TEntity, TValue> field,
  TEntity item,
) {
  final getValue = field.getValue;
  if (getValue == null) {
    throw StateError(
      'Field "${field.name}" has no getValue; it cannot be evaluated in memory.',
    );
  }
  return getValue(item);
}
