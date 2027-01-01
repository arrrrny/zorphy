/// Member-builder stage, wire/envelope half.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchMemberStageEnvelope on PolymorphicPatchEmitter {
  /// `compose` for a concrete patch: `next`'s set fields win, this one's fill
  /// the rest. Kinds must match — merging a sibling subtype's patch, or a
  /// subtype patch into a shared one, would silently drop the other side's
  /// subtype-only fields.
  ///
  /// [parameterType] is the root patch for a hierarchy leaf (the guard then
  /// narrows it) and `ZorphyPatch<<Subtype>>` for a standalone patch, whose
  /// own type would make the guard dead code.
  Method _concreteComposeMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    String? parameterType,
  }) => Method((m) {
    final nextType = parameterType ?? '${root}Patch';
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = parameterType == null
            ..type = referType(nextType);
        }),
      );
    m.annotations.add(refer('override'));

    // `next` is statically the ROOT patch (or `ZorphyPatch<T>` for a
    // standalone patch). The type guard is what promotes it for the fields
    // below, and it is also the loud failure every concrete patch needs:
    // composing a SIBLING's patch would silently drop that sibling's fields,
    // and a shared patch composed with a SUBTYPE patch would drop the
    // subtype's own fields the same way. The guard fires for both directions,
    // so neither is a silent data loss.
    //
    // For a standalone patch the guard must run BEFORE `return next`: `next`
    // is the interface type there, so the identity-law line only type-checks
    // once the guard has promoted it.
    final guard = <String>[
      'if (next is! $selfName) {',
      '  throw ArgumentError.value(next, \'next\', '
          '\'$selfName cannot compose \${next.runtimeType}\');',
      '}',
    ];
    final lines = <String>['if (next.isEmpty) return this;'];
    if (parameterType != null) lines.addAll(guard);
    lines.add('if (isEmpty) return next;');
    if (parameterType == null) lines.addAll(guard);
    if (fields.isEmpty) {
      lines.add('return this;');
    } else {
      final args = fields.map(_composeArgument).join(', ');
      lines.add('return $selfName($args);');
    }
    m.body = Code(lines.join('\n'));
  });

  /// `invert` for a concrete patch: the prior value of every field it sets.
  ///
  /// The parameter stays ROOT-typed — it is what the contract declares, and a
  /// covariance-narrowed version would not be a valid override — while the
  /// return type narrows to the concrete patch, which IS covariant.
  Method _concreteInvertMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    required String entityName,
    required bool guardKind,
  }) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType(selfName)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = Block.of([refer('this').returned.statement]);
      return;
    }

    // `before` is statically the ROOT; promote it to this patch's own entity
    // so subtype-only fields resolve. A wrong-element call must fail loudly.
    // The shared patch reads only root fields, so its parameter needs no
    // narrowing; a subtype patch guards the element kind so a sibling's prior
    // value is never read off a mismatched entity.
    final shared = <String>[];
    if (guardKind) {
      shared.add('if (before is! $entityName) {');
      shared.add(
        '  throw ArgumentError.value(before, \'before\', '
        '\'$selfName cannot invert \${before.runtimeType}\');',
      );
      shared.add('}');
    }
    final args = fields.map(_invertArgument).join(', ');
    m.body = Code([...shared, 'return $selfName($args);'].join('\n'));
  });

  /// `toWire` for a concrete patch: only the fields it actually sets.
  Method _concreteToWireMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toWire'
          ..returns = referType('Map<String, Object?>');
        m.annotations.add(refer('override'));

        if (fields.isEmpty) {
          m.body = const Code('return const {};');
          return;
        }

        final lines = <String>['final wire = <String, Object?>{};'];
        for (final field in fields) {
          if (field.ignore) continue;
          lines.add(_wireLines(field));
        }
        lines.add('return wire;');
        m.body = Code(lines.join('\n'));
      });

  Parameter _covariantTarget(String type) => Parameter((p) {
    p
      ..name = 'target'
      ..covariant = true
      ..type = referType(type);
  });

  /// `toEnvelope()` — the polymorphic envelope a concrete patch travels in.
  ///
  /// `entityType` names the ENTITY the ops belong to and `patchKind` names the
  /// discriminator a receiver dispatches on: `shared` for the hierarchy-wide
  /// patch, the subtype name for a narrowing one. The two differ on purpose —
  /// a subtype patch is still about that subtype's entity, while `shared` is
  /// the only kind that is not an entity name.
  Method _concreteToEnvelopeMethod({
    required String entityType,
    required List<NameTypeClassComment> fields,
    required String patchKind,
  }) => Method((m) {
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
    // The principal key is caller-supplied transport metadata: a name-only
    // patch cannot know which row it targets, and no ID edit is synthesized
    // into ops (#215).
    m.body = Code(
      'return <String, Object?>{'
      "'$_entityTypeKey': '$entityType', "
      "'$_patchKindKey': '$patchKind', "
      "'$_principalKeyKey': principalKey, "
      "'$_opsKey': toWire(),"
      '};',
    );
  });

  /// The envelope key naming the entity (or hierarchy root) type.
  static const String _entityTypeKey = 'entityType';

  /// The envelope key naming which patch class the ops belong to.
  static const String _patchKindKey = 'patchKind';

  /// The envelope key carrying a patch's own `toWire()` map.
  static const String _opsKey = 'ops';

  /// The envelope key carrying the principal key of the targeted row.
  static const String _principalKeyKey = 'principalKey';

  /// Rejects a field whose name is an envelope key: a bare `toWire()` map and
  /// an envelope share one key namespace, so such a field would be misread as
  /// metadata (#215). Refusing it at generation time keeps the wire contract
  /// unambiguous instead of failing silently at decode time.
  void _requireNoReservedFields(List<NameTypeClassComment> fields) {
    for (final field in fields) {
      final wire = _wireKey(field);
      final member = wire.startsWith('_') ? wire.substring(1) : wire;
      if (ZorphyPatchWire.reservedEnvelopeKeys.contains(member)) {
        throw ArgumentError.value(
          member,
          'fields',
          'is a reserved patch envelope key '
              '(${ZorphyPatchWire.reservedEnvelopeKeys.join(', ')}) '
              'and cannot be a patch field',
        );
      }
    }
  }

  void _requireSubtypes(List<String> subtypeNames) {
    if (subtypeNames.isEmpty) {
      throw ArgumentError.value(
        subtypeNames,
        'subtypeNames',
        'a polymorphic root patch needs at least one concrete subtype to '
            'dispatch to — a root with none can never be applied',
      );
    }
  }

  String _clean(String name) => name.replaceAll(r'$', '');

  String _memberName(String name) =>
      name.startsWith('_') ? name.substring(1) : name;

  List<String>? _typeArguments(String type) {
    final open = type.indexOf('<');
    if (open < 0) return null;
    if (!type.endsWith('>')) return null;
    final inner = type.substring(open + 1, type.length - 1);
    final args = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < inner.length; i++) {
      final char = inner[i];
      if (char == '<') depth++;
      if (char == '>') depth--;
      if (char == ',' && depth == 0) {
        args.add(inner.substring(start, i).trim());
        start = i + 1;
      }
    }
    args.add(inner.substring(start).trim());
    return args;
  }
}
