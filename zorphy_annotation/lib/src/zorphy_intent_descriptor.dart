import 'archetype_bases.dart';
import 'boundary.dart';
import 'zorphy_entity_descriptor.dart';

/// A reflection-free, generic runtime seam over a generated `@ZorphyIntent`.
///
/// The sibling of `ZorphyEntityDescriptor` for the intent family (zorphy#844).
/// An intent's replay contract — its durable name, its replay-safety decision
/// and its decode — was declared once on the annotation and made a SECOND time,
/// by hand, at the runtime registration site (`ZfaSupervisor.registerUseCase`),
/// so the two could disagree. The generator emits one
/// `static const <Intent>descriptor = _<Intent>Descriptor._();` on every
/// `@ZorphyIntent` class (the sealed root, every abstract intermediate and every
/// concrete leaf), and a runtime reads the single source of truth off it.
///
/// Two registry-name exceptions are explicit: a payload declaring its own
/// `descriptor` field moves the registry field to `intentDescriptor`, and a
/// payload declaring both `descriptor` and `intentDescriptor` gets neither the
/// registry field nor the descriptor class — the access pattern below does not
/// apply to those payloads.
///
/// [I] is the node's OWN generated type, so [fromWire] re-types onto the node's
/// contract: a sealed root's descriptor dispatches on the discriminator and
/// returns the leaf it decoded, exactly as the root's static `fromWire` does.
abstract interface class ZorphyIntentDescriptor<I extends ZorphyIntentBase>
    implements ZorphyWireDescriptor<I> {
  /// The intent's declared wire/identity name — `@ZorphyIntent(name: ...)`, or
  /// the generated class name when the annotation sets none.
  ///
  /// This is the AOT-stable replacement for `runtimeType.toString()` on the
  /// identity path: it survives obfuscation and minification, and it is a
  /// declared contract rather than an artefact of the class name.
  String get intentName;

  /// Whether replaying this intent is side-effect-safe — the annotation's
  /// resolved decision, read from one place instead of restated at runtime.
  /// A leaf that overrides the root's baseline answers its own value.
  bool get replaySafe;

  /// The wire field carrying the subtype tag during polymorphic dispatch
  /// (`'kind'` unless the hierarchy declares another).
  String get discriminator;

  /// Decodes [raw] at the trust boundary — the generic seam over the generated
  /// static `fromWire`, which never leaks a raw [TypeError]/[CastError].
  @override
  ZorphyBoundaryResult<I> fromWire(Map<String, Object?> raw);

  /// Decodes [raw] carrying one decoder per type parameter of a generic intent
  /// (zorphy#998).
  ///
  /// A generic leaf's generated static `fromWire` takes one decoder per type
  /// parameter (ZRP-009, #272), which a descriptor's zero-argument [fromWire]
  /// cannot supply. [decoders] is keyed by the type parameter's [Type] (the key
  /// a `descriptorFor<T>(decodeT: ...)` factory binds), so a consumer binds the
  /// decoders once and hands the bound descriptor to the kernel.
  ///
  /// [fromWire] delegates to this method with an empty map. A type parameter
  /// with no entry in [decoders] is a [BoundaryErr] naming that parameter,
  /// never a throw.
  ZorphyBoundaryResult<I> fromWireWith(
    Map<String, Object?> raw,
    Map<Type, Object? Function(Object?)> decoders,
  );
}
