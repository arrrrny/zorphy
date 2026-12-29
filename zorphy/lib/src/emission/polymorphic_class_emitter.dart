/// Emits the Dart 3 class shape of a polymorphic hierarchy (ISSUE-003, #178).
///
/// A resolved [PolymorphicIr] root names the hierarchy; the node's own fields
/// arrive beside it because the IR deliberately carries no field data (a
/// field's declaration belongs to the analyzer element the resolver does not
/// expose). Emission is [Class] specs only — `package:code_builder`, no
/// `StringBuffer` and no `generate*` toggles, per the issue's acceptance gate.
///
/// The emitted shape, straight from the issue:
///
/// ```dart
/// sealed class Notification implements $Notification, ZorphyEntityBase<String> {
///   const Notification();
///   @override
///   String get id;
///   @override
///   DateTime get createdAt;
///   @override
///   String get principalKey => id;
/// }
///
/// final class OrderNotification extends Notification implements $OrderNotification {
///   @override
///   final String id;
///   @override
///   final DateTime createdAt;
///   @override
///   final String orderId;
///
///   const OrderNotification.fromTrusted({
///     required this.id,
///     required this.createdAt,
///     required this.orderId,
///   });
///   // copyWith(), ==, hashCode, toString
/// }
/// ```
///
/// Three rules the emitted code depends on:
///
/// 1. A leaf EXTENDS the nearest sealed ancestor, never the root when an
///    intermediate sits between them — Dart requires the superclass to be the
///    immediate polymorphic neighbour.
/// 2. A leaf IMPLEMENTS every transitive `$Parent` interface, so a consumer
///    holding `EmailNotification` also satisfies `Notification`'s contract.
/// 3. `copyWith` clears a nullable field through the [_sentinel] object:
///    `null` as the argument would be indistinguishable from "keep the
///    current value", which is the bug the sentinel exists to prevent.
library;

import 'package:code_builder/code_builder.dart';
import 'package:logging/logging.dart';

import '../ast/type_ref.dart';
import '../parser/bare_identifier.dart';
import '../parser/polymorphic_ir.dart';
import '../helpers.dart' as helpers;
import '../utils/string_utils.dart';
import 'emission_name_helpers.dart';
import 'emitter.dart';
part 'polymorphic_class_emitter/polymorphic_field.dart';
part 'polymorphic_class_emitter/class_constants.dart';
part 'polymorphic_class_emitter/class_emit_stage.dart';
part 'polymorphic_class_emitter/class_spec_stage.dart';
part 'polymorphic_class_emitter/class_spec_keys.dart';
part 'polymorphic_class_emitter/class_constructors.dart';
part 'polymorphic_class_emitter/class_named_constructors.dart';
part 'polymorphic_class_emitter/class_field_helpers.dart';
part 'polymorphic_class_emitter/variant_factories.dart';
part 'polymorphic_class_emitter/variant_fields.dart';
part 'polymorphic_class_emitter/variant_rewriter.dart';
part 'polymorphic_class_emitter/variant_scanner.dart';
part 'polymorphic_class_emitter/variant_code_helpers.dart';
part 'polymorphic_class_emitter/variant_source_scan.dart';
part 'polymorphic_class_emitter/class_value_members.dart';
part 'polymorphic_class_emitter/class_equality_members.dart';
part 'polymorphic_class_emitter/class_misc_helpers.dart';

/// Non-fatal emission diagnostics (a skipped member or constructor).
///
/// Routed through `package:logging` instead of `print` so a build integration
/// or a test can listen on [Logger.root] and assert them (#1269).
final Logger _log = Logger('zorphy.emission');

/// One declared field of a node: the name, its source type, nullability.
///
/// [type] is the field's type as written in the annotation's class — the
/// `$`-prefixed names are lowered by the emitter the same way every other
/// generator lowers them. [isNullable] is kept separate from [type] so a
/// caller may write `String` + `isNullable: true` without the `?` and still
/// get a nullable parameter in `copyWith`.
final class PolymorphicClassEmitter {
  /// Creates an emitter with the default page width (80) and the default
  /// trailing-commas policy ([TrailingCommas.automate]) at the latest
  /// language version — the historical behavior for direct callers.
  const PolymorphicClassEmitter() : _emitterOverride = null;

  /// Creates an emitter that formats through [emitter], so a composer can
  /// thread the consumer's formatter policy (arrrrny/zorphy#1372). The
  /// configured emitter keeps the default page width; the composer is the only
  /// caller that injects one, with the consumer's trailing-commas/language
  /// version resolved from its package config.
  PolymorphicClassEmitter.withEmitter(ZorphyEmitter emitter)
    : _emitterOverride = emitter;

  /// The injected formatter, or the shared default when none was injected.
  final ZorphyEmitter? _emitterOverride;

  /// The formatter every fragment this emitter produces is formatted with.
  ZorphyEmitter get _emitter => _emitterOverride ?? _defaultEmitter;

