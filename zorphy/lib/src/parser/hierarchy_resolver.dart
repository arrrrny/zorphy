/// Builds a [PolymorphicIr] from resolved analyzer elements (ISSUE-002, #177).
///
/// The resolver is the ONE place that walks `implements $Parent` links, so
/// every entry point — a single library or a set of libraries — produces the
/// same graph shape:
///
/// 1. collect every archetype-annotated class ([ArchetypeParser]);
/// 2. lower `@ZorphyUnion` factories into synthetic concrete leaves;
/// 3. wire `superTypes` / `directSubTypes` transitively;
/// 4. resolve the inherited `principalKey`, `discriminatorKey` and per-leaf
///    `replaySafe`;
/// 5. report ZORPHY_E001..E003.
///
/// Nothing is emitted and no element is mutated: the result is pure data that
/// the `code_builder` emitters (ISSUE-003 onward) consume.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/scope.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/exception/exception.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

import '../utils/naming_utils.dart';
import 'bare_identifier.dart';
import '../lints/no_bool_flags_lint.dart';
import '../canonical_json.dart';
import 'archetype_parser.dart';
import 'declared_type_text.dart';
import 'polymorphic_ir.dart';

part 'hierarchy_resolver/node_reader.dart';
part 'hierarchy_resolver/node_reader_fields.dart';
part 'hierarchy_resolver/node_reader_types.dart';
part 'hierarchy_resolver/node_reader_wire_types.dart';
part 'hierarchy_resolver/resolve_phases.dart';
part 'hierarchy_resolver/resolve_finalize.dart';
part 'hierarchy_resolver/resolver_graph_checks.dart';
part 'hierarchy_resolver/resolver_type_helpers.dart';
part 'hierarchy_resolver/resolver_value_helpers.dart';

/// One declaration being resolved: the element it came from and the node
/// built for it.
///
/// The element never leaves the resolver — it is carried here so the graph
/// can be keyed by ELEMENT (two libraries may declare same-named classes)
/// while the public IR exposes names only.
final class _Declaration {
  _Declaration(this.element, this.node, this.declaration);

  final ClassElement element;
  final ZorphyNodeIr node;

  /// The parsed annotation, kept so the parent phase can read
  /// `explicitSubTypes` (issue #1448) — the node IR does not carry it.
  final ArchetypeDeclaration declaration;
}

/// Builds [PolymorphicIr] graphs from analyzer elements.
final class HierarchyResolver {
  const HierarchyResolver._();

  /// Resolves one library.
  static PolymorphicIr resolveLibrary(LibraryElement library) =>
      resolveLibraries([library]);

  /// Resolves the hierarchy [element] heads, as its own graph.
  static PolymorphicIr resolveClass(ClassElement element) =>
      resolveLibraries([element.library]);

