# Migrating from Zorphy v2 to v3

Zorphy 3.0.0 is a breaking major. It drops every legacy preset and `generate*`
toggle and unifies all five zero-preset archetypes — `@ZorphyEntity`,
`@ZorphyValue`, `@ZorphyUnion`, `@ZorphyState`, `@ZorphyIntent`. This document
is the single home for the v2 → v3 comparison: the README and the website keep
only pure v3 syntax, and every "what the v2 API did" note lives here.

> **Never hand-edit v2 annotations to migrate.** Bump `zorphy` and
> `zorphy_annotation` to `^3.0.0` (they move in lockstep), run `dart pub get`,
> then run the bundled `migrate_v3` codemod. The `migrate_v3` executable ships
> with 3.0, not with 2.x.

## v2 → v3 at a glance

| v2 (removed) | v3 (replacement) |
| --- | --- |
| `@Zorphy(...)` / `@Zorphy2(...)` on an `id`-bearing class | `@ZorphyEntity(principalKey: #id)` |
| `@Zorphy(...)` on an `id`-less class | `@ZorphyValue()` |
| `@ZorphySealed(...)` / `$$Base` sealed roots | `@ZorphyUnion()` (closed) / `@ZorphyState()` (composed) |
| every `preset:` / `generate*` argument (`generateJson`, `generatePatch`, `generateCompareTo`, `generateFilter`, `generateCopyWithFn`, `explicitSubTypes`, `nonSealed`, `hidePublicConstructor`, …) | deleted — an archetype names what the class IS; polymorphism is `discriminator` + `explicitSubTypes` on the annotation |
| `copyWith(...)` / `copyWithField(...)` / `copyWithFn(...)` | an entity or state root gets `ZorphyPatch` — `EntityPatch.diff(before, after).apply(target)`; an id-less `@ZorphyValue` keeps `copyWith` (no patch is generated for a value class) |
| `toJson()` / `fromJson()` / `toJsonLean()` | `toWire()` / `fromWire()` (the v3 wire codecs). A non-generic class also keeps `toJson` / `fromJson` compatibility aliases over the wire codec; `fromJson` returns a `ZorphyBoundaryResult<T>`, a different contract from the v2 thrown-or-value `fromJson` |
| `<Entity>Patch.create()..withX(...)` + `patchWith<Entity>(...)` | `<Entity>Patch.diff(before, after)` + `patch.apply(target)` (`compose` / `invert` / `changedPaths` for three-way sync) |
| `compareTo<Entity>(other)` | `<Entity>.descriptor` + `Field<E, T>` selectors (`ProductFields`-style) and the patch `changedPaths` / `conflictingPaths` |
| `Entity.descriptor` (implicit) | `Entity.descriptor` — a reflection-free `ZorphyEntityDescriptor<T>` (`principalKeyField`, `fields`) |
| hand-written `part '*.zorphy.dart';` + per-file `<file>.zorphy.dart` | one colocated `<library>.zorphy.dart` part beside the source (a plain `build_to: source` output, never an `_br_/` mirror); you restore the `part` directive, `build_runner` writes the part body |
| `dart run build_runner build --delete-conflicting-outputs` | `dart run build_runner build` (the flag was removed in build_runner 2.17) |

## Side-by-side with the v2 surface

These comparisons are kept here, not in the README, so the README and website
stay pure v3.

### Partial updates

v2 expressed a partial update with `copyWith` / `copyWithField`:

```dart
// v2 (removed)
final olderUser = user.copyWith(age: 31);
user.copyWith(address: user.address.copyWith(city: 'Berlin'));
```

v3 expresses the same change as a patch — diff two instances, then apply:

```dart
// v3
final patch = UserPatch.diff(user, User.fromTrusted(id: user.id, name: user.name, age: 31));
final updated = patch.apply(user);

// nested — the patch carries a nested AddressPatch
final profilePatch = ProfilePatch.diff(before, after);
final next = profilePatch.apply(profile);
```

### Serialization

v2 generated JSON codecs (`toJson` / `fromJson`). v3 generates wire codecs
(`toWire` / `fromWire`); `fromWire` validates untrusted data at a trust
boundary and returns a `ZorphyBoundaryResult<T>` instead of throwing:

```dart
// v3
final wire = user.toWire();
final result = User.fromWire(wire); // ZorphyBoundaryResult<User>
final user2 = result.getOrThrow();
```

## Codemod

```bash
dart run zorphy:migrate_v3 <path>          # dry-run preview
dart run zorphy:migrate_v3 <path> --apply  # rewrite in place
```

It strips every `preset:` / `generate*` argument and emits the zero-preset v3
archetypes plus the `fromWire` / `toWire` codecs. After migrating:

1. Delete the 2.x per-class `<file>.zorphy.dart` files and any hand-written
   `part '*.zorphy.dart';` line. The v3 builder writes one colocated
   `<library>.zorphy.dart` part beside the source but does **not** insert the
   `part` directive for you — restore a `part '<library>.zorphy.dart';` line
   in the library file, then regenerate.
2. Run `dart run build_runner build` to regenerate the shared part.

The v3 wire codecs (`fromWire` / `toWire`) replace the legacy
`fromJson` / `toJson`; generated output emits no standalone JSON codec, only
the `toJson` / `fromJson` compatibility aliases a non-generic class keeps over
the wire codec.

## From Morphy

Zorphy is also designed for easy migration from Morphy:

1. Replace `@Morphy` with the appropriate v3 archetype.
2. Replace the `morphy_annotation` dependency with `zorphy_annotation`.
3. Replace the `zikzak_morphy` dependency with `zorphy`.
4. Run `dart run build_runner clean`.
5. Run `dart run build_runner build`.
