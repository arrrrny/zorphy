/// The unified polymorphic IR for Zorphy v3.0.0 (ISSUE-002, #177).
///
/// Every parsed declaration — annotated with `@ZorphyEntity`,
/// `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent` or `@ZorphyValue` — lowers
/// to exactly one [ZorphyNodeIr]. A polymorphic hierarchy is the tree of those
/// nodes: one [PolymorphicIr] per library set, with one or more sealed roots.
///
/// `@ZorphyUnion` does NOT get a representation of its own: its factory
/// variants lower into the same [ZorphyNodeIr] shape as an `implements
/// $Parent` hierarchy, so every downstream emitter reads one structure. The
/// issue's acceptance criterion — "both forms produce identical
/// `PolymorphicIr` structures" — is a property of this file.
///
/// Nothing here emits code or mutates elements: the IR is pure data, built by
/// `HierarchyResolver`. Emission lives in the `code_builder` layer.
library;

import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The archetype a node was declared with.

part 'polymorphic_ir/archetype_kind.dart';
part 'polymorphic_ir/diagnostic.dart';
part 'polymorphic_ir/field_ir.dart';
part 'polymorphic_ir/variant_factory_ir.dart';
part 'polymorphic_ir/user_member_ir.dart';
part 'polymorphic_ir/index_ir.dart';
part 'polymorphic_ir/node_ir.dart';
part 'polymorphic_ir/library_ir.dart';

/// Sentinel for `copyWith`'s nullable parameters: lets `null` mean "clear to
/// null" rather than "keep the current value".
const Object _unset = Object();
