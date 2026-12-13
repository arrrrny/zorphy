/// Field, interface and member reading for one declaration.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// The fields [element] declares itself, in declaration order.
///
/// Getters are the shape every archetype fixture uses (`String get id;`);
/// real fields are read too so an annotated class that mixes both forms
/// still round-trips. A declaration that inherits its payload from a
/// supertype declares nothing here, and the leaf walk asks the ancestors —
/// which is why this list is the node's OWN fields only.
///
/// `@ZorphyDomainBool()` is read here (getter annotation, then any
/// annotation on the same source field) so the lint downstream never has to
/// touch an element.
List<ZorphyFieldIr> _declaredFields(ClassElement element) {
  final fields = <ZorphyFieldIr>[];
  final seen = <String>{};
  // `element.getters` yields a REAL field's implicit getter too, and that
  // implicit getter carries none of the field's annotations. Build the
  // name→field lookup ONCE here instead of rescanning every field for every
  // getter: O(fields + getters) rather than O(fields × getters). The getter
  // loop claims the name first, so this is the only chance to honour a
  // field-form `@ZorphyDomainBool()` hatch.
  final declaredByName = <String, FieldElement>{
    for (final field in element.fields)
      if (!field.isStatic && field.name != null) field.name!: field,
  };
  // Field-formal defaults (`const $Idle({this.count = 0})`, `const
  // $NetworkFailure(this.message, [this.code = 'unknown'])`) are the values a
  // generated `fromTrusted` call must supply when a root/body factory omits
  // that field (#291). Read them once per class from the source constructors.
  //
  // The same walk reads `@ZorphyRedacted()` from a field-formal parameter
  // (`const $Credential({@ZorphyRedacted() required this.password})`): the
  // analyzer keeps that annotation on the parameter, never on the field it
  // initializes, so neither the getter nor [_declaringField] can see it
  // (zorphy#969 review).
  final constructorDefaults = <String, String>{};
  final redactedParameters = <String>{};
  for (final constructor in element.constructors) {
    for (final fragment in constructor.firstFragment.formalParameters) {
      final parameter = fragment.element;
      var name = parameter.name ?? '';
      if (name.startsWith('this.')) name = name.substring(5);
      if (name.isEmpty) continue;
      if (parameter is FieldFormalParameterElement && _isRedacted(parameter)) {
        redactedParameters.add(parameter.field?.name ?? name);
      }
      final code = parameter.defaultValueCode;
      if (code == null) continue;
      constructorDefaults.putIfAbsent(name, () => code);
    }
  }
  // The leaf's own static-member names (#609). A forwarded field-formal
  // default that names one of these would not resolve in the generated union
  // factory's scope, so the emitter refuses it — while a library-level
  // constant, which the union factory can see, is allowed through.
  final staticMemberNames = {
    for (final field in element.fields)
      if (field.isStatic && (field.name ?? '').isNotEmpty) field.name!,
  };
  for (final getter in element.getters) {
    if (getter.isStatic) continue;
    // A getter with a body is COMPUTED, not a stored field (issue #972):
    // `String? get documentId => null;` must stay a getter on the generated
    // class instead of becoming a constructor parameter and a wire key.
    // Only a body-less getter (the archetype's `String get id;` contract) or
    // a field's induced getter is payload.
    if (_isComputedGetter(getter, element)) continue;
    final name = getter.name ?? '';
    if (!seen.add(name)) continue;
    final type = getter.returnType;
    final declared = _declaredFieldType(type, getter.firstFragment);
    final enumValues = _enumValues(type);
    final encodability = _intentEncodability(
      type,
      currentLibrary: element.library,
    );
    fields.add(
      ZorphyFieldIr(
        name: name,
        type: declared.type,
        isNullable: declared.isNullable,
        isDomainBool:
            _isDomainBool(getter) ||
            _isDomainBool(_declaringField(declaredByName, name)),
        isRedacted:
            _isRedacted(getter) ||
            _isRedacted(_declaringField(declaredByName, name)) ||
            redactedParameters.contains(name),
        wireName:
            _wireName(getter) ??
            _wireName(_declaringField(declaredByName, name)) ??
            _jsonKeyName(getter) ??
            _jsonKeyName(_declaringField(declaredByName, name)),
        isIgnored:
            _isIgnored(getter) ||
            _isIgnored(_declaringField(declaredByName, name)),
        mockHint:
            _mockHint(getter) ??
            _mockHint(_declaringField(declaredByName, name)),
        constructorDefault: constructorDefaults[name],
        staticMemberNames: staticMemberNames,
        isEnum: enumValues.isNotEmpty,
        enumValues: enumValues,
        enumElementTypes: _enumElementTypes(type),
        wireElementTypes: _wireElementTypes(type),
        hasCanonicalCommandForm: encodability.encodable,
        isEntityTyped: encodability.entity,
      ),
    );
  }
  // No second pass over `element.fields`: every instance field already
  // surfaced as its implicit getter (the invariant the `declaredByName`
  // lookup exists for), so the getter loop has claimed every non-static
  // name first. A fields-only loop could therefore only ever add static
  // members — filtered out before the `fields.add` — making its body
  // unreachable and its mutants unkillable by construction (specs/440
  // row 27). Instance getters in resolved Dart always carry a non-empty
  // name, so no name-emptiness guard exists here either (the `||`/`&&`
  // mutant on a defensive one was unkillable).
  return List.unmodifiable(fields);
}