  /// Resolves a set of libraries as ONE graph, so a subtype declared in a
  /// second library joins the root declared in the first (the cross-library
  /// shape issue #142 established must keep working).
  static PolymorphicIr resolveLibraries(
    Iterable<LibraryElement> libraries, {
    Map<LibraryElement, ArchetypeLibraryIr>? parsedLibraries,
  }) {
    final declarations = <ClassElement, _Declaration>{};
    final unionVariants = <ClassElement, ClassElement>{};
    // Collected from the first declaration on: `_declaredInterfaces` reports a
    // generic interface it had to drop while building each node.
    final diagnostics = <ZorphyDiagnostic>[];

    for (final library in libraries) {
      final parsed =
          parsedLibraries?[library] ?? ArchetypeParser.parseLibrary(library);
      for (final (element, declaration) in parsed.declarations) {
        declarations.putIfAbsent(
          element,
          () => _Declaration(
            element,
            _nodeFor(
              element,
              declaration,
              isSyntheticLeaf: false,
              diagnostics: diagnostics,
            ),
            declaration,
          ),
        );
        if (!declaration.isUnion) continue;

        for (final variant in ArchetypeParser.unionVariants(element)) {
          unionVariants.putIfAbsent(variant, () => element);
          // A union variant IS a leaf of the union's hierarchy even when the
          // variant class carries no archetype annotation of its own.
          final syntheticLeaf = ArchetypeDeclaration(
            archetype: ZorphyArchetype.value,
            isUnion: false,
            discriminator: declaration.discriminator,
            replaySafe: null,
            explicitSubTypes: const <ClassElement>[],
          );
          declarations.putIfAbsent(
            variant,
            () => _Declaration(
              variant,
              _nodeFor(
                variant,
                syntheticLeaf,
                isSyntheticLeaf: true,
                diagnostics: diagnostics,
              ),
              syntheticLeaf,
            ),
          );
        }
      }
    }

    if (declarations.isEmpty) return PolymorphicIr.empty;

    // Phase 1 — the parent/child edges (issue #1448).
    //
    // The old walk took only the NEAREST archetype supertype and dropped
    // everything else silently. Three things are explicit declarations and
    // must be honoured here:
    //  * a parent's `explicitSubTypes` names its children even when they do
    //    not `implements` it in source — register those edges (and refuse an
    //    entry that cannot be wired);
    //  * a SECOND disjoint archetype ancestor (a diamond or mixed archetypes)
    //    is a real conflict — refuse it with ZORPHY_E002 rather than drop it;
    //  * a FOREIGN-package nearest ancestor outside the resolved graph cannot
    //    be wired — refuse with ZORPHY_E002 rather than emit the child
    //    standalone.
    final parents = <ClassElement, ClassElement>{};
    final children = <ClassElement, List<ClassElement>>{};
    // Records the REFUSED parent for a child that already carries a different
    // one (a diamond/mixed second parent, or a union variant that also
    // implements another root). The finalize message names this entry as the
    // dropped parent, so it must hold the attempted/refused parent, not the
    // kept one — with an idempotent `link` the #223 same-root shape is not a
    // refusal.
    final refusedParents = <ClassElement, ClassElement>{};
    void link(ClassElement child, ClassElement parent) {
      if (identical(child, parent)) return;
      final existing = parents[child];
      if (existing != null) {
        if (identical(existing, parent)) return; // idempotent: same edge
        refusedParents.putIfAbsent(child, () => parent);
        return;
      }
      parents[child] = parent;
      children.putIfAbsent(parent, () => <ClassElement>[]).add(child);
    }

    // Reused across every supertype walk.
    final declaredSet = declarations.keys.toSet();
    // The libraries the resolver was actually given. An archetype ancestor
    // whose library is not among them cannot be wired — a foreign package the
    // builder did not resolve (or a partial closure) — and issue #1448 refuses
    // that instead of dropping the parent silently.
    final resolvedLibraries = libraries.toSet();

    // explicitSubTypes first: a parent annotation names its children
    // explicitly, so the edge exists without an `implements` clause.
    for (final element in declarations.keys) {
      for (final subtype
          in declarations[element]!.declaration.explicitSubTypes) {
        if (identical(subtype, element)) continue;
        if (declarations.containsKey(subtype)) {
          link(subtype, element);
          continue;
        }
        diagnostics.add(_unresolvedSubtypeDiagnostic(element, subtype));
      }
    }

    // Then the `extends`/`implements` ancestry: link the nearest in-graph
    // ancestor, refuse every disjoint one beyond it (diamond/mixed, or a
    // foreign ancestor the graph does not contain), and refuse a foreign
    // nearest ancestor the graph does not contain. The disjoint scan walks
    // ALL archetype ancestors — foreign ones included — because a foreign
    // ancestor that is not the nearest is invisible to the in-graph-only
    // list and would otherwise be dropped with no diagnostic (#1448 review).
    for (final element in declarations.keys) {
      final nearest = _nearestArchetypeAncestor(element);
      final inGraphAncestors = _archetypeAncestorsInGraph(element, declaredSet);
      final chosenParent = inGraphAncestors.isEmpty
          ? null
          : inGraphAncestors.first;
      if (nearest != null &&
          (chosenParent == null || !identical(nearest, chosenParent))) {
        diagnostics.add(_crossPackageDiagnostic(element, nearest));
        continue; // the direct parent is outside the resolved graph
      }
      if (chosenParent == null) continue; // no archetype ancestor at all
      link(element, chosenParent);
      for (final other in _archetypeAncestorsAll(
        element,
        declaredSet,
      ).skip(1)) {
        // An ancestor on the chosen parent's own chain (e.g.
        // `extends $Mid implements $Root` where `$Mid extends $Root`) is the
        // same hierarchy transitively, not a disjoint second parent.
        if (chosenParent.allSupertypes.any(
          (t) => identical(t.element, other),
        )) {
          continue;
        }
        if (!resolvedLibraries.contains(other.library)) {
          // A disjoint foreign ancestor beyond the chosen parent: refuse it
          // with the cross-package diagnostic instead of dropping it.
          diagnostics.add(_crossPackageDiagnostic(element, other));
        } else {
          refusedParents.putIfAbsent(element, () => other);
        }
      }
    }
    // Union factory targets are leaves of their union ROOT even though the
    // target class may not implement it, so the edge is added explicitly.
    // `link` is idempotent, so a variant already carrying that root (via
    // explicitSubTypes or its own `implements`) is not re-refused.
    for (final entry in unionVariants.entries) {
      link(entry.key, entry.value);
    }

    final roots = <ClassElement>[
      for (final element in declarations.keys)
        if (!parents.containsKey(element)) element,
    ];

    // Phase 2 — wire the hierarchy links, depth-first from each root, so a
    // child's own subtree is resolved before its parent's leaf list is
    // assembled.
    final wired = <ClassElement, _Declaration>{};
    // The wired children of each element, kept as declarations so Phase 3
    // can carry the real `ClassElement` down instead of re-deriving it from
    // a name string (which cannot see another library's classes).
    final wiredChildren = <ClassElement, List<_Declaration>>{};

    _Declaration wire(ClassElement element) {
      final existing = wired[element];
      if (existing != null) return existing;

      final definition = declarations[element]!;
      final wiredChildrenList = <_Declaration>[
        for (final child in children[element] ?? const <ClassElement>[])
          wire(child),
      ];
      wiredChildren[element] = wiredChildrenList;
      final leaves = <ZorphyNodeIr>[
        for (final child in wiredChildrenList)
          if (child.node.isConcreteLeaf)
            child.node
          else
            ...child.node.allConcreteLeaves,
      ];

      final node = definition.node.copyWith(
        superTypes: _transitiveStubs(element, parents, declarations),
        directSubTypes: List.unmodifiable([
          for (final child in wiredChildrenList) child.node,
        ]),
        allConcreteLeaves: List.unmodifiable(leaves),
        isSealedRoot: !parents.containsKey(element),
        isAbstractIntermediate:
            parents.containsKey(element) && wiredChildrenList.isNotEmpty,
        // A childless node is a concrete leaf. The `$`-prefixed declaration is
        // a DECLARATION vehicle — real consumers declare it `abstract`, since a
        // body-less getter in a non-abstract class is a compile error — and the
        // generated class it names is the concrete one. Gating leaf-ness on the
        // declaration's `abstract` keyword made every real consumer class a
        // non-leaf, leaving the v3 surface with no instantiable node (#223).
        isConcreteLeaf: wiredChildrenList.isEmpty,
      );
      final result = _Declaration(element, node, definition.declaration);
      wired[element] = result;
      return result;
    }

    final wiredRoots = <_Declaration>[
      for (final element in roots) wire(element),
    ];

    // Phase 3 — inheritance resolution. Two passes:
    //   3a resolves each subtree bottom-up (children before parent), so a
    //      parent's leaf list is built from already-resolved children.
    //   3b walks each root top-down to (a) rewrite `superTypes` from the
    //      fully-resolved ancestor nodes and (b) stamp `root` on every
    //      node — neither can be done in 3a because the parent/root node is
    //      not resolved until after its children.
    final resolved = <ClassElement, _Declaration>{};
    for (final root in wiredRoots) {
      _resolveSubtree(
        root,
        null,
        null,
        null,
        null,
        parents,
        wiredChildren,
        unionVariants,
        diagnostics,
        resolved,
      );
    }
    for (final root in wiredRoots) {
      _finalizeNode(root.element, null, parents, resolved);
    }

    final resolvedRoots = <ZorphyNodeIr>[
      for (final root in wiredRoots) resolved[root.element]!.node,
    ];

    // Phase 4 — duplicate discriminator values within one hierarchy.
    for (final root in resolvedRoots) {
      _checkDuplicateDiscriminators(root, diagnostics);
    }

    // Phase 4a — the durable intent name is an identity too: it is folded
    // into `intentDigest()` and read by descriptor-based registration, so an
    // empty or shared name makes two intents indistinguishable. Same
    // uniqueness contract as the wire tag above.
    for (final root in resolvedRoots) {
      _checkIntentNames(root, diagnostics);
    }

    // Phase 4b — intent payload checks. An intent's payload is replayed across
    // a trust boundary, so a field that cannot be canonicalized, or one whose
    // name collides with the wire discriminator, must fail GENERATION rather
    // than emit a method that compiles and then throws (or silently loses the
    // wire tag) at call time.
    for (final root in resolvedRoots) {
      _checkIntentPayload(root, diagnostics);
    }

    // Phase 4b2 — the intent DIGEST is a persisted identity too (zorphy#1273):
    // an identity entry that names nothing real, or a redacted secret hashed
    // into it, must fail generation rather than silently weaken the identity.
    for (final root in resolvedRoots) {
      _checkIntentDigestIdentity(root, diagnostics);
    }

    // Phase 4d — duplicate wire keys within one node's wire surface. The wire
    // key is user-declared now (`@ZorphyField(wireName:)`), so a typo would
    // silently make two fields share one key: `toWire` writes it twice (last
    // wins) and `fromWire` reads both fields from it.
    for (final root in resolvedRoots) {
      _checkDuplicateWireKeys(root, diagnostics);
    }

    // Phase 4c — `ZORPHY_LINT_NO_BOOL_FLAGS` (ISSUE-005, #180). A behavioral
    // or lifecycle `bool` on a state/intent/union node flattens a polymorphic
    // variant back into a flag, so it is reported here alongside the other
    // generation-blocking diagnostics instead of being emitted and discovered
    // at runtime. The rule itself lives in `lints/no_bool_flags_lint.dart` so
    // it can be unit-tested without a build step.
    diagnostics.addAll(
      NoBoolFlagsLint.check(
        PolymorphicIr(
          nodes: const {},
          roots: List.unmodifiable(resolvedRoots),
          diagnostics: const [],
        ),
      ),
    );

    // Every remaining refusal is a genuine conflict: a diamond, a mixed
    // archetype pair, or a union variant that also implements a DIFFERENT
    // root. The idempotent `link` means the #223 same-root shape is not a
    // refusal, so each entry names both the chosen parent and the one that
    // would be silently dropped (issue #1448).
    for (final entry in refusedParents.entries) {
      final child = entry.key;
      final refused = entry.value;
      final chosen = parents[child]!;
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e002MixedArchetypes,
          nodeName: _cleanName(child.name ?? ''),
          message:
              '${_cleanName(child.name ?? '')} has multiple archetype '
              'supertypes (${_cleanName(chosen.name ?? '')}, '
              '${_cleanName(refused.name ?? '')}); only '
              '${_cleanName(chosen.name ?? '')} is used and '
              '${_cleanName(refused.name ?? '')} would be silently dropped '
              '(mixed/diamond archetypes)',
        ),
      );
    }

    // `nodes` is keyed by qualified name so two libraries may declare
    // same-named classes without one silently winning (finding: keying by
    // `className` collapsed them).
    return PolymorphicIr(
      nodes: Map.unmodifiable({
        for (final declaration in resolved.values)
          _qualifiedName(declaration.element): declaration.node,
      }),
      roots: List.unmodifiable(resolvedRoots),
      diagnostics: List.unmodifiable(diagnostics),
    );
  }
}

/// PascalCase / camelCase to snake_case, delegating to
/// `NamingUtils.toSnakeCase` so the resolver and the CLI share ONE source of
/// truth for the wire value (`ZfaButtonNode` -> `zfa_button_node`,
/// `Ui_Node` -> `ui_node`).
String snakeCaseName(String name) => NamingUtils.toSnakeCase(name);
