import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'v3_archetypes.zorphy.dart';

// Issue #223 e2e fixture: one class per v3 archetype, declared the way a real
// consumer declares them (abstract `$`-prefixed declarations; the generated
// classes drop the prefix). The production builder must turn every one of
// these into its archetype's surface in the shared part.

// ── @ZorphyEntity — an aggregate root with identity + one leaf ──────────────
@ZorphyEntity(principalKey: #id)
abstract class $Notification {
  String get id;
  String get title;
}

@ZorphyEntity()
abstract class $OrderNotification implements $Notification {
  String get orderId;
}

// ── @ZorphyEntity — COMPOSITE principal key (issue #843) ────────────────────
// A product identity is `(sellerId, sku)`, declared as an ORDERED list. `sku`
// is nullable on purpose: a partially known identity is what the generated
// `validateKey` reports as a `FieldViolation`, so the fixture exercises both
// outcomes of the guard.
@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $CatalogItem {
  String get sellerId;
  String? get sku;
  String get title;
}

// ── @ZorphyEntity — standalone, no hierarchy ────────────────────────────────
@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
  String get name;
}

// ── @ZorphyEntity — three levels: root → abstract intermediate → leaf ───────
@ZorphyEntity(principalKey: #id)
abstract class $Event {
  String get id;
}

@ZorphyEntity()
abstract class $SystemEvent implements $Event {
  String get source;
}

@ZorphyEntity()
abstract class $DeployEvent implements $SystemEvent {
  String get version;
}

// ── @ZorphyState — a sealed state hierarchy ─────────────────────────────────
@ZorphyState()
abstract class $UiState {
  String get label;
}

@ZorphyState()
abstract class $ReadyState implements $UiState {
  String get detail;
}

// ── @ZorphyUnion — a closed union with factory variants ─────────────────────
// Union variants must be CONCRETE and implement the union root: a redirecting
// factory cannot target an abstract class, and its target must be a subtype
// of the union.
// #region union
@ZorphyUnion()
abstract class $AsyncStatus {
  factory $AsyncStatus.loading() = $Loading;
  factory $AsyncStatus.ready(String value) = $Ready;
}

@ZorphyValue()
class $Loading implements $AsyncStatus {
  const $Loading();
}

@ZorphyValue()
class $Ready implements $AsyncStatus {
  final String value;

  const $Ready(this.value);
}
// #endregion union

// ── @ZorphyIntent — a replay-safe command envelope ──────────────────────────
@ZorphyIntent(replaySafe: true)
abstract class $InspectProductIntent {
  String get productId;
}

// ── @ZorphyIntent — a polymorphic hierarchy (#232) ──────────────────────────
// The issue's acceptance gate needs real build_runner output for the
// discriminator dispatch: a sealed intent root, two leaves with their own
// replaySafe decisions, and the MockData rotation across them.
@ZorphyIntent(replaySafe: false)
abstract class $CartIntent {
  String get cartId;
}

@ZorphyIntent(replaySafe: true)
abstract class $AddToCartIntent implements $CartIntent {
  String get sku;
}

@ZorphyIntent(replaySafe: false)
abstract class $RemoveFromCartIntent implements $CartIntent {
  String get reason;
}

// ── @ZorphyIntent — a generic leaf under the sealed root (#998) ──────────────
// The leaf's descriptor binds `T` from its decoder map, and the root's
// `fromWireWith` routes to it by discriminator: the wire tag selects it even
// though the static dispatch prunes every generic leaf.
@ZorphyIntent(replaySafe: true)
abstract class $BulkAddToCartIntent<T> implements $CartIntent {
  int get count;
}

// ── @ZorphyEntity — carries an intent-valued field (#232) ───────────────────
// The entity codec must decode `pending` through `$CartIntent`'s own
// `fromWire` instead of treating it as an unvalidated raw wire value.
@ZorphyEntity(principalKey: #id)
abstract class $CheckoutSession {
  String get id;
  $CartIntent? get pending;
}

// ── @ZorphyValue — an immutable value object, no identity ───────────────────
// The issue's own reproduction shape.
// #region value
@ZorphyValue()
abstract class $Greeting {
  String get message;
}
// #endregion value

// ── Issue #231 — generic union hierarchy (the #179 acceptance shape) ────────
// The v3 composer must carry the type argument through the union classes,
// their leaves and the matcher/morphing extensions.
// #region generic
@ZorphyUnion()
abstract class $AsyncSlice<T> {
  String get source;
}

@ZorphyValue()
abstract class $SliceData<T> implements $AsyncSlice<T> {
  T get value;
}

@ZorphyValue()
abstract class $SliceLoading<T> implements $AsyncSlice<T> {}
// #endregion generic

// ── Issue #231 — bounded-generic variant ────────────────────────────────────
@ZorphyUnion()
abstract class $BoundedSlice<T extends num> {
  String get source;
}

@ZorphyValue()
abstract class $BoundedData<T extends num> implements $BoundedSlice<T> {
  T get value;
}

@ZorphyValue()
abstract class $BoundedLoading<T extends num> implements $BoundedSlice<T> {}

// ── Issue #231 — entity sibling pair for reference-preserving morphing ──────
@ZorphyEntity(principalKey: #id)
abstract class $Task {
  String get id;
  DateTime get createdAt;
  List<String> get tags;
}

@ZorphyEntity()
abstract class $OpenTask implements $Task {
  String get assignee;
}

@ZorphyEntity()
abstract class $DoneTask implements $Task {
  String get result;
}

// ── @ZorphyValue — a nested value the pointer resolver descends into ─────────
@ZorphyValue()
abstract class $EditDraft {
  String get title;
  double get price;
}

// ── @ZorphyState — a state carrying a nested value (/editDraft/price) ────────
@ZorphyState()
abstract class $ProductUiState {
  $EditDraft get editDraft;
  int get selectedTab;
}

// ── @ZorphyState — a three-level hierarchy with a SIBLING leaf ───────────────
// `mode` is subtype-only (the interactive branch), `label` belongs to the button
// and `text` to the text node, so resolving a segment a receiver does not carry
// answers null instead of throwing — the safe-dispatch acceptance case.
@ZorphyState()
abstract class $UiNode {
  String get contractId;
}

@ZorphyState()
abstract class $InteractiveUiNode implements $UiNode {
  String get mode;
}

@ZorphyState()
abstract class $ZfaButtonNode implements $InteractiveUiNode {
  String get label;
}

@ZorphyState()
abstract class $ZfaTextNode implements $UiNode {
  String get text;
}
