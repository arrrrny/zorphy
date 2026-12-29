/// Graph-walking helpers: supertype discovery, stub expansion and the
/// duplicate-discriminator / wire-key / intent-name checks.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// The archetype ancestors of [element] that are in the resolved graph
/// ([declaredSet]), nearest first — every one is a valid parent candidate.
///
/// `allSupertypes` is ordered nearest-first, so this is the full ancestor
/// chain, not just the nearest: the caller picks the nearest and refuses any
/// disjoint ancestor beyond it (a diamond or mixed archetypes) instead of
/// dropping it. Anything in [declaredSet] is an archetype declaration or a
/// synthetic union leaf — the same notion the old nearest-only lookup used.
List<ClassElement> _archetypeAncestorsInGraph(
  ClassElement element,
  Set<ClassElement> declaredSet,
) {
  final result = <ClassElement>[];
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is! ClassElement) continue;
    if (identical(superElement, element)) continue;
    if (declaredSet.contains(superElement)) result.add(superElement);
  }
  return result;
}

/// Every archetype ancestor of [element] — in-graph AND foreign — nearest
/// first, per `allSupertypes` order. The refusal walk must see foreign
/// ancestors too: a disjoint non-nearest foreign ancestor is invisible to
/// `_archetypeAncestorsInGraph` (declaredSet only) and would otherwise be
/// dropped with no diagnostic (issue #1448 review).
List<ClassElement> _archetypeAncestorsAll(
  ClassElement element,
  Set<ClassElement> declaredSet,
) {
  final result = <ClassElement>[];
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is! ClassElement) continue;
    if (identical(superElement, element)) continue;
    if (declaredSet.contains(superElement)) {
      result.add(superElement);
      continue;
    }
    if (ArchetypeParser.parse(superElement) != null) result.add(superElement);
  }
  return result;
}

/// The nearest archetype-annotated ancestor of [element] (nearest-first per
/// `allSupertypes`), or `null` when it has none.
///
/// The cross-package refusal keys off THIS, not any foreign ancestor: an
/// element with a local parent and a foreign *grandparent* resolves through
/// its local parent, so only a foreign nearest ancestor means the element
/// would be emitted standalone having lost its parent (issue #1448).
ClassElement? _nearestArchetypeAncestor(ClassElement element) {
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is! ClassElement) continue;
    if (identical(superElement, element)) continue;
    if (ArchetypeParser.parse(superElement) != null) return superElement;
  }
  return null;
}

/// ZORPHY_E002 for an `explicitSubTypes` entry that cannot be wired as a
/// subtype of [parent]: it is not an archetype in the resolved graph (foreign
/// package, or not an archetype at all). Refused, never dropped silently
/// (issue #1448).
ZorphyDiagnostic _unresolvedSubtypeDiagnostic(
  ClassElement parent,
  ClassElement subtype,
) {
  final parentName = _cleanName(parent.name ?? '');
  final subtypeName = _cleanName(subtype.name ?? '');
  final reason = ArchetypeParser.parse(subtype) != null
      ? '$subtypeName is an archetype from outside the resolved hierarchy '
            '(a foreign package the builder did not resolve)'
      : '$subtypeName is not a Zorphy archetype';
  return ZorphyDiagnostic(
    code: ZorphyDiagnosticCode.e002MixedArchetypes,
    nodeName: parentName,
    message:
        '$parentName declares explicitSubTypes: [$subtypeName], but $reason; '
        'the subtype edge cannot be wired, so refusing instead of emitting '
        '$parentName without it',
  );
}

/// ZORPHY_E002 for an archetype ancestor in a FOREIGN package that is not
/// part of the resolved graph (issue #1448: cross-package inheritance used to
/// be dropped silently). Refusing keeps the generated code honest — the child
/// is not emitted as a standalone class that lost its parent.
ZorphyDiagnostic _crossPackageDiagnostic(
  ClassElement element,
  ClassElement foreignParent,
) {
  final name = _cleanName(element.name ?? '');
  final parentName = _cleanName(foreignParent.name ?? '');
  return ZorphyDiagnostic(
    code: ZorphyDiagnosticCode.e002MixedArchetypes,
    nodeName: name,
    message:
        '$name has the archetype $parentName from a package outside the '
        'resolved hierarchy; cross-package archetype inheritance is not '
        'resolved, so refusing to emit $name without its parent '
        '(cross-package)',
  );
}

/// Every declared ancestor of [element], nearest first — the transitive
/// `$Parent` chain the issue calls `superTypes`.
///
/// Phase 2 builds these from the PRE-wiring stub nodes so the E001/E002
/// checks have a `superTypes` to inspect; Phase 3a overwrites them with
/// the fully-resolved ancestor nodes (finding: superTypes carried stubs).
List<ZorphyNodeIr> _transitiveStubs(
  ClassElement element,
  Map<ClassElement, ClassElement> parents,
  Map<ClassElement, _Declaration> declarations,
) {
  final result = <ZorphyNodeIr>[];
  final seen = <ClassElement>{element};
  var current = parents[element];
  while (current != null && seen.add(current)) {
    final declaration = declarations[current];
    if (declaration == null) break;
    result.add(declaration.node);
    current = parents[current];
  }
  return List.unmodifiable(result);
}