  /// Whether [child] can be emitted as a class directly under [parent]
  /// (issue #231).
  ///
  /// A generic parent needs the child to bind ALL of the parent's type
  /// parameters in its `extends` clause, and the IR carries no interface type
  /// arguments — only each node's own declared parameters. The child binds
  /// them with its OWN type parameters positionally, so the arities must
  /// match: `class SliceData<T> extends AsyncSlice<T>` is emittable, while a
  /// non-generic leaf under a generic parent (it would need a concrete
  /// binding the IR never saw) is not and stays pruned. A non-generic parent
  /// takes no arguments, so any child is emittable under it.
  static bool isEmittableChild(ZorphyNodeIr child, ZorphyNodeIr parent) =>
      parent.typeParameters.isEmpty ||
      child.typeParameters.length == parent.typeParameters.length ||
      _isConcreteInstantiation(child, parent);

  /// Whether [child] is a concrete instantiation of the generic [parent]:
  /// non-generic itself, but its recorded super-type binding for [parent]
  /// supplies concrete (non-type-parameter) arguments — an IntBox implementing
  /// Box-of-int under Box-of-a-type-param (#1452). Without the binding recorded
  /// on the node, a non-generic child of a generic parent was pruned with zero
  /// diagnostic.
  static bool _isConcreteInstantiation(ZorphyNodeIr child, ZorphyNodeIr parent) {
    if (child.typeParameters.isNotEmpty) return false;
    final args = child.superTypeArguments[parent.cleanName];
    if (args == null || args.isEmpty) return false;
    if (args.length != parent.typeParameters.length) return false;
    final paramNames = bareParameterNames(parent.typeParameters).toSet();
    return args.every((arg) => !paramNames.contains(arg));
  }

  /// The bare names of [typeParameters] (`T extends num` -> `T`), in order.
  static List<String> bareParameterNames(List<String> typeParameters) => [
    for (final parameter in typeParameters) _bareName(parameter),
  ];

  /// The type-argument list a use-site reference to [node] carries —
  /// `'<T, U>'` for a generic node (its own parameter names, bounds dropped:
  /// a bound is declared once, at the parameter) or `''` for a non-generic
  /// one.
  static String typeArgumentList(ZorphyNodeIr node) =>
      node.typeParameters.isEmpty
      ? ''
      : '<${bareParameterNames(node.typeParameters).join(', ')}>';

  /// The [TypeReference] declaring one type parameter: the name plus its
  /// bound when the declaration carries one (`T extends num`).
  static TypeReference genericParameterSpec(String parameter) {
    final separator = parameter.indexOf(' extends ');
    if (separator == -1) {
      return TypeReference((t) => t.symbol = parameter);
    }
    final name = parameter.substring(0, separator).trim();
    final bound = parameter.substring(separator + ' extends '.length).trim();
    return TypeReference((t) {
      t.symbol = name;
      t.bound = referType(bound);
    });
  }

  /// Whether the type parameter declared as [source] may be used where
  /// [target] is declared: the target's bound must be satisfied by the
  /// source's bound.
  ///
  /// Bounds are compared by subtyping (issue #1452): the old textual equality
  /// refused `int <: num`. [boundSubtype] knows the numeric hierarchy and
  /// generic covariance; anything it does not know falls back to equality, so
  /// an unknown relation still refuses rather than emits an invalid argument.
  static bool typeParameterSatisfies(String source, String target) {
    final targetBound = _boundOf(target);
    if (targetBound == null) return true;
    final sourceBound = _boundOf(source);
    if (sourceBound == null) return false;
    return boundSubtype(sourceBound, targetBound);
  }

  /// Whether [sub] is a [super_] type, by source text: exact equality, the
  /// numeric hierarchy (`int` and `double` are subtypes of `num`, both of
  /// `Object`), and generic covariance (`List` of `int` is a subtype of
  /// `List` of `num`). Bounds are compared without a full type system — the
  /// known relations are the ones the pipeline emits; an unknown relation
  /// refuses (fails closed).
  static bool boundSubtype(String sub, String super_) {
    if (sub == super_) return true;
    const numericSupertypes = <String, List<String>>{
      'int': ['num', 'Object', 'Object?'],
      'double': ['num', 'Object', 'Object?'],
      'num': ['Object', 'Object?'],
    };
    for (final candidate in numericSupertypes[sub] ?? const <String>[]) {
      if (candidate == super_) return true;
    }
    final subOpen = sub.indexOf('<');
    final superOpen = super_.indexOf('<');
    if (subOpen >= 0 && superOpen >= 0) {
      final subBase = sub.substring(0, subOpen).trim();
      final superBase = super_.substring(0, superOpen).trim();
      if (subBase != superBase) return false;
      final subArgs = _splitTypeArgs(sub.substring(subOpen + 1, sub.lastIndexOf('>')));
      final superArgs = _splitTypeArgs(super_.substring(superOpen + 1, super_.lastIndexOf('>')));
      if (subArgs.length != superArgs.length) return false;
      for (var i = 0; i < subArgs.length; i++) {
        if (!boundSubtype(subArgs[i], superArgs[i])) return false;
      }
      return true;
    }
    return false;
  }

