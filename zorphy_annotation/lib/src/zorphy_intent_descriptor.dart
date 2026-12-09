import 'archetype_bases.dart';
import 'boundary.dart';

/// A reflection-free, generic runtime seam over a generated `@ZorphyIntent`.
///
/// `@ZorphyIntent(replaySafe: …)` is a REQUIRED annotation argument — every
/// intent has to make the replay-safety decision explicit — but before #844
/// that decision never reached the runtime: a registration site
/// (`ZfaSupervisor.registerUseCase(replaySafe: bool)`) made it a SECOND time by
/// hand, and the durable intent name was `intent.runtimeType.toString()`, which
/// is neither AOT-stable across minification nor a declared wire contract.
///
/// The code generator therefore emits, on every `@ZorphyIntent` class and every
/// subtype of an intent hierarchy,
///
/// ```dart
/// static const ZorphyIntentDescriptor<RefreshIntent> descriptor =
///     _RefreshIntentDescriptor();
/// ```
///
/// so a container that never names the concrete type reads the DECLARED
/// contract instead of re-deciding it ([replaySafe], [intentName]) or inferring
/// it from the type object. Like `ZorphyEntityDescriptor`, the emitted class is
/// `const`-constructible: [descriptor] is a `static const`, so registration
/// costs no allocation and stays AOT-friendly.
///
/// [I] is the intent node the descriptor belongs to. For a sealed root it is the
/// root, and [fromWire] dispatches to the concrete leaf the payload names — the
/// same static the generated class exposes, not a second decoder.
abstract interface class ZorphyIntentDescriptor<I extends ZorphyIntentBase> {
  /// The DECLARED wire name of the intent, e.g. `'refresh_listings'`.
  ///
  /// Derived from the class name unless `@ZorphyIntent(name: …)` overrode it,
  /// and identical to the discriminator value the intent writes on the wire —
  /// one value, so a journal entry and a payload can never name the intent
  /// differently.
  String get intentName;

  /// Whether replaying this intent is side-effect-safe — the annotation's own
  /// `replaySafe`, resolved per leaf exactly as the generated instance getter
  /// resolves it.
  bool get replaySafe;

  /// The wire field carrying the subtype tag during polymorphic dispatch.
  String get discriminator;

  /// Decodes [raw] at the trust boundary — the generic seam over the generated
  /// static `fromWire`, which never leaks a raw [TypeError]/[CastError].
  ///
  /// A payload naming an unknown discriminator is a
  /// [BoundaryErr] — the same answer the static gives for the same map.
  ZorphyBoundaryResult<I> fromWire(Map<String, Object?> raw);
}
