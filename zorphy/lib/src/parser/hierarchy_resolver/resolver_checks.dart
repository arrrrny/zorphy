/// Resolver ancestry helpers, unsupported-member diagnostics and the
/// Phase 4 post-resolution checks.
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

/// Runs every Phase 4 post-resolution check — duplicate discriminators,
/// intent name/payload/digest identity, wire keys, the bool-flag lint and
/// the refused-parent diagnostics (issue #1448).
void _runResolvedChecks(
  List<ZorphyNodeIr> resolvedRoots,
  Map<ClassElement, ClassElement> parents,
  Map<ClassElement, ClassElement> refusedParents,
  List<ZorphyDiagnostic> diagnostics,
) {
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
}

/// Diagnoses the archetype-spec members the model does not support: a mixin
/// that contributes instance fields (invisible to the field collector, so they
/// would be silently dropped) and an extension-typed field (no boundary codec
/// in the archetype model, so it would mis-emit). Both are reported instead of
/// emitting wrong code (issue #1452, criterion 4).
void _checkUnsupportedMixInsAndExtensions(
  ClassElement element,
  List<ZorphyDiagnostic> diagnostics,
) {
  for (final mixin in element.mixins) {
    final mixinElement = mixin.element;
    if (mixinElement.fields.any(
      (f) => !f.isStatic && (f.name ?? '').isNotEmpty,
    )) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
          nodeName: element.name ?? '',
          message:
              '${element.name} uses mixin '
              '${mixin.getDisplayString()}, which declares '
              'instance fields; mixin fields are not archetype payload and '
              'would be dropped — flatten them into the class',
        ),
      );
      return;
    }
  }
  for (final field in element.fields) {
    if (field.isStatic) continue;
    if (field.type.element is ExtensionTypeElement) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
          nodeName: element.name ?? '',
          message:
              '${element.name} has an extension-typed field '
              '${field.name}; extension types are not supported as archetype '
              'payload — flatten it',
        ),
      );
      return;
    }
  }
}

/// Validates that an `@ZorphyField(unknownEnumValue:)` constant is a member of
/// the annotated element's OWN enum (issue #1452). A constant from a different
/// enum would be emitted as a wrong-typed wire value; refuse it with a
/// diagnostic instead.
void _checkUnknownEnumValueType(
  Element annotated,
  DartType fieldType,
  String nodeName,
  List<ZorphyDiagnostic>? diagnostics,
) {
  if (diagnostics == null) return;
  final fieldEnum = fieldType.element;
  if (fieldEnum is! EnumElement) return;
  for (final annotation in zorphyFieldChecker.annotationsOf(annotated)) {
    final reader = ConstantReader(annotation).peek('unknownEnumValue');
    if (reader == null || reader.isNull) continue;
    final constantEnum = reader.objectValue.type?.element;
    final member = reader.objectValue.variable?.name;
    if (constantEnum is EnumElement && constantEnum != fieldEnum) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch,
          nodeName: nodeName,
          message:
              'unknownEnumValue $member is from ${constantEnum.name}, '
              'not the field enum ${fieldEnum.name}',
        ),
      );
    }
  }
}

/// Whether [node] references a member the generated class cannot resolve.
///
/// Type references are fine: the emitter lowers `$Child` to `Child` and the
/// generated class exists. A VALUE reference is not: the spec's own members
/// are not re-declared on the generated class, and another archetype's
/// constructor/member depends on a mirror decision made for that class.
///
/// The AST this walks comes from `getParsedLibraryByElement`, which is
/// UNRESOLVED: `SimpleIdentifier.element` is always `null`, so ownership is
/// decided by NAME against the spec's own declarations. [shadowed] names are
/// excluded because a constructor parameter shadows a member inside its own
/// initializer list (`: value = value` reads the parameter, not the field).
bool _mentionsUnmirrorableMember(
  AstNode node,
  ClassElement element, {
  Set<String> shadowed = const {},
}) {
  final specName = element.name ?? '';
  final generatedName = specName.replaceFirst(r'$', '');
  final ownNames = <String>{
    for (final field in element.fields) field.name ?? '',
    for (final getter in element.getters) getter.name ?? '',
    for (final method in element.methods) method.name ?? '',
  }..remove('');
  var found = false;
  void walk(AstNode current) {
    if (found) return;
    if (current is SimpleIdentifier) {
      // A TYPE reference lowers (`$Child` -> `Child`) and resolves.
      if (current.parent is NamedType) return;
      final name = current.name;
      if (name == specName || name == generatedName) {
        found = true;
        return;
      }
      // `other.member` is another type's business; a bare name is looked up
      // in this class's scope first.
      if (_isQualifiedMember(current)) return;
      if (shadowed.contains(name)) return;
      if (ownNames.contains(name)) {
        found = true;
        return;
      }
      return;
    }
    // The field a `field = value` initializer assigns is not a reference: it
    // is the storage being initialized, and the generated class declares it.
    if (current is ConstructorFieldInitializer) {
      walk(current.expression);
      return;
    }
    for (final child in current.childEntities) {
      if (child is AstNode) walk(child);
    }
  }

  walk(node);
  return found;
}
