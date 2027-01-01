/// Minimal structural-equality helpers used by the patch and boundary types.
///
/// These replace `package:collection`'s `ListEquality` / `MapEquality` so
/// `zorphy_annotation` carries no `collection` dependency (issue #233, the
/// #176 zero-dependency gate). Only the deep list/map equality the v3 surface
/// needs is implemented; the semantics match `package:collection` for the
/// `Object?` element types used here.
library;

import 'archetype_bases.dart';

part 'equality/collections.dart';
part 'equality/core.dart';
part 'equality/hash.dart';