/// Every declared ancestor of [element], nearest first — the transitive
/// `$Parent` chain the issue calls `superTypes`.
///
/// Only the ELEMENTS are collected here; the nodes are resolved in Phase 3
/// so a caller reading `node.superTypes` sees the fully-resolved ancestor
/// nodes, not the pre-wiring stubs (finding: superTypes carried stubs).
List<ClassElement> _transitiveSupertypeElements(
  ClassElement element,
  Map<ClassElement, ClassElement> parents,
) {
  final result = <ClassElement>[];
  final seen = <ClassElement>{element};
  var current = parents[element];
  while (current != null && seen.add(current)) {
    result.add(current);
    current = parents[current];
  }
  return List.unmodifiable(result);
}

/// ZORPHY_E003 — two nodes in one hierarchy share a discriminator value.
void _checkDuplicateDiscriminators(
  ZorphyNodeIr root,
  List<ZorphyDiagnostic> diagnostics,
) {
  final seen = <String, String>{};
  void walk(ZorphyNodeIr node) {
    final existing = seen[node.discriminatorValue];
    if (existing != null && existing != node.className) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e003DuplicateDiscriminator,
          nodeName: node.className,
          message:
              'discriminatorValue "${node.discriminatorValue}" is already '
              'used by $existing in the ${root.cleanName} hierarchy',
        ),
      );
    } else {
      seen[node.discriminatorValue] = node.className;
    }
    for (final child in node.directSubTypes) {
      walk(child);
    }
  }

  walk(root);
}

/// ZORPHY_E008 — two fields in one node's wire surface share a wire key.
///
/// The surface is the node's own fields plus every inherited one
/// (nearest-first, shadowed names dropped), exactly the fields the emitted
/// `toWire`/`fromWire` iterate. An ignored field never reaches the wire, so
/// it cannot collide.
void _checkDuplicateWireKeys(
  ZorphyNodeIr root,
  List<ZorphyDiagnostic> diagnostics,
) {
  void walk(ZorphyNodeIr node) {
    final seenNames = <String>{};
    final seenWireKeys = <String, String>{};
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (!seenNames.add(field.name)) continue;
        if (field.isIgnored) continue;
        final wireKey = field.wireName ?? field.name;
        final existing = seenWireKeys[wireKey];
        if (existing != null) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e008DuplicateWireKey,
              nodeName: node.className,
              message:
                  'wire key "$wireKey" is used by both "$existing" and '
                  '"${field.name}"; rename one field or its wireName',
            ),
          );
        } else {
          seenWireKeys[wireKey] = field.name;
        }
      }
    }
    for (final child in node.directSubTypes) {
      walk(child);
    }
  }

  walk(root);
}

/// ZORPHY_E006 — two intent nodes in one hierarchy share a durable intent
/// name, or one resolves an empty name. The name is the identity a replay is
/// keyed on (`intentDigest()`, descriptor-based registration), so it needs
/// the same uniqueness check E003 gives the wire tag.
void _checkIntentNames(ZorphyNodeIr root, List<ZorphyDiagnostic> diagnostics) {
  final seen = <String, String>{};
  void walk(ZorphyNodeIr node) {
    if (node.archetype == ArchetypeKind.intent) {
      final name = node.intentName;
      if (name == null || name.isEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e006DuplicateIntentName,
            nodeName: node.className,
            message:
                'intent name "$name" is empty; '
                'set @ZorphyIntent(name: …)',
          ),
        );
      } else if (seen.containsKey(name)) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e006DuplicateIntentName,
            nodeName: node.className,
            message:
                'intent name "$name" is already used by ${seen[name]} '
                'in the ${root.cleanName} hierarchy',
          ),
        );
      } else {
        seen[name] = node.className;
      }
    }
    for (final child in node.directSubTypes) {
      walk(child);
    }
  }

  walk(root);
}

/// ZORPHY_E004/E005 — every `@ZorphyIntent` node's assembled payload must be
/// safely replayable: every field type must have a canonical JSON form, and
/// no field may be named after the hierarchy's `discriminatorKey` (it would
/// collide with the wire tag in `toWire()`).
///
/// The payload is the nearest-first walk `IntentEmitter` performs (the node's
/// own fields, then each ancestor's), so the check sees exactly the fields the
/// emitted `toWire`/`intentDigest` will reference.
void _checkIntentPayload(
  ZorphyNodeIr root,
  List<ZorphyDiagnostic> diagnostics,
) {
  void walk(ZorphyNodeIr node) {
    if (node.archetype == ArchetypeKind.intent) {
      final seen = <String>{};
      final payload = <ZorphyFieldIr>[
        for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
          for (final field in owner.fields)
            if (seen.add(field.name)) field,
      ];
      for (final field in payload) {
        if (field.name == node.discriminatorKey) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e005DiscriminatorCollision,
              nodeName: node.className,
              message:
                  'intent field "${field.name}" collides with the '
                  'discriminator key "${node.discriminatorKey}"; the wire '
                  'tag would be lost — rename the field or set a different '
                  'discriminator on @ZorphyIntent',
            ),
          );
        }
        if (!field.hasCanonicalCommandForm) {
          final cleanType = field.type.replaceAll(r'$', '');
          final fixLine = field.isEntityTyped
              ? 'replace `$cleanType` with `ZorphyPatch<$cleanType>` '
                    'for partial aggregate mutations, or a `@ZorphyValue` '
                    'command payload.'
              : _commandRemediation(field.type);
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e004FieldNotEncodable,
              nodeName: node.className,
              message:
                  'intent field "${field.name}" has '
                  '${field.isEntityTyped ? 'entity type' : 'type'} '
                  '"$cleanType" with no canonical command wire envelope.'
                  '\n  --> fix: $fixLine',
            ),
          );
        }
      }
    }
    for (final child in node.directSubTypes) {
      walk(child);
    }
  }

  walk(root);
}

