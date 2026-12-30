/// Variant factory and user-member emission.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension _PolymorphicVariantFactories on PolymorphicClassEmitter {
  /// Emits one variant factory per variant onto the sealed root
  /// (issue #271 §3.1):
  /// `const factory AppFailure.network({...}) = NetworkFailure.fromTrusted;`.
  ///
  /// The parameter list is the SOURCE factory's own declaration (#290) —
  /// names, requiredness and defaults exactly as written — so the author's
  /// `bool isRetryable = false` stays optional instead of being re-derived
  /// from the variant's fields, where every non-nullable field would turn
  /// `required`. Only an IR built without the analyzer element (empty
  /// [ZorphyVariantFactoryIr.parameters]) falls back to the field-derived list.
  ///
  /// Dart constrains a REDIRECTING factory to the target's exact signature and
  /// forbids defaults on it (`default_value_in_redirecting_factory_constructor`,
  /// `redirect_to_invalid_function_type`), and a `const` redirect must target
  /// a `const` constructor. So the emitted shape is decided per variant:
  ///
  /// - **redirect** when the declaration is already the target's signature —
  ///   every parameter named, no defaults — AND the target's `fromTrusted` is
  ///   const; this keeps `const AppFailure.timeout(...)` and Dart 3
  ///   dot-shorthand (`.timeout(...)`) working;
  /// - **body factory** otherwise — `factory AppFailure.network({...}) =>
  ///   NetworkFailure.fromTrusted(...)` forwarding every declared parameter to
  ///   the field of the same name. A declared default, a positional
  ///   declaration, or a collection field (which makes `fromTrusted`
  ///   non-const, #284) each take this path.
  ///
  /// A factory whose name collides with a member the root already has (an
  /// abstract getter, a codec/lens/descriptor member, or a user member) is
  /// skipped and named in the log.
  void _emitVariantFactories(
    ClassBuilder c,
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final taken = _rootBaseNames(
      node,
      fields[nodeMapKey(node)] ?? fields[node.className] ?? const [],
    );
    // A variant factory may not shadow a user member the root also forwards.
    for (final member in node.userMembers) {
      if (member.name.isNotEmpty) taken.add(member.name);
    }
    for (final factory in node.variantFactories) {
      if (factory.name.isEmpty) continue;
      if (!taken.add(factory.name)) {
        _logSkipped(node, factory.name);
        continue;
      }
      final variant = _variantNode(node, factory);
      final variantFields = variant == null
          ? const <PolymorphicField>[]
          : _withInheritedFields(
              variant,
              fields[nodeMapKey(variant)] ??
                  fields[variant.className] ??
                  const [],
              fields,
            );
      // `fromTrusted` is const unless a collection field is snapshotted in
      // its initializer list — the same predicate _fromTrustedConstructor uses.
      final targetIsConst = !variantFields.any(
        (field) => _collectionType(field.emittedType) != null,
      );
      final targetSymbol =
          '${_lowerType(factory.variantClassName)}.fromTrusted';
      c.constructors.add(
        Constructor((ctor) {
          ctor.factory = true;
          ctor.name = factory.name;
          if (!factory.hasDeclaredParameters) {
            // No analyzer element behind the IR: the field-derived list is the
            // only shape available, and it is redirect-compatible by design.
            ctor.constant = targetIsConst;
            for (final field in variantFields) {
              ctor.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  p.required = !field.isNullable;
                  p.type = referType(_lowerType(field.emittedType));
                }),
              );
            }
            ctor.redirect = refer(targetSymbol);
            return;
          }
          // A redirect INFERS its parameter defaults from the target, which is
          // the only reason a declaration like `b({String p}) = $B` against
          // `const $B({this.p = 'bp'})` is legal Dart (a non-nullable optional
          // named parameter must be `required` or defaulted). A body factory
          // has no target to infer from, so the re-emitted declaration would
          // be `missing_default_value_for_parameter`. Carry the leaf's own
          // default onto the parameter — the exact value the redirect inferred
          // (#607). This applies to a NULLABLE optional parameter too: a
          // `String? q` the declaration leaves default-less would otherwise
          // forward `null` and silently drop the leaf's `q = 'bq'` default, so
          // it carries the same signature default (an explicit `q: null` stays
          // valid — a signature default applies only when the argument is
          // omitted). A non-empty inferredDefaults set always routes to the
          // body factory below, so none of these defaults is ever emitted on a
          // redirect (Dart rejects an explicit default on a redirecting
          // factory).
          final inferredDefaults = {
            for (final p in factory.parameters)
              if (p.isNamed &&
                  !p.isRequired &&
                  p.defaultValue == null &&
                  p.type != null &&
                  variantFields.any(
                    (f) => f.name == p.name && f.constructorDefault != null,
                  ))
                p.name: _defaultOrReject(
                  variantFields
                      .firstWhere((f) => f.name == p.name)
                      .constructorDefault!,
                  _lowerType(factory.variantClassName),
                  p.name,
                  variantFields
                      .firstWhere((f) => f.name == p.name)
                      .staticMemberNames,
                ),
          };
          final (required, optional) = _splitParams(
            factory.parameters,
            inferredDefaults: inferredDefaults,
          );
          ctor.requiredParameters.addAll(required);
          ctor.optionalParameters.addAll(optional);
          // A redirecting factory must ACCEPT EVERY required parameter of its
          // target. `fromTrusted` declares one named parameter per leaf field
          // (required unless the field is nullable), so a declaration that
          // omits a (defaulted) field — e.g.
          // `network({required String message}) = $NetworkFailure` where the
          // variant also has `this.code = 'unknown'` — would emit
          // `redirect_to_invalid_function_type`. Compare the declaration with
          // the COMPLETE target signature, not just its own shape (#291).
          //
          // The converse holds too (#607): a parameter the target declares
          // `required` must be `required` on the redirect as well. A declared
          // optional `b({String p})` against a `required this.p` target passes
          // a names-only check and still produces the same compile error, so
          // the mismatch routes to the body factory.
          final targetFieldNames = {
            for (final field in variantFields) field.name,
          };
          final targetRequiredNames = {
            for (final field in variantFields)
              if (!field.isNullable) field.name,
          };
          final declaredNames = {for (final p in factory.parameters) p.name};
          final declaredRequiredNames = {
            for (final p in factory.parameters)
              if (p.isRequired || p.defaultValue != null) p.name,
          };
          // A redirecting factory cannot carry an explicit default (Dart's
          // `default_value_in_redirecting_factory`), so an inferred default —
          // on a non-nullable OR a nullable optional parameter — must take the
          // body path. Only a declaration with NO inferred default and only
          // required target-compatible parameters stays a `const` redirect.
          final redirectCompatible =
              inferredDefaults.isEmpty &&
              targetIsConst &&
              !factory.parameters.any(
                (p) => p.defaultValue != null || !p.isNamed,
              ) &&
              targetRequiredNames.every(declaredNames.contains) &&
              declaredNames.every(targetFieldNames.contains) &&
              targetRequiredNames.every(declaredRequiredNames.contains);
          if (redirectCompatible) {
            ctor.constant = true;
            ctor.redirect = refer(targetSymbol);
            return;
          }

          // Body factory: forward each declared parameter to the TARGET FIELD
          // it binds, not to a same-named parameter. A positional declaration
          // binds by position (`ready(String input) = $Ready` against
          // `const $Ready(this.value)` becomes `value: input`), while a named
          // declaration binds by its own name (#291).
          final forwarded = <String>[];
          final supplied = <String>{};
          var positionalIndex = 0;
          for (final p in factory.parameters) {
            final targetName = p.isNamed
                ? p.name
                : positionalIndex < variantFields.length
                ? variantFields[positionalIndex].name
                : p.name;
            if (!p.isNamed) positionalIndex++;
            forwarded.add('$targetName: ${p.name}');
            supplied.add(targetName);
          }
          // Required target fields the source declaration omitted still need a
          // value — the author's own field-formal default is the right one.
          // `idle()` against `const $Idle({this.count = 0})` becomes
          // `Idle.fromTrusted(count: 0)` instead of a field-derived
          // `idle({required int count})` (#291).
          for (final field in variantFields) {
            if (field.isNullable ||
                field.constructorDefault == null ||
                supplied.contains(field.name)) {
              continue;
            }
            forwarded.add(
              '${field.name}: '
              '${_defaultOrReject(field.constructorDefault!, _lowerType(factory.variantClassName), field.name, field.staticMemberNames)}',
            );
          }
          ctor.lambda = true;
          ctor.body = Code('$targetSymbol(${forwarded.join(', ')})');
        }),
      );
    }
  }

  /// Forwards the user-declared static methods and body factory constructors
  /// onto the sealed root (issue #271 §3.2), with every `$Variant` identifier
  /// rewritten to `Variant`. The signature is rebuilt from structured IR; the
  /// body is spliced through a `code_builder` `Code` (never a `StringBuffer`).
  void _emitUserMembers(
    ClassBuilder c,
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final taken = _rootBaseNames(
      node,
      fields[nodeMapKey(node)] ?? fields[node.className] ?? const [],
    );
    // The generated leaf's `fromTrusted` is the retargeting destination for
    // `$Variant(...)` calls in forwarded bodies (#293). Keep its field order
    // and source defaults so positional args and omitted fields can be bound
    // correctly (#291).
    // `variantsWithoutFromTrusted` holds qualified identities on a resolved
    // IR (legacy bare clean names on hand-built IR). Key the shapes by the
    // `$Variant` token the rewriter sees; when two libraries declare the same
    // variant name, the root's own library wins so a foreign same-named variant
    // cannot overwrite the local shape (arrrrny/zorphy#1447).
    final variantShapes = <String, List<PolymorphicField>>{};
    final localTokens = <String>{};
    for (final identity in node.variantsWithoutFromTrusted) {
      final token = _variantTokenName(node, identity);
      final variant = _findVariantNode(node, identity);
      final local =
          variant != null &&
          _sameLibrary(node, variant) &&
          variant.qualifiedName.isNotEmpty;
      if (localTokens.contains(token)) continue;
      if (local) localTokens.add(token);
      variantShapes[token] = _variantFieldsFor(node, identity, fields);
    }
    // A user member is the author's OWN declaration and always survives (issue
    // #271 §3.4 makes the GENERATED factory yield to it, never the reverse); it
    // only yields to a member the root already carries from another emitter.
    for (final member in node.userMembers) {
      // An unnamed body factory (`factory $Root() { ... }`) normalizes to the
      // empty name (issue #468). A sealed union root already carries the
      // generated `const Root();` from `_constConstructor()`, so emitting the
      // forwarded body factory too would declare two unnamed constructors —
      // invalid Dart. Skip it with the same diagnostic every other collision
      // uses, rather than silently dropping the author's factory.
      if (member.isFactory && member.name.isEmpty) {
        _logSkippedUnnamedFactory(node);
        continue;
      }
      if (member.name.isNotEmpty && !taken.add(member.name)) {
        _logSkipped(node, member.name);
        continue;
      }
      final body = _rewriteVariants(
        member.bodySource,
        variantShapes: variantShapes,
      );
      final (required, optional) = _splitParams(member.parameters);
      if (member.isFactory) {
        c.constructors.add(
          Constructor((ctor) {
            ctor.factory = true;
            if (member.name.isNotEmpty) ctor.name = member.name;
            ctor.requiredParameters.addAll(required);
            ctor.optionalParameters.addAll(optional);
            ctor.lambda = member.bodyIsLambda;
            ctor.body = Code(body);
          }),
        );
      } else {
        c.methods.add(
          Method((m) {
            m.static = true;
            m.name = member.name;
            if (member.returnType != null) {
              m.returns = referType(_lowerType(member.returnType!));
            }
            for (final parameter in member.typeParameters) {
              m.types.add(
                PolymorphicClassEmitter.genericParameterSpec(parameter),
              );
            }
            m.requiredParameters.addAll(required);
            m.optionalParameters.addAll(optional);
            m.lambda = member.bodyIsLambda;
            m.body = Code(body);
          }),
        );
      }
    }
  }
}