  /// Split a type-argument list on top-level commas (one level of nesting is
  /// enough for bounds; a nested generic is compared as its own text).
  static List<String> _splitTypeArgs(String inner) {
    final parts = <String>[];
    final buffer = StringBuffer();
    var depth = 0;
    for (final char in inner.split('')) {
      if (char == '<') depth++;
      if (char == '>') depth--;
      if (char == ',' && depth == 0) {
        parts.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    final last = buffer.toString().trim();
    if (last.isNotEmpty) parts.add(last);
    return parts;
  }

  /// [type] with every identifier in [from] replaced by the name at the same
  /// index in [to] — the positional binding a child's `extends Parent<Own…>`
  /// establishes between the parent's type parameters and its own. The
  /// replacement is one simultaneous pass, so swapped names (`<T, U>` bound
  /// as `<U, T>`) cannot cascade.
  static String substituteTypeParameters(
    String type,
    List<String> from,
    List<String> to,
  ) {
    final mapping = <String, String>{};
    for (var i = 0; i < from.length && i < to.length; i++) {
      if (from[i] != to[i]) mapping[from[i]] = to[i];
    }
    if (mapping.isEmpty) return type;
    return type.replaceAllMapped(
      RegExp('\\b(${mapping.keys.map(RegExp.escape).join('|')})\\b'),
      (match) => mapping[match.group(1)]!,
    );
  }

  /// [field] with its declared type rebound from one scope's type parameters
  /// to another's (see [substituteTypeParameters]). An unchanged type returns
  /// the same instance.
  static PolymorphicField substituteFieldScope(
    PolymorphicField field,
    List<String> from,
    List<String> to,
  ) {
    final substituted = substituteTypeParameters(field.type, from, to);
    if (substituted == field.type) return field;
    return PolymorphicField(
      name: field.name,
      type: substituted,
      isNullable: field.isNullable,
      suppressQuestionMark: field.suppressQuestionMark,
      isRedacted: field.isRedacted,
      constructorDefault: field.constructorDefault,
      staticMemberNames: field.staticMemberNames,
    );
  }

  /// The bound of one type-parameter declaration (`'T extends num'` ->
  /// `'num'`), or `null` when it is unbounded. `dynamic` is no bound at all.
  static String? _boundOf(String parameter) {
    final separator = parameter.indexOf(' extends ');
    if (separator == -1) return null;
    final bound = parameter.substring(separator + ' extends '.length).trim();
    return bound == 'dynamic' ? null : bound;
  }

  /// Every emittable concrete leaf at or below [node], depth-first in
  /// declaration order — the arm set of the matcher emitter and the
  /// source/target set of the morphing emitter.
  ///
  /// A child failing [isEmittableChild] is pruned WITH its subtree (its
  /// parent class is not emitted, so nothing below it can be named either) —
  /// the same rule the class-emission walk applies, kept here so the matcher
  /// and the class emitter can never disagree about what was emitted.
  static List<ZorphyNodeIr> emittableLeaves(ZorphyNodeIr node) {
    final leaves = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      if (current.isConcreteLeaf) {
        leaves.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        if (!isEmittableChild(child, current)) continue;
        walk(child);
      }
    }

    walk(node);
    return leaves;
  }

  /// The spec's declared default [code], lowered into generated-library
  /// scope, or `null` when the generated class cannot resolve it.
  ///
  /// [code] is raw source from the spec's constructor (`const <$Child>[]`,
  /// `fallback`, `Tier.pro`). It is spliced into the generated class, which:
  ///  * does not re-declare the spec's own static members, so a bare
  ///    identifier naming one ([staticMemberNames]) is refused;
  ///  * generates `Child`, never `$Child`, so a `$`-prefixed reference in TYPE
  ///    position is lowered by the same token-aware rewrite every spliced
  ///    fragment gets;
  ///  * cannot prove that a `$`-prefixed reference in CALL or member position
  ///    ([archetypeMemberReference]) resolves — whether the other class got a
  ///    mirrored constructor is a decision for that class — so it is refused.
  ///
  /// Refusing is the conservative outcome: the parameter keeps the shape it
  /// has without a default (required, or nullable-optional), never a default
  /// that fails to compile.
  static String? portableConstructorDefault(
    String? code, {
    required String selfLowered,
    required Set<String> staticMemberNames,
  }) {
    if (code == null) return null;
    if (_referencesOwnStatic(code, selfLowered, staticMemberNames)) {
      return null;
    }
    // The pattern is checked over CODE only: `$Tier.` inside `r'$Tier.'` is a
    // string's contents, not an archetype reference (review finding on #1022).
    if (archetypeMemberReference.hasMatch(_codeOnly(code))) return null;
    return _rewriteVariants(code);
  }

  /// `dynamic` admits null at the type level even though the source `?` is
  /// absent, so `copyWith` must give it the sentinel three-way semantics — an
  /// explicit `null` clears, an omitted argument keeps (#433 review).
  static bool isDynamicField(PolymorphicField field) =>
      !field.isNullable && field.type.trim() == 'dynamic';
}
