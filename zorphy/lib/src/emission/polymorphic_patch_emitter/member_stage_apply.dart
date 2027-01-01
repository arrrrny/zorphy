/// Member-builder stage, apply/compose/invert half.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchMemberStageApply on PolymorphicPatchEmitter {
  /// The root's `compose`, abstract. Takes the root patch so the whole
  /// hierarchy composes through one type.
  Method _rootComposeMethod(String root) => Method((m) {
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = true
            ..type = referType('${root}Patch');
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `invert`, abstract: it captures what it needs from a root.
  Method _rootInvertMethod(String root) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `toWire`, abstract.
  Method _rootToWireMethod(List<NameTypeClassComment> fields) => Method((m) {
    m
      ..name = 'toWire'
      ..returns = referType('Map<String, Object?>');
    m.annotations.add(refer('override'));
  });

  /// The root's `toEnvelope`, abstract — every concrete patch answers with the
  /// envelope its own class name requires.
  Method _rootToEnvelopeMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toEnvelope'
          ..returns = referType('Map<String, Object?>')
          ..optionalParameters.add(
            Parameter((p) {
              p
                ..name = 'principalKey'
                ..named = true
                ..type = referType('Object?');
            }),
          );
      });

  /// The shared patch's `apply`: dispatch each concrete subtype to its own
  /// patch, so the target keeps its subtype and its own fields survive.
  Method _sharedApplyMethod(
    String root,
    List<NameTypeClassComment> fields,
    List<String> subtypeNames,
    Map<String, Map<String, String>> subtypeFieldTypes,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(root)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'target'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    final lines = <String>['if (isEmpty) return target;'];
    for (final subtypeName in subtypeNames) {
      final subtype = _clean(subtypeName);
      // Dispatch through `copyWith`, the one rebuild surface every generated
      // entity carries. Emitting `CirclePatch(...)` here would couple the root
      // to a class the root's own library may never declare — the analyze gate
      // emits roots alone, and #142 withholds sealing across libraries — so the
      // dispatch must survive a subtype patch that does not exist.
      lines.add('if (target is $subtype) {');
      // The patch carries the ROOT's declaration of each shared field, so a
      // covariant redeclaration (`$$Node.payload: $DraftA`,
      // `$Child.payload: $DraftB`) makes `valueOrNull` a `DraftA?` while this
      // arm's `copyWith(payload: …)` expects `DraftB?`. The subtype is known
      // HERE, so the narrowed type — when the subtype declares its own — is
      // what the write must cast to.
      lines.add('return target.copyWith(');
      for (final f in fields) {
        final narrowed = subtypeFieldTypes[subtype]?[f.name];
        // The entity parameter is named `target`: qualify the PATCH field
        // with `this` so a field named `target` is not shadowed by it.
        lines.add(
          '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
        );
      }
      lines.add(');');
      lines.add('}');
    }
    lines.add(
      'throw ArgumentError.value(target, \'target\', '
      '\'${root}Patch cannot apply to \${target.runtimeType}\');',
    );
    m.body = Code(lines.join('\n'));
  });

  /// The subtype's `apply`, narrowed to the subtype.
  Method _subtypeApplyMethod(
    String subtype,
    List<NameTypeClassComment> fields,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(subtype)
      ..requiredParameters.add(_covariantTarget(subtype));
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = Block.of([refer('target').returned.statement]);
      return;
    }

    // Rebuild through the entity's own copyWith: the patch never mutates, and
    // an unchanged field keeps the target's value by not being passed.
    final lines = <String>[
      'if (isEmpty) return target;',
      'return target.copyWith(',
    ];
    for (final field in fields) {
      lines.add('  ${_applyArgument(field)}');
    }
    lines.add(');');
    m.body = Code(lines.join('\n'));
  });

  /// `static diff(previous, next)` for the ABSTRACT root patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// The sealed root patch is abstract and cannot be instantiated, so the diff
  /// builds the concrete `<Root>SharedPatch` (which IS a `<Root>Patch`): an
  /// O(1) `identical` fast path returns the empty shared patch, then each
  /// shared field is set only when it changed.
  Method _rootDiffMethod(String root, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(root)}Patch';
        final sharedName =
            '${_clean(root)}${PolymorphicPatchEmitter.sharedPatchSuffix}';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(root);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(root);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $sharedName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $sharedName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });

  /// `static diff(previous, next)` for a concrete or standalone patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// An O(1) `identical` fast path returns the canonical empty patch, then
  /// each field is recorded only when it changed, so unchanged fields stay
  /// [PatchValue.unchanged] and never reach the wire. Every field is compared
  /// by value and the whole new value is set: the polymorphic patch carries a
  /// typed [PatchValue] per field, so a nested node, a list or a map is
  /// replaced wholesale rather than as a delta — the granular delta algebra
  /// lives on the legacy legacy patch emitter surface, whose field map is untyped.
  Method _diffMethod(String entityName, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(entityName)}Patch';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(entityName);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(entityName);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $patchName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $patchName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });
}
