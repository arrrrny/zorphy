/// Method-level helpers: the intermediate apply method and the fluent
/// per-field builders.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchMethodHelpers on PolymorphicPatchEmitter {
  /// The intermediate patch's `apply`: dispatch each concrete leaf under the
  /// intermediate to its own `copyWith`, writing only the fields this patch
  /// carries (the intermediate's payload) and leaving leaf-only fields intact.
  Method _intermediateApplyMethod(
    String intermediate,
    List<NameTypeClassComment> fields,
    List<String> leafNames,
    Map<String, Map<String, String>> leafFieldTypes,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(intermediate)
      ..requiredParameters.add(_covariantTarget(intermediate));
    m.annotations.add(refer('override'));

    if (leafNames.isEmpty) {
      // No concrete leaf to dispatch to: the only honest answer is the loud
      // failure the shared patch uses for an unmatched target.
      m.body = Code(
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
    } else {
      final lines = <String>['if (isEmpty) return target;'];
      for (final leafName in leafNames) {
        final leaf = _clean(leafName);
        lines.add('if (target is $leaf) {');
        lines.add('return target.copyWith(');
        for (final f in fields) {
          final narrowed = leafFieldTypes[leaf]?[f.name];
          lines.add(
            '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
          );
        }
        lines.add(');');
        lines.add('}');
      }
      lines.add(
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
      m.body = Code(lines.join('\n'));
    }
  });

  /// The fluent builder for [field]: `with<Name>(value)` returns a NEW patch
  /// with every other field carried over and this one set.
  ///
  /// The patches are immutable values, so the builder is a copy-with rather
  /// than the mutating map write the legacy `PatchBase` surface uses; the
  /// call shape a consumer writes (`patch = patch.withId('…')`) is the same.
  Method _fluentBuilder({
    required String patchName,
    required NameTypeClassComment field,
    required List<NameTypeClassComment> fields,
  }) {
    final member = _memberName(field.name);
    final capitalized =
        member.substring(0, 1).toUpperCase() + member.substring(1);
    final args = <String>[
      for (final f in fields)
        f.name == field.name
            ? '${_memberName(f.name)}: PatchValue.set(value)'
            : '${_memberName(f.name)}: this.${_memberName(f.name)}',
    ];
    return Method((m) {
      m
        ..name = 'with$capitalized'
        ..returns = referType(patchName)
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'value'
              ..type = referType(_concreteType(field.type));
          }),
        );
      m.body = Code('return $patchName(${args.join(', ')});');
    });
  }
}