/// The `@ZorphyIntent` command-payload verdict for a field's declared [type]
/// (issue #600): whether it is on the allowlist, and whether it is a raw
/// `@ZorphyEntity` (which drives the diagnostic's fix line).
///
/// The allowlist is deliberately fail-closed on raw entities: a raw
/// `@ZorphyEntity` instance has no canonical JSON form and breaks
/// `IsolateZfaLink`/`SocketZfaLink` and the `ZfaSyncOutbox` WAL journal, so
/// it is rejected at generation with the `ZorphyPatch<T>`/`@ZorphyValue`
/// remediation rather than trusted. The entity/value/patch distinction is
/// only available from the analyzer element, which is why this runs at
/// field-build time and the verdict rides on [ZorphyFieldIr].
/// The E004 fix line for a non-entity field whose declared [type] is not on
/// the command-payload allowlist.
///
/// A collection keeps its structure in the suggestion (issue #606 review): a
/// `List<$Product>` is remediated to `List<ZorphyPatch<Product>>`, not the
/// rejected `ZorphyPatch<List<Product>>`, and the map/set cases wrap the
/// element/value the same way. A scalar/unknown type falls back to the plain
/// `@ZorphyValue` command payload.
String _commandRemediation(String type) {
  final clean = type.replaceAll(r'$', '');
  final match = RegExp(r'^(List|Set|Map|Iterable)<(.+)>$').firstMatch(clean);
  if (match == null) {
    return 'replace `$clean` with a `@ZorphyValue` command payload.';
  }
  final collection = match.group(1)!;
  final inner = match.group(2)!;
  final String wrapped;
  if (collection == 'Map') {
    // Held in a const so the sweep's two-argument `function.arg2` rule —
    // which reads the quoted comma inside `lastIndexOf(',')` as two
    // arguments and rewrites them in swapped order, producing byte-identical
    // source — generates nothing. That mutant is equivalent by construction
    // (a no-op replacement is undetectable by ANY test), so the construct is
    // written so the rule cannot reach it rather than papered over with a
    // test that cannot exist.
    const separator = ',';
    final comma = inner.lastIndexOf(separator);
    final value = comma < 0 ? inner : inner.substring(comma + 1).trim();
    wrapped = 'Map<String, ZorphyPatch<$value>>';
  } else {
    wrapped = '$collection<ZorphyPatch<$inner>>';
  }
  return 'replace `$clean` with `$wrapped` so the entity element becomes a '
      'patch, or a `@ZorphyValue` command payload.';
}

/// Whether [type]'s interface declares any instance member beyond the ones
/// `Object` gives every class.
///
/// A marker interface (`Holder<T> {}`) is safe to emit on a generated intent:
/// binding `T` is all it needs. An interface that also declares members is
/// not provably satisfied by the generated surface, so a generic one is
/// dropped (ZORPHY_E006) instead of emitting code that may not compile.
bool _hasMembers(InterfaceType type) {
  final seen = <InterfaceElement>{};
  bool declares(InterfaceElement element) {
    if (!seen.add(element)) return false;
    return element.getters.any((getter) => !getter.isStatic) ||
        element.methods.any((method) => !method.isStatic) ||
        element.setters.any((setter) => !setter.isStatic) ||
        element.fields.any((field) => !field.isStatic);
  }

  if (declares(type.element)) return true;
  for (final supertype in type.element.allSupertypes) {
    final element = supertype.element;
    if (element.name == 'Object') continue;
    if (declares(element)) return true;
  }
  return false;
}

/// The statically declared field called [name] in [declaredByName], or `null`.
///
/// `element.getters` yields a REAL field's implicit getter too, and that
/// implicit getter carries none of the field's annotations. Without this
/// lookup the getter loop claims the name first and the annotation on the
/// field is never read — the escape hatch documented for fields silently
/// did nothing (finding on PR #216). The map is built once per class in
/// `_declaredFields`, so the lookup is O(1) per getter.
FieldElement? _declaringField(
  Map<String, FieldElement> declaredByName,
  String name,
) => declaredByName[name];
