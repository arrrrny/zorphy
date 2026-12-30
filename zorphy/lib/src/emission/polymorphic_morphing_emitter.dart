/// Sibling morphing emission for the v3 pipeline (issue #231).
///
/// When two concrete siblings share a root, moving an instance from one to
/// the other must not restate the shared fields:
///
/// ```dart
/// extension ReadyMorphing on Ready {
///   Loading changeToLoading() => Loading();
/// }
///
/// extension LoadingMorphing on Loading {
///   Ready changeToReady({required String value}) =>
///       Ready(value: value);
/// }
/// ```
///
/// The rules, straight from the issue:
///
/// - shared fields are copied BY REFERENCE — the body passes `this.field`
///   verbatim, so a `DateTime`, a collection or the entity `principalKey`
///   survive the morph with `identical` (the acceptance gate);
/// - only target-owned fields the source cannot supply are asked for, and a
///   nullable target field the source does share takes an optional override
///   that falls back to the receiver's value;
/// - a field shared by NAME but not by TYPE is not shared: it is asked for
///   typed as the target declares it, the same rule the legacy emitter
///   learned from a covariant sibling pair that emitted a `String` into a
///   `Draft` parameter;
/// - a method whose target has a field no argument can reach is withheld
///   rather than emitted with a body that cannot compile.
///
/// One extension per concrete source, one `changeTo<Target>` method per
/// other concrete target of the same hierarchy — both directions get their
/// own method. Generics ride along: the extension declares the source's type
/// parameters (bounds included) and the target constructor call binds them
/// positionally, which is what makes `SliceData<T>.changeToSliceLoading()`
/// return a `SliceLoading<T>` (issue #231 §3).
///
/// The emitted surface is UNCONDITIONAL (issue #231 §4): no `generateChangeTo`
/// toggle, no property-helper toggle — the composer composes it for every
/// hierarchy it composes at all. It is also independent of the legacy JSON
/// round-trip `ChangeToExtensionGenerator`: the v3 pipeline never emits that
/// generator, so the two can never collide on one class.
library;

import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';
import 'emitter.dart';
import 'polymorphic_class_emitter.dart';

/// Emits the `changeTo<Sibling>` extensions of one hierarchy.
final class PolymorphicMorphingEmitter {
  /// The default formatter, used when no emitter was injected
  /// ([PolymorphicMorphingEmitter.withEmitter]).
  static final ZorphyEmitter _sharedEmitter = ZorphyEmitter();

  /// The injected formatter, or the shared default when none was injected.
  final ZorphyEmitter? _emitterOverride;

  /// The locally-declared `qualifiedName`s morphing may link, when scoped to one
  /// library (arrrrny/zorphy#1447). `null` means "every node is local".
  final Set<String>? _localQualNames;

  /// The full same-package graph, so the root's complete leaf set can be
  /// filtered for cross-library members (arrrrny/zorphy#1447).
  final PolymorphicIr? _classIr;

  /// Creates the morphing emitter with the default pipeline.
  const PolymorphicMorphingEmitter()
    : _emitterOverride = null,
      _localQualNames = null,
      _classIr = null;

  /// Creates the morphing emitter that formats through [emitter] and is scoped
  /// to [localQualNames] against the full graph [classIr]: extensions whose
  /// source or target is declared in another library are skipped (the foreign
  /// side emits in its own part) (arrrrny/zorphy#1447).
  PolymorphicMorphingEmitter.withEmitter(
    ZorphyEmitter emitter, {
    Set<String>? localQualNames,
    PolymorphicIr? classIr,
  }) : this._raw(
         formatter: emitter,
         localQualNames: localQualNames,
         classIr: classIr,
       );

  PolymorphicMorphingEmitter._raw({
    ZorphyEmitter? formatter,
    this._localQualNames,
    this._classIr,
  }) : _emitterOverride = formatter;

  /// The formatter every morphing fragment is formatted with.
  ZorphyEmitter get _emitter => _emitterOverride ?? _sharedEmitter;

