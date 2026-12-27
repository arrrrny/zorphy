/// The emitter's static constants and shared emitter instance.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// The marker interface for `@ZorphyEntity` hierarchies, parameterized with
/// the principal-key type.
const String entityBase = 'ZorphyEntityBase';

/// The marker interface for `@ZorphyState` hierarchies.
const String stateBase = 'ZorphyStateBase';

/// The marker interface for `@ZorphyIntent` hierarchies.
const String intentBase = 'ZorphyIntentBase';

/// The marker interface for `@ZorphyValue` hierarchies.
const String valueBase = 'ZorphyValueBase';

/// The wire capability every emitted class carries: it is added to
/// `implements` HERE and seeded into the declared-interface dedupe set, so
/// both must name the exact same interface (#1070).
const String wireCapability = 'ZorphyBoundedWireEncodable';

/// What `toString()` prints in place of a `@ZorphyRedacted()` field's value
/// (zorphy#969).
const String redactedMarker = '<redacted>';

/// The marker interface for `@ZorphyUnion` hierarchies.
///
/// A union lowers to [ArchetypeKind.value], so the archetype alone cannot
/// tell a union from a plain value; [ZorphyNodeIr.isUnion] is what separates
/// them. A consumer bounding `T extends ZorphyUnionBase` must accept a union
/// variant, so the union root and its members carry this marker instead of
/// [valueBase] (#284).
const String unionBase = 'ZorphyUnionBase';

/// The `copyWith` sentinel: an object no caller can pass, so `null` means
/// "clear the field".
const String sentinel = '_sentinel';

/// The distinct private type the sentinel is an instance of. A plain
/// `const Object()` sentinel is canonical-identical to any `const Object()`
/// a caller passes, so `copyWith(field: const Object())` would be read as
/// "keep" instead of "set"; a private class no caller can construct makes
/// the `identical(...)` test reliable.
const String sentinelType = '_ZorphyCopyWithSentinel';

/// The shared emission pipeline (`code_builder` -> `dart_style`).
///
/// The default a [PolymorphicClassEmitter] falls back to when no emitter was
/// injected ([PolymorphicClassEmitter.withEmitter]); being a field keeps a
/// default-constructed emitter `const` while still reusing the pipeline's
/// single formatting path.
final ZorphyEmitter _defaultEmitter = ZorphyEmitter();
