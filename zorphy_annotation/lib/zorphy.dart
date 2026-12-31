// The v3 archetype surface is the only class annotation API. The legacy
// `@Zorphy` / `@Zorphy2` / `ZorphyPreset` / `generate*` surface was removed
// after the v3 migration gate (issue #233).
//
// `package:meta` is re-exported because the v2 annotation package did, and a
// consumer that imported `@protected` / `@immutable` / `@visibleForTesting`
// through `zorphy_annotation` must keep compiling after `migrate_v3` (zorphy
// #274). The single documented import resolves these annotations again.
//
// The deprecated members are hidden: re-exporting them advertises an API
// `package:meta` itself tells callers not to use (`alwaysThrows`, `checked`,
// `required`/`Required`, `virtual`), and `dart analyze` flags every use of a
// re-exported deprecated symbol in a consumer's migrated code (issue #1113).
export 'package:meta/meta.dart'
    hide alwaysThrows, checked, required, Required, virtual;

export 'src/archetypes.dart';
export 'src/archetype_bases.dart';
export 'src/equality.dart';
export 'src/patch.dart' hide zorphyPointerToken;
export 'src/boundary.dart';
export 'src/patch_wire.dart';
export 'src/lens.dart';

export 'src/patch_base.dart';
export 'src/zorphy_entity_descriptor.dart';
export 'src/zorphy_intent_descriptor.dart';
export 'src/zorphy_field.dart';
export 'src/zorphy_query_predicates.dart';
export 'src/zorphy_wire_mode.dart';
export 'src/query/field.dart';
export 'src/query/filter.dart';
export 'src/query/sort.dart';
export 'src/query/query_iterables.dart';
