import 'package:code_builder/code_builder.dart';
import 'package:zorphy_annotation/zorphy.dart' show ZorphyPatchWire;

import '../ast/type_ref.dart';
import '../common/name_type.dart';
import '../emission/emitter.dart';
import '../helpers.dart' as helpers;
import 'emission_name_helpers.dart';
import 'wire_emission_helpers.dart';

part 'polymorphic_patch_emitter/member_stage.dart';
part 'polymorphic_patch_emitter/member_stage_apply.dart';
part 'polymorphic_patch_emitter/member_stage_envelope.dart';
part 'polymorphic_patch_emitter/emit_stage.dart';
part 'polymorphic_patch_emitter/class_builders.dart';
part 'polymorphic_patch_emitter/subtype_stage.dart';
part 'polymorphic_patch_emitter/method_helpers.dart';
part 'polymorphic_patch_emitter/wire_stage.dart';
part 'polymorphic_patch_emitter/wire_stage_encode.dart';

/// Emits the polymorphic patch surface for a sealed hierarchy (ISSUE-009).
///
/// A polymorphic root (`abstract class $$Notification`) gets no patch from
/// legacy emitter: the root is abstract, so `PatchClassGenerator` returns
/// early. A caller holding a heterogeneous `List<Notification>` therefore
/// cannot apply a shared-field update (`markAllRead`) without downcasting every
/// element first.
///
/// This emitter closes the gap with:
///
/// * [emitRoot] — the surface the issue names:
///   - `sealed class <Root>Patch implements ZorphyPatch<<Root>>`, declaring the
///     root's shared fields as [PatchValue] getters, and
///   - `<Root>SharedPatch`, the concrete patch the const `.shared(...)` factory
///     redirects to. Its `apply` dispatches on the target's runtime type and
///     delegates to that subtype's own patch, so one shared update reaches
///     every concrete subtype while preserving each element's type.
/// * [emitSubtypePatch] — the concrete `<Subtype>Patch`, which extends the root
///   patch and narrows `apply` to its own entity.
///
/// ## Why subtypes extend rather than implement two patch interfaces
///
/// The issue's sketch has `<Subtype>Patch implements <Root>Patch, ZorphyPatch<<Subtype>>`. That is not expressible in Dart: a class gets one
/// signature per member name, and those two interfaces demand different ones
/// (`compose(ZorphyPatch<Root>)` vs `compose(ZorphyPatch<Subtype>)`), while
/// `ZorphyPatch` uses its type parameter in both parameter and return
/// position, so the two instantiations are unrelated types.
///
/// Extending the root patch keeps the property the issue is after — a mixed
/// collection holds every subtype's patch behind `<Root>Patch`, and one shared
/// update applies to all of it — and the subtype still narrows `apply`:
///
/// * the return type narrows covariantly (`OrderNotification` is a
///   `Notification`), and
/// * the parameter narrows via `covariant` (legal for overrides), so applying
///   an `OrderNotificationPatch` to a `PriceDropNotification` fails with a
///   `TypeError` at the call rather than silently skipping the element — the
///   loud failure a bulk update needs, since a silently skipped element in a
///   mixed collection is data loss nobody sees.
///
/// ## The `copyWith` contract a patch relies on
///
/// Every emitted `apply` rebuilds its target through the entity's own
/// `copyWith`, passing `field.isUnchanged ? target.field : field.valueOrNull`.
/// That is the correct call for a patch — `valueOrNull` is `null` only for a
/// deliberate [PatchValue.set(null)] — but the guarantee "a nullable field can
/// be cleared" holds only when that `copyWith` can tell an explicit `null`
/// apart from an omitted argument. A `copyWith` written as
/// `readAt: readAt ?? this.readAt` cannot: it treats a deliberate clear as
/// "keep the current value" and the update is silently dropped.
///
/// The entity-side contract is therefore:
///
/// * an **omitted** argument keeps the current value, and
/// * an argument passed as `null` **clears** the field.
///
/// A `copyWith` that satisfies it uses a sentinel default for its nullable
/// parameters (`Object? readAt = _unset`) instead of `T? readAt` with `??`.
/// See the runtime fixture `test/runtime/fixtures/notification.dart` for the
/// shape, and `polymorphic_patch_test.dart` for the clearing cases.
///
/// Everything is assembled as [Spec] objects and formatted by [ZorphyEmitter]:
/// no source text is concatenated here, matching legacy emitter.
class PolymorphicPatchEmitter {
  /// Creates an emitter.
  ///
  /// [nodeTypes] names every Zorphy node the generated library declares a
  /// codec for (`<Name>.fromWire` / `<Name>.toWire`). A field of one of those
  /// types travels as its own wire map, exactly like the entity boundary
  /// codec, so the patch decodes it through `fromWire` and encodes it through
  /// `toWire` instead of treating it as an atomic live instance (zorphy#1035).
  /// The default is empty: a caller with no hierarchy (the golden suites)
  /// keeps the scalar `is`-test behavior.
  const PolymorphicPatchEmitter({this.nodeTypes = const {}})
    : _emitterOverride = null;

  /// Creates an emitter that formats through [emitter], so a composer can
  /// thread the consumer's formatter policy (arrrrny/zorphy#1372).
  PolymorphicPatchEmitter.withEmitter(
    ZorphyEmitter emitter, {
    this.nodeTypes = const {},
  }) : _emitterOverride = emitter;

  /// The injected formatter, or the shared default when none was injected.
  final ZorphyEmitter? _emitterOverride;

  /// The Zorphy node type names that carry a boundary codec in this library.
  final Set<String> nodeTypes;

  /// The name of the `apply` member — narrowed on subtypes.
  static const String applyMethodName = 'apply';

  /// The const factory that builds a root-typed update.
  static const String sharedConstructorName = 'shared';

  /// Suffix of the concrete class [sharedConstructorName] redirects to.
  static const String sharedPatchSuffix = 'SharedPatch';

  /// The formatter every patch fragment is formatted with.
  ZorphyEmitter get _emitter => _emitterOverride ?? ZorphyEmitter.shared;

  /// Formats each spec individually and joins them.
  ///
  /// [ZorphyEmitter.emitSpecs] formats only when it receives a single spec and
  /// otherwise hands the specs through unformatted, so a multi-class emission
  /// (root + shared) goes out one formatted class at a time.
  String _emit(List<Spec> specs) => specs
      .map((spec) => _emitter.emitSpecs([spec]).trim())
      .where((source) => source.isNotEmpty)
      .join('\n\n');
}
