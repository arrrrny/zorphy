/// Represents a field in a Zorphy entity [TEntity] with value type [TValue].
/// Used for type-safe query construction and runtime evaluation.
class Field<TEntity, TValue> {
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
  const Field(this.name, [this.getValue, this.setValue]);
}

<<<<<<< HEAD
=======
/// Reads [field]'s value from [item] through the descriptor's getter.
///
/// A descriptor without a getter cannot be evaluated in memory; this throws a
/// [StateError] naming the field instead of a raw null-check [TypeError] from
/// `field.getValue!`. The query filters and `Sort` share this read, so a
/// getter-less field fails the same way everywhere (zorphy#1574).
TValue readField<TEntity, TValue>(Field<TEntity, TValue> field, TEntity item) {
  final getValue = field.getValue;
  if (getValue == null) {
    throw StateError(
      'Field "${field.name}" has no getValue; it cannot be evaluated in memory.',
    );
  }
  return getValue(item);
}

>>>>>>> origin/master
/// The descriptor-facing name for [Field] that generated code emits.
///
/// A generated `.zorphy.dart` part is directive-free: it can only name symbols
/// its owning library imports. When that library imports only
/// `package:zuraffa_core/zuraffa_core.dart`, the `Field` name is not in scope —
/// zuraffa_core 8.0.0-dev.72 re-exports zorphy_annotation with `hide Field`
/// (issue #2618, avoiding a `code_builder.Field` collision) — so an emitter
/// that spelled bare `Field` failed to compile (issue #1667). This alias has a
/// different name, so it survives that `hide`, and it is the SAME type as
/// [Field] (a typedef), so interfaces, `List<Field<…>>` uses and runtime
/// behaviour are unchanged. Emitters emit [ZorphyDescriptorField] instead of
/// bare [Field]; consumers holding a descriptor see the identical type.
typedef ZorphyDescriptorField<TEntity, TValue> = Field<TEntity, TValue>;