  /// Emits every source extension of the hierarchy under [root] as one
  /// formatted fragment, or an empty string when the hierarchy has fewer
  /// than two emittable concrete leaves — a single leaf has no sibling to
  /// become.
  ///
  /// [fields] is keyed by a node's `qualifiedName` (with the `className`
  /// fallback for a hand-built node with an empty `qualifiedName`), matching
  /// the composer's maps (arrrrny/zorphy#1447).
  String emit({
    required ZorphyNodeIr root,
    required Map<String, List<PolymorphicField>> fields,
  }) {
    final effectiveRoot = _classIr?.nodes[root.qualifiedName] ?? root;
    final leaves = PolymorphicClassEmitter.emittableLeaves(effectiveRoot);
    if (leaves.length < 2) return '';

    // A local source morphs to its local targets only: a foreign source emits
    // in its own part and a foreign target cannot be constructed from here
    // (arrrrny/zorphy#1447).
    bool isLocal(ZorphyNodeIr node) =>
        _localQualNames == null || _localQualNames.contains(node.qualifiedName);

    final extensions = <Extension>[];
    for (final source in leaves) {
      if (!isLocal(source)) continue;
      final sourcePayload = _payload(
        source,
        fields,
        scopeParameters: PolymorphicClassEmitter.bareParameterNames(
          source.typeParameters,
        ),
      );
      final methods = <Method>[];
      for (final target in leaves) {
        if (target.className == source.className) continue;
        if (!isLocal(target)) continue;
        final method = _morph(
          source: source,
          sourcePayload: sourcePayload,
          target: target,
          fields: fields,
        );
        if (method != null) methods.add(method);
      }
      if (methods.isEmpty) continue;
      extensions.add(
        Extension((e) {
          e.name = extensionName(source.cleanName);
          for (final parameter in source.typeParameters) {
            e.types.add(
              PolymorphicClassEmitter.genericParameterSpec(parameter),
            );
          }
          e.on = referType(
            '${source.cleanName}${PolymorphicClassEmitter.typeArgumentList(source)}',
          );
          e.methods.addAll(methods);
        }),
      );
    }
    if (extensions.isEmpty) return '';
    return _emitter.emitSpecs(extensions);
  }

  /// The extension name holding the morphing methods for [sourceClassName].
  ///
  /// Public so a test (and a consumer scanning the composed part) can name
  /// the extension without re-deriving the convention.
  static String extensionName(String sourceClassName) =>
      '${sourceClassName.replaceAll(r'$', '')}Morphing';

  /// Builds the `changeTo<Target>` method, or `null` when no compilable body
  /// exists.
  Method? _morph({
    required ZorphyNodeIr source,
    required Map<String, PolymorphicField> sourcePayload,
    required ZorphyNodeIr target,
    required Map<String, List<PolymorphicField>> fields,
  }) {
    // The target's type arguments bind the SOURCE's type parameters
    // positionally, so the arities must agree. A generic target under a
    // source of a different arity cannot be constructed here — withhold the
    // method, the same fail-closed posture the matcher takes for its arms.
    final targetIsGeneric = target.typeParameters.isNotEmpty;
    if (targetIsGeneric &&
        target.typeParameters.length != source.typeParameters.length) {
      return null;
    }
    // The source's parameters flow into the target's declaration, so each
    // target bound must be satisfied by the corresponding source bound:
    // `changeToNarrow` on `BroadMorphing<T extends num>` would return
    // `Narrow<T>` with `T` only satisfying `num` — a
    // `type_argument_not_matching_bounds` in every build of the hierarchy.
    // Withhold the method instead (the check is textual and conservative —
    // see [PolymorphicClassEmitter.typeParameterSatisfies]).
    for (var i = 0; i < target.typeParameters.length; i++) {
      if (!PolymorphicClassEmitter.typeParameterSatisfies(
        source.typeParameters[i],
        target.typeParameters[i],
      )) {
        return null;
      }
    }
    final sourceParameters = PolymorphicClassEmitter.bareParameterNames(
      source.typeParameters,
    );
    final targetName = target.cleanName;
    final targetType = targetIsGeneric
        ? '$targetName<${sourceParameters.join(', ')}>'
        : targetName;

    // The target's payload is read in the SOURCE extension's scope: a field
    // the target declares as `U get value` is `T get value` here, and an
    // unsubstituted `required U value` parameter would not compile.
    final targetPayload = _payload(
      target,
      fields,
      scopeParameters: sourceParameters,
    );

    final parameters = <Parameter>[];
    final arguments = <String>[];

    for (final field in targetPayload.values) {
      final name = field.name;
      final sourceField = sourcePayload[name];
      final shared =
          sourceField != null &&
          _bareType(sourceField.type) == _bareType(field.type);

      if (shared && !field.isNullable && !sourceField.isNullable) {
        // A shared `$Parent` field, non-nullable on both sides: copy it off
        // the receiver verbatim. This is the reference-preservation path —
        // the argument resolves to `this.<name>`, never a clone.
        arguments.add('$name: $name');
        continue;
      }
      if (shared && field.isNullable) {
        // A nullable target field: an optional override, and an unset one
        // keeps the receiver's value.
        parameters.add(_parameter(field, required: false));
        arguments.add('$name: $name ?? this.$name');
        continue;
      }
      // Either target-owned, or shared by name but typed differently (a
      // covariant sibling pair): the caller supplies it as the target
      // declares it.
      parameters.add(_parameter(field, required: !field.isNullable));
      arguments.add('$name: $name');
    }

    // Last word: every target field must have an argument, or the
    // constructor call does not compile. The loop above always adds one —
    // this guard exists for the reader, and to keep a future parameter
    // policy from emitting silently broken bodies.
    if (arguments.length != targetPayload.length) return null;

    return Method((m) {
      m.name = 'changeTo$targetName';
      m.returns = referType(targetType);
      m.optionalParameters.addAll(parameters);
      // `fromTrusted`, not an unnamed constructor call: a concrete leaf
      // declares `fromTrusted` and — when it has fields — nothing else, so
      // `Ready(...)` would not compile. A field-less leaf carries an unnamed
      // const constructor too, but one canonical form keeps every body
      // uniform.
      m.body = Code('return $targetType.fromTrusted(${arguments.join(', ')});');
    });
  }

