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
  _Declaration(this.element, this.node);

  final ClassElement element;
  final ZorphyNodeIr node;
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
          ),
        );
        if (!declaration.isUnion) continue;

        for (final variant in ArchetypeParser.unionVariants(element)) {
          unionVariants.putIfAbsent(variant, () => element);
          // A union variant IS a leaf of the union's hierarchy even when the
          // variant class carries no archetype annotation of its own.
          declarations.putIfAbsent(
            variant,
            () => _Declaration(
              variant,
              _nodeFor(
                variant,
                ArchetypeDeclaration(
                  archetype: ZorphyArchetype.value,
                  isUnion: false,
                  discriminator: declaration.discriminator,
                  replaySafe: null,
                  explicitSubTypes: const <ClassElement>[],
                ),
                isSyntheticLeaf: true,
                diagnostics: diagnostics,
              ),
            ),
          );
        }
      }
    }

    if (declarations.isEmpty) return PolymorphicIr.empty;

    // Phase 1 — the parent/child edges. A class's polymorphic parent is the
    // NEAREST archetype-annotated supertype it implements; `allSupertypes`
    // is nearest-first, so the first match wins and transitivity falls out
    // of the graph rather than out of a second walk.
    final parents = <ClassElement, ClassElement>{};
    final children = <ClassElement, List<ClassElement>>{};
    // Records every parent that was requested for a child but refused because
    // the child already had one — a union variant that also `implements`
    // another root is the case that matters (finding: silently dropped edge).
    final refusedParents = <ClassElement, ClassElement>{};
    void link(ClassElement child, ClassElement parent) {
      if (identical(child, parent)) return;
      if (parents.containsKey(child)) {
        refusedParents.putIfAbsent(child, () => parents[child]!);
        return;
      }
      parents[child] = parent;
      children.putIfAbsent(parent, () => <ClassElement>[]).add(child);
    }

    // Reused across every supertype walk.
    final declaredSet = declarations.keys.toSet();
    for (final element in declarations.keys) {
      final parent = _nearestAnnotatedSupertype(element, declaredSet);
      if (parent != null) link(element, parent);
    }
    // Union factory targets are leaves of their union ROOT even though the
    // target class may not implement it, so the edge is added explicitly. A
    // variant that already declares its own `implements $OtherRoot` keeps
    // that parent — the refused second edge is reported as a diagnostic
    // rather than dropped silently.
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
      final result = _Declaration(element, node);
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

    // A union variant that also declares its own `implements` parent was
    // refused its union edge in Phase 1 — report it rather than letting the
    // union silently lose a declared variant.
    for (final entry in refusedParents.entries) {
      final unionRoot = unionVariants[entry.key];
      if (unionRoot == null) continue;
      // A variant that implements its OWN union root is the normal
      // real-consumer shape: a redirecting factory (`factory $U.v() = $V;`)
      // requires its target to be a subtype of the union, so the variant MUST
      // implement the root — and then the implements edge and the union edge
      // agree. There is no conflict to report (#223). Only a variant whose
      // `implements` parent is a DIFFERENT root loses its union edge.
      if (identical(entry.value, unionRoot)) continue;
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e002MixedArchetypes,
          nodeName: _cleanName(unionRoot.name ?? ''),
          message:
              '${_cleanName(entry.key.name)} is a variant of '
              '${_cleanName(unionRoot.name ?? '')} but also implements '
              '${_cleanName(entry.value.name ?? '')}; the union edge is '
              'dropped',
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