  /// The full payload of [node] — own fields first, then each ancestor's,
  /// nearest first, the first declaration of a name winning — keyed by name.
  ///
  /// Every field is rebound into the [scopeParameters] scope (the source
  /// extension's type parameters): an ancestor's or the target's declaration
  /// names ITS OWN parameters, which are not in scope where the payload is
  /// read. The binding is positional, the same one the `extends` clause
  /// establishes.
  Map<String, PolymorphicField> _payload(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields, {
    required List<String> scopeParameters,
  }) {
    final payload = <String, PolymorphicField>{};
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      final ownerParameters = PolymorphicClassEmitter.bareParameterNames(
        owner.typeParameters,
      );
      for (final field
          in fields[nodeMapKey(owner)] ?? const <PolymorphicField>[]) {
        if (node.isComputedMember(field.name)) continue;
        payload.putIfAbsent(
          field.name,
          () => PolymorphicClassEmitter.substituteFieldScope(
            field,
            ownerParameters,
            scopeParameters,
          ),
        );
      }
    }
    return payload;
  }

  /// The declared type stripped to its comparable spelling: the `$` prefixes
  /// lowered and a trailing `?` dropped. Nullability never blocks sharing —
  /// the parameter branches above handle it — only a different bare type
  /// does.
  static String _bareType(String type) {
    final lowered = type.replaceAll(r'$', '').trim();
    return lowered.endsWith('?')
        ? lowered.substring(0, lowered.length - 1)
        : lowered;
  }

  static Parameter _parameter(
    PolymorphicField field, {
    required bool required,
  }) => Parameter((p) {
    p.name = field.name;
    // Lower `$` exactly as the `fromTrusted` constructor, the storage field
    // and `copyWith` do: a recursive or sibling-variant field keeps its
    // abstract source spelling (`$$Root`, `$Variant`) in [emittedType], and a
    // parameter that names it would not resolve in the generated library —
    // the `fromTrusted` call the body forwards to wants the CONCRETE type
    // (#460). `_lowerType` strips the `$`/`$$` marker, mapping the source
    // type to its generated class name.
    p.type = referType(_lowerType(field.emittedType));
    p.named = true;
    p.required = required;
  });

  /// The declared type with the `$`/`$$` abstract-base marker stripped —
  /// the same lowering [PolymorphicClassEmitter] applies to every other
  /// emitted surface.
  static String _lowerType(String type) => type.replaceAll(r'$', '');
}
