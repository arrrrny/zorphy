/// Self-verifying runnable example for `package:zorphy_annotation`.
///
/// Covers `REQ-01` through `REQ-07` from `EXAMPLE_PLAN.md`:
/// - `REQ-01`: Archetypes, field annotations, base contracts & intent digests
/// - `REQ-02`: Wire contracts, depth guards, codec table & boundary results
/// - `REQ-03`: Patch algebra, list/map deltas, wire patches & lenses
/// - `REQ-04`: Reflection-free descriptors & key digests
/// - `REQ-05`: Deep collection equality & hashing
/// - `REQ-06`: Legacy query filters, sorts & iterable extensions
/// - `REQ-07`: Extended `ZorphyFilter` / `ZorphySort` AST & `meta` re-export
///
/// Run from `zorphy_annotation/example/`:
/// ```bash
/// dart pub get
/// dart run
/// ```
library;

import 'package:zorphy_annotation/zorphy.dart' as core;
import 'package:zorphy_annotation/zorphy_annotation.dart';

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

void _expectThrows<E extends Object>(void Function() body, String message) {
  var threw = false;
  try {
    body();
  } on E {
    threw = true;
  }
  _expect(threw, message);
}

// ── Fixtures for REQ-01..REQ-07 ──────────────────────────────────────────────

enum _PatchField { title, count, tags, meta, child }

@immutable
final class _SampleValue implements ZorphyValueBase {
  final String label;
  const _SampleValue(this.label);

  @override
  bool operator ==(Object other) =>
      other is _SampleValue && other.label == label;

  @override
  int get hashCode => label.hashCode;
}

final class _SampleEntity
    implements ZorphyEntityBase<String>, ZorphyBoundedWireEncodable {
  final String id;
  final String title;
  final String? note;
  final int count;
  final bool active;
  final List<String> tags;
  final Map<String, Object?> meta;
  final _SampleValue child;

  const _SampleEntity({
    required this.id,
    required this.title,
    this.note,
    required this.count,
    required this.active,
    this.tags = const [],
    this.meta = const {},
    this.child = const _SampleValue('default'),
  });

  @override
  Map<String, Object?> toWire({
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
  }) {
    if (depth > maxDepth) {
      throw RangeError('Wire depth $depth exceeds maxDepth $maxDepth');
    }
    return {
      'id': id,
      'title': title,
      'note': note,
      'count': count,
      'active': active,
      'tags': tags,
      'meta': meta,
      'child': {'label': child.label},
    };
  }

  static ZorphyBoundaryResult<_SampleEntity> decodeWire(
    Map<String, Object?> raw, {
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    if (depth > maxDepth) {
      return BoundaryErr(
        targetType: 'SampleEntity',
        violations: [
          FieldViolation(
            path: '/',
            expected: 'depth <= $maxDepth',
            actual: '$depth',
            code: 'max_depth_exceeded',
          ),
        ],
      );
    }
    final violations = <FieldViolation>[];
    if (mode == ZorphyWireMode.strict) {
      const allowed = {
        'id',
        'title',
        'note',
        'count',
        'active',
        'tags',
        'meta',
        'child',
      };
      for (final key in raw.keys) {
        if (!allowed.contains(key)) {
          violations.add(
            FieldViolation(
              path: '/$key',
              expected: 'known field',
              actual: 'unexpected key',
              code: 'unknown_key',
            ),
          );
        }
      }
    }
    final id = raw['id'];
    final title = raw['title'];
    if (id is! String) {
      violations.add(
        FieldViolation(
          path: '/id',
          expected: 'String',
          actual: '${id.runtimeType}',
          code: 'invalid_type',
        ),
      );
    }
    if (title is! String) {
      violations.add(
        FieldViolation(
          path: '/title',
          expected: 'String',
          actual: '${title.runtimeType}',
          code: 'invalid_type',
        ),
      );
    }
    if (violations.isNotEmpty) {
      return BoundaryErr(targetType: 'SampleEntity', violations: violations);
    }
    return BoundaryOk(
      _SampleEntity(
        id: id as String,
        title: title as String,
        note: raw['note'] as String?,
        count: (raw['count'] as int?) ?? 0,
        active: (raw['active'] as bool?) ?? true,
        tags: (raw['tags'] as List<Object?>?)?.cast<String>() ?? const [],
        meta: (raw['meta'] as Map<String, Object?>?) ?? const {},
        child: _childFromWire(raw['child']),
      ),
    );
  }

  static _SampleValue _childFromWire(Object? raw) =>
      raw is Map<String, Object?> && raw['label'] is String
      ? _SampleValue(raw['label'] as String)
      : const _SampleValue('default');

  _SampleEntity copyWith({
    String? title,
    Object? note = _keep,
    int? count,
    List<String>? tags,
    Map<String, Object?>? meta,
    _SampleValue? child,
  }) => _SampleEntity(
    id: id,
    title: title ?? this.title,
    note: identical(note, _keep) ? this.note : note as String?,
    count: count ?? this.count,
    active: active,
    tags: tags ?? this.tags,
    meta: meta ?? this.meta,
    child: child ?? this.child,
  );
}

const Object _keep = Object();

final class _SampleState implements ZorphyStateBase {
  final String label;
  const _SampleState(this.label);
}

final class _SampleUnion implements ZorphyUnionBase {
  final String tag;
  const _SampleUnion(this.tag);
}

final class _SampleIntent implements ZorphyIntentBase, ZorphyIntentDigestible {
  final String name;
  final Map<String, Object?> payload;

  const _SampleIntent(this.name, this.payload);

  @override
  String intentDigest() => ZorphyIntentDigest.compute(name, payload);
}

final class _SamplePatch extends PatchBase<_SampleEntity, _PatchField> {
  _SamplePatch([super.patchMap]);
  const _SamplePatch.empty() : super.empty();

  @override
  bool get isEmpty => patchMap.isEmpty;

  @override
  String wireNameFor(_PatchField key) => key.name;

  @override
  _SampleEntity apply(_SampleEntity target) {
    var next = target;
    for (final entry in patchMap.entries) {
      switch (entry.key) {
        case _PatchField.title:
          next = next.copyWith(title: entry.value as String);
        case _PatchField.count:
          next = next.copyWith(count: entry.value as int);
        case _PatchField.tags:
          final op = entry.value;
          if (op is ListPatchDelta<String>) {
            next = next.copyWith(tags: op.apply(next.tags));
          } else if (op is List<String>) {
            next = next.copyWith(tags: op);
          }
        case _PatchField.meta:
          final op = entry.value;
          if (op is MapPatchDelta<String, Object?>) {
            next = next.copyWith(meta: op.apply(next.meta));
          }
        case _PatchField.child:
          final op = entry.value;
          if (op is _SampleValue) {
            next = next.copyWith(child: op);
          } else if (op
              is PatchNested<_SampleValue, ZorphyPatch<_SampleValue>>) {
            next = next.copyWith(child: op.apply(next.child));
          }
      }
    }
    return next;
  }

  @override
  ZorphyPatch<_SampleEntity> compose(ZorphyPatch<_SampleEntity> next) {
    if (next is! _SamplePatch) {
      throw ArgumentError('Expected _SamplePatch');
    }
    final merged = Map<_PatchField, Object?>.of(patchMap);
    merged.addAll(next.patchMap);
    return _SamplePatch(merged);
  }

  @override
  ZorphyPatch<_SampleEntity> invert(_SampleEntity base) {
    final inverse = <_PatchField, Object?>{};
    for (final key in patchMap.keys) {
      switch (key) {
        case _PatchField.title:
          inverse[key] = base.title;
        case _PatchField.count:
          inverse[key] = base.count;
        case _PatchField.tags:
          inverse[key] = base.tags;
        case _PatchField.meta:
          inverse[key] = MapPatchDelta.diff(
            (patchMap[key] as MapPatchDelta<String, Object?>).apply(base.meta),
            base.meta,
          );
        case _PatchField.child:
          inverse[key] = base.child;
      }
    }
    return _SamplePatch(inverse);
  }
}

final class _SampleValuePatch implements ZorphyPatch<_SampleValue> {
  final String? label;
  const _SampleValuePatch({this.label});

  @override
  Set<String> get changedPaths => label == null ? const {} : const {'/label'};

  @override
  bool get isEmpty => label == null;

  @override
  bool get isNotEmpty => !isEmpty;

  @override
  _SampleValue apply(_SampleValue base) =>
      label == null ? base : _SampleValue(label!);

  @override
  ZorphyPatch<_SampleValue> compose(ZorphyPatch<_SampleValue> next) => next;

  @override
  ZorphyPatch<_SampleValue> invert(_SampleValue base) =>
      _SampleValuePatch(label: base.label);

  @override
  Map<String, Object?> toWire() => {if (label != null) 'label': label};
}

String _encodeKeyDigest(List<(String, Object?)> components) =>
    components.map((entry) {
      final (name, value) = entry;
      final encoded = value == null ? '~' : '=$value';
      return '${name.length}:$name^@${encoded.length}:$encoded|';
    }).join();

final class _SingleEntityDescriptor
    implements
        ZorphySingleKeyDigestible<_SampleEntity>,
        ZorphyPatchWireDecodable<_SampleEntity>,
        ZorphyKeyMapDigestible<_SampleEntity> {
  const _SingleEntityDescriptor();

  static final _idField = ZorphyDescriptorField<_SampleEntity, Object?>(
    'id',
    (e) => e.id,
  );
  static final _titleField = ZorphyDescriptorField<_SampleEntity, Object?>(
    'title',
    (e) => e.title,
  );

  @override
  String get typeName => 'SampleEntity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?>, int)? get migrateWire =>
      null;

  @override
  List<ZorphyDescriptorField<_SampleEntity, Object?>> get fields => [
    _idField,
    _titleField,
  ];

  @override
  List<ZorphyDescriptorField<_SampleEntity, Object?>> get principalKeyFields =>
      [_idField];

  @override
  ZorphyDescriptorField<_SampleEntity, Object?> get principalKeyField =>
      _idField;

  @override
  List<ZorphyIndex<_SampleEntity>> get indexes => const [
    ZorphyIndex<_SampleEntity>(#title, name: 'by_title'),
  ];

  @override
  Object principalKeyOf(_SampleEntity entity) => entity.id;

  @override
  ZorphyDescriptorField<_SampleEntity, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    final normalized = jsonPointer.startsWith('/')
        ? jsonPointer.substring(1)
        : jsonPointer;
    for (final field in fields) {
      if (field.name == normalized) return field;
    }
    return null;
  }

  @override
  Map<String, Object?> toWire(_SampleEntity entity) => entity.toWire();

  @override
  ZorphyBoundaryResult<_SampleEntity> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => _SampleEntity.decodeWire(raw, mode: mode);

  @override
  ZorphyPatch<_SampleEntity> diff(_SampleEntity previous, _SampleEntity next) {
    final changes = <_PatchField, Object?>{};
    if (previous.title != next.title) changes[_PatchField.title] = next.title;
    if (previous.count != next.count) changes[_PatchField.count] = next.count;
    return _SamplePatch(changes);
  }

  @override
  _SampleEntity applyPatch(
    _SampleEntity entity,
    ZorphyPatch<_SampleEntity> patch,
  ) => patch.apply(entity);

  @override
  Set<String> conflictingPaths(
    ZorphyPatch<_SampleEntity> a,
    ZorphyPatch<_SampleEntity> b,
  ) => a.conflictingPaths(b);

  @override
  ZorphyPatch<_SampleEntity> composePatches(
    ZorphyPatch<_SampleEntity> base,
    ZorphyPatch<_SampleEntity> next,
  ) => base.composePatches(next);

  @override
  Map<String, Object?> encodeKey(_SampleEntity entity) => {'id': entity.id};

  @override
  ZorphyBoundaryResult<void> validateKey(_SampleEntity entity) =>
      const BoundaryOk<void>(null);

  @override
  String keyDigest(_SampleEntity entity) => keyDigestOf(entity.id);

  @override
  String keyDigestOf(Object key) => _encodeKeyDigest([('id', key)]);

  @override
  Object? keyComponent(_SampleEntity entity, String field) =>
      field == 'id' ? entity.id : null;

  @override
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key) {
    final id = key['id'];
    if (id is String) return BoundaryOk<Object?>(id);
    return BoundaryErr<Object?>(
      targetType: 'SampleEntityKey',
      violations: [
        FieldViolation(
          path: '/id',
          expected: 'String',
          actual: '${id.runtimeType}',
          code: 'missing_principal_key',
        ),
      ],
    );
  }

  @override
  ZorphyBoundaryResult<String> keyDigestFromMap(Map<String, Object?> key) =>
      decodeKey(key).fold(
        (decoded) => BoundaryOk(keyDigestOf(decoded!)),
        (err) =>
            BoundaryErr(targetType: err.targetType, violations: err.violations),
      );

  @override
  ZorphyBoundaryResult<ZorphyPatch<_SampleEntity>> patchFromWire(
    Map<String, Object?> raw,
  ) {
    final ops = raw[ZorphyPatchWire.opsKey];
    if (ops is! Map<String, Object?>) {
      return const BoundaryErr(
        targetType: 'SampleEntityPatch',
        violations: [
          FieldViolation(
            path: '/ops',
            expected: 'Map<String, Object?>',
            actual: 'invalid',
          ),
        ],
      );
    }
    final changes = <_PatchField, Object?>{};
    if (ops.containsKey('title')) {
      changes[_PatchField.title] = ops['title'];
    }
    return BoundaryOk(_SamplePatch(changes));
  }
}

typedef _CompositeKey = ({String tenant, String? code});

final class _CompositeEntity implements ZorphyEntityBase<_CompositeKey> {
  final String tenant;
  final String? code;
  const _CompositeEntity({required this.tenant, required this.code});
}

final class _CompositeDescriptor
    implements ZorphyCompositeKeyDigestible<_CompositeEntity, _CompositeKey> {
  const _CompositeDescriptor();

  static final _tenantField = ZorphyDescriptorField<_CompositeEntity, Object?>(
    'tenant',
    (e) => e.tenant,
  );
  static final _codeField = ZorphyDescriptorField<_CompositeEntity, Object?>(
    'code',
    (e) => e.code,
  );

  @override
  String get typeName => 'CompositeEntity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?>, int)? get migrateWire =>
      null;

  @override
  List<ZorphyDescriptorField<_CompositeEntity, Object?>> get fields => [
    _tenantField,
    _codeField,
  ];

  @override
  List<ZorphyDescriptorField<_CompositeEntity, Object?>>
  get principalKeyFields => [_tenantField, _codeField];

  @override
  List<ZorphyIndex<_CompositeEntity>> get indexes => const [];

  @override
  ZorphyDescriptorField<_CompositeEntity, Object?>? fieldByPath(
    String jsonPointer,
  ) => null;

  @override
  Map<String, Object?> toWire(_CompositeEntity entity) => {
    'tenant': entity.tenant,
    'code': entity.code,
  };

  @override
  ZorphyBoundaryResult<_CompositeEntity> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => BoundaryOk(
    _CompositeEntity(
      tenant: raw['tenant'] as String,
      code: raw['code'] as String?,
    ),
  );

  @override
  ZorphyPatch<_CompositeEntity> diff(
    _CompositeEntity previous,
    _CompositeEntity next,
  ) => throw UnimplementedError();

  @override
  _CompositeEntity applyPatch(
    _CompositeEntity entity,
    ZorphyPatch<_CompositeEntity> patch,
  ) => patch.apply(entity);

  @override
  Set<String> conflictingPaths(
    ZorphyPatch<_CompositeEntity> a,
    ZorphyPatch<_CompositeEntity> b,
  ) => a.conflictingPaths(b);

  @override
  ZorphyPatch<_CompositeEntity> composePatches(
    ZorphyPatch<_CompositeEntity> base,
    ZorphyPatch<_CompositeEntity> next,
  ) => base.composePatches(next);

  @override
  Map<String, Object?> encodeKey(_CompositeEntity entity) => {
    'tenant': entity.tenant,
    'code': entity.code,
  };

  @override
  ZorphyBoundaryResult<void> validateKey(_CompositeEntity entity) {
    if (entity.code == null) {
      return const BoundaryErr(
        targetType: 'CompositeEntity',
        violations: [
          FieldViolation(
            path: '/code',
            expected: 'non-null String',
            actual: 'null',
            code: 'missing_principal_key',
          ),
        ],
      );
    }
    return const BoundaryOk<void>(null);
  }

  @override
  String keyDigest(_CompositeEntity entity) =>
      keyDigestOf((tenant: entity.tenant, code: entity.code));

  @override
  String keyDigestOf(_CompositeKey key) =>
      _encodeKeyDigest([('tenant', key.tenant), ('code', key.code)]);

  @override
  Object? keyComponent(_CompositeEntity entity, String field) =>
      switch (field) {
        'tenant' => entity.tenant,
        'code' => entity.code,
        _ => null,
      };

  @override
  ZorphyBoundaryResult<_CompositeKey> decodeKey(Map<String, Object?> key) {
    final tenant = key['tenant'];
    final code = key['code'];
    if (tenant is! String) {
      return BoundaryErr(
        targetType: 'CompositeKey',
        violations: [
          FieldViolation(
            path: '/tenant',
            expected: 'String',
            actual: '${tenant.runtimeType}',
            code: 'missing_principal_key',
          ),
        ],
      );
    }
    if (code != null && code is! String) {
      return BoundaryErr(
        targetType: 'CompositeKey',
        violations: [
          FieldViolation(
            path: '/code',
            expected: 'String?',
            actual: '${code.runtimeType}',
          ),
        ],
      );
    }
    return BoundaryOk((tenant: tenant, code: code as String?));
  }
}

final class _SampleValueDescriptor
    implements ZorphyValueDescriptor<_SampleValue> {
  const _SampleValueDescriptor();

  @override
  String get typeName => 'SampleValue';

  @override
  List<ZorphyDescriptorField<_SampleValue, Object?>> get fields => [
    ZorphyDescriptorField<_SampleValue, Object?>('label', (v) => v.label),
  ];

  @override
  ZorphyDescriptorField<_SampleValue, Object?>? fieldByPath(
    String jsonPointer,
  ) => jsonPointer == '/label' || jsonPointer == 'label' ? fields.first : null;

  @override
  Map<String, Object?> toWire(_SampleValue entity) => {'label': entity.label};

  @override
  ZorphyBoundaryResult<_SampleValue> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => BoundaryOk(_SampleValue(raw['label'] as String));
}

final class _SampleIntentDescriptor
    implements ZorphyIntentDescriptor<_SampleIntent> {
  const _SampleIntentDescriptor();

  @override
  String get discriminator => 'kind';

  @override
  String get intentName => 'SampleIntent';

  @override
  bool get replaySafe => true;

  @override
  ZorphyBoundaryResult<_SampleIntent> fromWire(Map<String, Object?> raw) =>
      fromWireWith(raw, const {});

  @override
  ZorphyBoundaryResult<_SampleIntent> fromWireWith(
    Map<String, Object?> raw,
    Map<Type, Object? Function(Object?)> decoders,
  ) => BoundaryOk(_SampleIntent(intentName, raw));
}

// ── Requirements ─────────────────────────────────────────────────────────────

void _runReq01() {
  const entitySingle = ZorphyEntity(principalKey: #id);
  const entityComposite = ZorphyEntity(principalKey: [#tenant, #code]);
  const stateAnn = ZorphyState();
  const unionAnn = ZorphyUnion(discriminator: 'type');
  const intentAnn = ZorphyIntent(replaySafe: true, name: 'PlaceOrder');
  const valueAnn = ZorphyValue();
  const domainBool = ZorphyDomainBool();
  const redacted = ZorphyRedacted();
  const mockEmail = ZorphyMock(preset: ZorphyMockPresets.email);
  const mockExample = ZorphyMock(example: 42);
  const fieldMeta = ZorphyField<_SampleEntity, String>(
    name: 'title',
    pointer: '/title',
    wireName: 'title',
  );
  const indexMeta = ZorphyIndex<_SampleEntity>(#title, unique: true);

  _expect(entitySingle.principalKey == #id, 'single principalKey preserved');
  _expect(
    entityComposite.principalKeyComponents.length == 2,
    'composite principalKeyComponents has 2 symbols',
  );
  _expect(stateAnn.discriminator == 'kind', 'default state discriminator');
  _expect(unionAnn.discriminator == 'type', 'custom union discriminator');
  _expect(intentAnn.replaySafe, 'intent replaySafe true');
  _expect(valueAnn.discriminator == 'kind', 'default value discriminator');
  _expect(ZorphyMockPresets.all.contains(mockEmail.preset), 'email preset');
  _expect(mockExample.example == 42, 'mock example value');
  _expect(fieldMeta.pointer == '/title', 'field pointer');
  _expect(indexMeta.unique, 'index unique flag');
  // Touch const markers so all annotation types stay referenced.
  _expect(domainBool.runtimeType == ZorphyDomainBool, 'domainBool marker');
  _expect(redacted.runtimeType == ZorphyRedacted, 'redacted marker');

  const _SampleState('ready');
  const _SampleUnion('ok');

  final intentA = _SampleIntent('CreateOrder', {
    'z': 1,
    'nested': {'b': true, 'a': 'hello'},
  });
  final intentB = _SampleIntent('CreateOrder', {
    'nested': {'a': 'hello', 'b': true},
    'z': 1,
  });
  final intentDiffPayload = _SampleIntent('CreateOrder', {
    'nested': {'a': 'world', 'b': true},
    'z': 1,
  });
  final intentDiffName = _SampleIntent('CancelOrder', {
    'z': 1,
    'nested': {'b': true, 'a': 'hello'},
  });

  final ZorphyIntentBase baseRefA = intentA;
  final ZorphyIntentBase baseRefB = intentB;
  _expect(
    baseRefA.intentDigest() == baseRefB.intentDigest(),
    'canonical SHA-256 digest invariant across nested map key order',
  );
  _expect(
    intentA.intentDigest() != intentDiffPayload.intentDigest(),
    'different payload produces different digest',
  );
  _expect(
    intentA.intentDigest() != intentDiffName.intentDigest(),
    'different intent name produces different digest',
  );
  print('[PASS] REQ-01: Archetypes, Annotations & Bases');
}

void _runReq02() {
  _expect(zorphyWireMaxDepth == 64, 'zorphyWireMaxDepth is 64');
  const entity = _SampleEntity(
    id: 'e1',
    title: 'Alpha',
    count: 1,
    active: true,
  );
  final ZorphyPolymorphicBase poly = entity;
  final wire = poly.toWire(maxDepth: zorphyWireMaxDepth);
  _expect(wire['id'] == 'e1', 'ZorphyPolymorphicWire.toWire works');

  // Depth guard returns BoundaryErr rather than overflowing stack.
  final tooDeep = _SampleEntity.decodeWire(wire, depth: zorphyWireMaxDepth + 1);
  switch (tooDeep) {
    case BoundaryOk():
      throw StateError('Expected BoundaryErr when depth exceeds maxDepth');
    case BoundaryErr(:final targetType, :final violations):
      _expect(targetType == 'SampleEntity', 'BoundaryErr targetType');
      _expect(
        violations.single.code == 'max_depth_exceeded' &&
            violations.single.path == '/',
        'FieldViolation preserves path and code',
      );
  }

  // Strict vs tolerant mode over every ZorphyWireMode value.
  final withExtra = <String, Object?>{...wire, 'extra': 123};
  for (final mode in ZorphyWireMode.values) {
    final res = _SampleEntity.decodeWire(withExtra, mode: mode);
    if (mode == ZorphyWireMode.tolerant) {
      _expect(
        res.isOk && res.getOrThrow().id == 'e1',
        'tolerant accepts extra',
      );
    } else {
      _expect(!res.isOk, 'strict rejects extra key');
    }
  }

  // Wire codec table lookup and unknown tag rejection.
  final table = ZorphyWireCodecTable<ZorphyPolymorphicBase>([
    ZorphyWireCodecEntry<ZorphyPolymorphicBase>(
      typeName: 'SampleEntity',
      matches: (v) => v is _SampleEntity,
      encode: (v) => (v as _SampleEntity).toWire(),
      decode: (raw) => _SampleEntity.decodeWire(raw).valueOrNull,
    ),
  ]);
  final encoded = table.encodeWire(entity);
  _expect(encoded != null, 'codec table encodes registered type');
  _expect(
    table.typeNameOf(entity) == 'SampleEntity',
    'codec table resolves type name',
  );
  _expect(
    table.decodeWire('SampleEntity', encoded!) is _SampleEntity,
    'codec table decodes registered tag',
  );
  _expect(
    table.decodeWire('UnknownType', encoded) == null,
    'codec table rejects unknown tag',
  );
  print('[PASS] REQ-02: Wire Contracts & Boundary Results');
}

void _runReq03() {
  // Every PatchValue variant.
  const unchanged = PatchValue<int>.unchanged();
  const setVal = PatchValue<int>.set(7);
  final deltaVal = PatchValue<List<String>>.delta(
    ListPatchDelta<String>(const [ListAppend<String>('b')]),
  );
  _expect(
    unchanged is PatchUnchanged<int> && unchanged.isUnchanged,
    'unchanged',
  );
  _expect(setVal is PatchSet<int> && setVal.valueOrNull == 7, 'set');
  _expect(deltaVal is PatchDelta<List<String>> && deltaVal.isDelta, 'delta');
  _expect(unchanged.compose(setVal).valueOrNull == 7, 'unchanged + set = set');

  // Every ListPatchOp variant inside ListPatchDelta.
  final baseList = ['a', 'b', 'c'];
  final replaced = const ListPatchDelta<String>([
    ListReplaceAll(['x', 'y']),
  ]).apply(baseList);
  _expect(
    const ListEquality<String>().equals(replaced, ['x', 'y']),
    'replaceAll',
  );

  final listDelta = const ListPatchDelta<String>([
    ListAppend('d'),
    ListUpdateAt(1, 'B'),
    ListRemoveAt(0),
    ListUpsert(2, 'Z', key: 'z'),
    ListRemove(1, key: 'c'),
  ]);
  final appliedList = listDelta.apply(baseList);
  _expect(
    const ListEquality<String>().equals(appliedList, ['B', 'Z']),
    'list delta contents (not masked by later ops)',
  );
  // Intermediate: after ListAppend alone the list must contain 'd', so a later
  // no-op cannot mask an earlier change.
  _expect(
    const ListEquality<String>().equals(
      const ListPatchDelta<String>([ListAppend('d')]).apply(baseList),
      ['a', 'b', 'c', 'd'],
    ),
    'ListAppend intermediate result',
  );

  // Battle-test probe: ListRemoveAt out-of-bounds behavior.
  _expectThrows<RangeError>(
    () => const ListRemoveAt<String>(99).apply(['a']),
    'ListRemoveAt out-of-bounds throws RangeError (documented behavior)',
  );

  // Every MapPatchOp variant inside MapPatchDelta.
  final baseMap = <String, Object?>{'a': 1, 'b': 2};
  final mapReplaced = const MapPatchDelta<String, Object?>([
    MapReplaceAll({'z': 9}),
  ]).apply(baseMap);
  _expect(
    const MapEquality<String, Object?>().equals(mapReplaced, {'z': 9}),
    'map replaceAll',
  );
  final mapDelta1 = const MapPatchDelta<String, Object?>([
    MapPut('c', 3),
    MapRemove('a'),
  ]);
  final mapDelta2 = const MapPatchDelta<String, Object?>([MapPut('d', 4)]);
  final composedMap = mapDelta1.compose(mapDelta2);
  _expect(
    const MapEquality<String, Object?>().equals(
      composedMap.apply(baseMap),
      mapDelta2.apply(mapDelta1.apply(baseMap)),
    ),
    'map delta composition law',
  );
  // Absolute contents, not just the composition law: a no-op MapPut would
  // satisfy the law above while losing 'c'/'d'.
  _expect(
    const MapEquality<String, Object?>().equals(composedMap.apply(baseMap), {
      'b': 2,
      'c': 3,
      'd': 4,
    }),
    'composed map contents',
  );
  _expect(
    const MapEquality<String, Object?>().equals(mapDelta1.apply(baseMap), {
      'b': 2,
      'c': 3,
    }),
    'mapDelta1 intermediate contents',
  );

  // PatchBase + PatchNested + ZorphyPatchAlgebra + zorphyConflictPath.
  const entity = _SampleEntity(id: 'e1', title: 'Old', count: 1, active: true);
  final pTitle = _SamplePatch({_PatchField.title: 'New'});
  final pCount = _SamplePatch({_PatchField.count: 2});
  final pNested = _SamplePatch({
    _PatchField.child:
        const PatchNested<_SampleValue, ZorphyPatch<_SampleValue>>(
          _SampleValuePatch(label: 'updated'),
        ),
  });
  final empty = const _SamplePatch.empty();
  _expect(empty.applyIfPresent(entity).title == 'Old', 'empty applyIfPresent');
  _expect(pTitle.conflictingPaths(pCount).isEmpty, 'disjoint patches');
  _expect(
    pTitle
        .conflictingPaths(_SamplePatch({_PatchField.title: 'Other'}))
        .contains('/title'),
    'overlapping scalar conflict',
  );
  _expect(
    zorphyConflictPath('/child', '/child/label') == '/child',
    'ancestor vs leaf conflict path',
  );
  _expect(
    zorphyConflictPath('/child/a', '/child/b') == null,
    'sibling leaves do not conflict',
  );
  final applied = pTitle
      .composePatches(pCount)
      .composePatches(pNested)
      .apply(entity);
  _expect(
    applied.title == 'New' &&
        applied.count == 2 &&
        applied.child.label == 'updated',
    'composed entity + nested patch applied',
  );

  // PatchWireSet / PatchWireReplacement distinguish explicit null clear.
  const wireNullClear = PatchWireSet(null);
  const wireReplace = PatchWireReplacement('v2');
  _expect(wireNullClear.value == null, 'explicit null clear preserved');
  _expect(wireReplace.value == 'v2', 'wire replacement preserved');

  // ZorphyPatchWireDecodable & ZorphyDescriptorPatchWire extension.
  const ZorphyEntityDescriptor<_SampleEntity> descriptor =
      _SingleEntityDescriptor();
  final decodedPatch = descriptor.patchFromWire({
    ZorphyPatchWire.entityTypeKey: 'SampleEntity',
    ZorphyPatchWire.patchKindKey: ZorphyPatchWire.sharedPatchKind,
    ZorphyPatchWire.opsKey: <String, Object?>{'title': 'FromWire'},
  });
  _expect(
    decodedPatch.getOrThrow().apply(entity).title == 'FromWire',
    'descriptor patchFromWire round-trip',
  );

  // ZorphyLens laws (get-set, set-get, set-set).
  const titleLens = ZorphyLens<_SampleEntity, String>(
    path: '/title',
    get: _getTitle,
    set: _setTitle,
  );
  _expect(
    titleLens.set(entity, titleLens.get(entity)).title == 'Old',
    'get-set',
  );
  _expect(titleLens.get(titleLens.set(entity, 'X')) == 'X', 'set-get');
  _expect(
    titleLens.set(titleLens.set(entity, 'X'), 'Y').title == 'Y',
    'set-set',
  );
  print('[PASS] REQ-03: Patch Algebra, List/Map Ops & Lenses');
}

String _getTitle(_SampleEntity e) => e.title;
_SampleEntity _setTitle(_SampleEntity e, String v) => e.copyWith(title: v);

void _runReq04() {
  const singleDesc = _SingleEntityDescriptor();
  const compDesc = _CompositeDescriptor();
  const valueDesc = _SampleValueDescriptor();
  const intentDesc = _SampleIntentDescriptor();

  final List<ZorphyTypeDescriptor<ZorphyPolymorphicBase>> registry = [
    singleDesc,
    compDesc,
    valueDesc,
  ];
  _expect(registry.length == 3, 'heterogeneous descriptor registry');
  _expect(intentDesc.replaySafe, 'intent descriptor replaySafe');

  // Single-key digest extension & key map digest.
  final ZorphySingleKeyDescriptor<_SampleEntity> singleBase = singleDesc;
  final ZorphyEntityDescriptor<_SampleEntity> entityBase = singleDesc;
  const e = _SampleEntity(id: 'abc', title: 'Hello', count: 1, active: true);
  _expect(
    singleBase.keyDigestOf('abc') == entityBase.keyDigest(e),
    'single keyDigestOf matches keyDigest',
  );
  _expect(
    entityBase.keyDigestFromMap(entityBase.encodeKey(e)).getOrThrow() ==
        entityBase.keyDigest(e),
    'keyDigestFromMap round-trips encodeKey',
  );

  // Composite key digest: order-sensitive and delimiter collision-free.
  final ZorphyCompositeKeyDescriptor<_CompositeEntity, _CompositeKey> compBase =
      compDesc;
  final ab = compBase.keyDigestOf((tenant: 'a', code: 'b'));
  final ba = compBase.keyDigestOf((tenant: 'b', code: 'a'));
  final c1 = compBase.keyDigestOf((tenant: 'a:b', code: 'c'));
  final c2 = compBase.keyDigestOf((tenant: 'a', code: 'b:c'));
  final withNull = compBase.keyDigestOf((tenant: 'a', code: null));
  final withNullText = compBase.keyDigestOf((tenant: 'a', code: '~null'));
  _expect(ab != ba, 'composite digest is order-sensitive');
  _expect(c1 != c2, 'composite digest is collision-free across delimiters');
  _expect(withNull != withNullText, 'null component distinct from literal');
  _expect(
    !compDesc.validateKey(const _CompositeEntity(tenant: 'a', code: null)).isOk,
    'validateKey flags missing composite component',
  );
  print('[PASS] REQ-04: Reflection-Free Descriptors & Key Digests');
}

void _runReq05() {
  final m1 = <String, Object?>{
    'a': 1,
    'nested': [
      {'x': 10, 'y': 20},
      2,
    ],
  };
  final m2 = <String, Object?>{
    'nested': [
      {'y': 20, 'x': 10},
      2,
    ],
    'a': 1,
  };
  const mapEq = MapEquality<String, Object?>();
  const listEq = ListEquality<Object?>();
  _expect(mapEq.equals(m1, m2), 'MapEquality ignores key insertion order');
  _expect(mapEq.hash(m1) == mapEq.hash(m2), 'MapEquality hash matches equals');
  _expect(
    ZorphyCollections.equals(m1, m2) &&
        ZorphyCollections.hash(m1) == ZorphyCollections.hash(m2),
    'ZorphyCollections deep equality and hash match',
  );
  _expect(!listEq.equals([1, 2], [2, 1]), 'ListEquality is order-sensitive');
  _expect(
    zorphyCollectionEquals([1, 2], [1, 2]) &&
        zorphyCollectionHash([1, 2]) == zorphyCollectionHash([1, 2]),
    'shallow collection equality/hash match',
  );
  _expect(
    !zorphyCollectionEquals([1, 2], [2, 1]),
    'shallow collection inequality',
  );
  print('[PASS] REQ-05: Deep Collection Equality & Hashing');
}

void _runReq06() {
  const items = [
    _SampleEntity(
      id: '1',
      title: 'Alpha widget',
      note: 'priority',
      count: 10,
      active: true,
      tags: ['featured', 'sale'],
      child: _SampleValue('core'),
    ),
    _SampleEntity(
      id: '2',
      title: 'Beta gadget',
      note: null,
      count: 5,
      active: false,
      tags: ['archive'],
      child: _SampleValue('edge'),
    ),
    _SampleEntity(
      id: '3',
      title: 'Gamma widget',
      note: 'regular',
      count: 5,
      active: true,
      tags: ['featured'],
      child: _SampleValue('core'),
    ),
  ];

  final title = ZorphyDescriptorField<_SampleEntity, String>(
    'title',
    (e) => e.title,
  );
  final note = ZorphyDescriptorField<_SampleEntity, String?>(
    'note',
    (e) => e.note,
  );
  final count = ZorphyDescriptorField<_SampleEntity, int>(
    'count',
    (e) => e.count,
  );
  final tags = ZorphyDescriptorField<_SampleEntity, List<String>>(
    'tags',
    (e) => e.tags,
  );
  final child = ZorphyDescriptorField<_SampleEntity, _SampleValue>(
    'child',
    (e) => e.child,
  );
  final childLabel = ZorphyDescriptorField<_SampleValue, String>(
    'label',
    (v) => v.label,
  );

  _expect(
    items.filter(const AlwaysMatch<_SampleEntity>()).length == 3,
    'AlwaysMatch',
  );
  _expect(items.filter(title.eq('Beta gadget')).length == 1, 'Eq');
  _expect(items.filter(title.neq('Beta gadget')).length == 2, 'Neq');
  _expect(items.filter(count.gt(5)).length == 1, 'Gt');
  _expect(items.filter(count.gte(5)).length == 3, 'Gte');
  _expect(items.filter(count.lt(10)).length == 2, 'Lt');
  _expect(items.filter(count.lte(5)).length == 2, 'Lte');
  _expect(items.filter(title.contains('widget')).length == 2, 'Contains');
  // Battle-test probe: NullableStringFieldOps on null receiver field.
  _expect(
    items.filter(note.contains('prio')).single.id == '1',
    'NullableStringFieldOps safely skips null receivers',
  );
  _expect(items.filter(count.isIn([10])).single.id == '1', 'InList');
  _expect(
    items.filter(And([count.eq(5), title.contains('widget')])).single.id == '3',
    'And',
  );
  _expect(
    items.filter(Or([count.eq(10), title.eq('Beta gadget')])).length == 2,
    'Or',
  );
  _expect(
    items.filter(child.filter(childLabel.eq('edge'))).single.id == '2',
    'Nested',
  );
  _expect(items.filter(count.eq(5).not()).single.id == '1', 'Not');
  _expect(items.filter(tags.has('featured')).length == 2, 'Has');

  final sortedDesc = items.orderBy(count.desc());
  _expect(sortedDesc.first.id == '1', 'Sort desc');
  final sortedAsc = items.orderBy(title.asc());
  _expect(sortedAsc.map((e) => e.id).toList().join(',') == '1,2,3', 'Sort asc');
  print('[PASS] REQ-06: Query Filters, Sorts & Iterable Ops');
}

void _runReq07() {
  // Confirm `meta` re-export (`@immutable`) and `core` barrel subset.
  _expect(immutable.runtimeType == Immutable, 'meta @immutable re-exported');
  _expect(core.zorphyWireMaxDepth == zorphyWireMaxDepth, 'zorphy.dart subset');

  const id = ZorphyField<_SampleEntity, String>(
    name: 'id',
    pointer: '/id',
    get: _getId,
  );
  const title = ZorphyField<_SampleEntity, String>(
    name: 'title',
    pointer: '/title',
    get: _getTitle,
  );
  const note = ZorphyField<_SampleEntity, String?>(
    name: 'note',
    pointer: '/note',
    get: _getNote,
  );
  const count = ZorphyField<_SampleEntity, int>(
    name: 'count',
    pointer: '/count',
    get: _getCount,
  );
  const active = ZorphyField<_SampleEntity, bool>(
    name: 'active',
    pointer: '/active',
    get: _getActive,
  );
  const child = ZorphyField<_SampleEntity, _SampleValue>(
    name: 'child',
    pointer: '/child',
    get: _getChild,
  );
  final allFields = <ZorphyField<_SampleEntity, Object?>>[
    id.asObject,
    title.asObject,
    note.asObject,
    count.asObject,
    active.asObject,
  ];
  _expect(allFields.byPointer('/title')?.name == 'title', 'byPointer lookup');

  // Exercise all 5 *FieldX extensions and every ZorphyFilter subtype.
  final filters = <ZorphyFilter<_SampleEntity>>[
    ZorphyEquals(id, '1'),
    ZorphyNotEquals(id, '2'),
    ZorphyIn(id, const ['1', '3']),
    ZorphyIsNull(note.asObject),
    ZorphyIsNotNull(note.asObject),
    count.lessThan(10),
    count.lessThanOrEqual(10),
    count.greaterThan(1),
    count.greaterThanOrEqual(5),
    count.inRange(1, 10),
    note.equals('x'), // exercises ZorphyNullableComparableFieldX availability
    const ZorphyField<_SampleEntity, int?>(
      name: 'optCount',
      pointer: '/optCount',
      get: _getOptCount,
    ).greaterOrEqual(1),
    active.only(true),
    title.contains('widget', caseSensitive: false),
    title.startsWith('Alpha'),
    ZorphyAnd([id.equals('1'), active.only(true)]),
    ZorphyOr([id.equals('1'), id.equals('2')]),
    ZorphyNot(active.only(false)),
    ZorphyNested(
      child,
      ZorphyEquals<Object?, Object?>(
        const ZorphyField<Object?, Object?>(
          name: 'label',
          pointer: '/label',
          get: _getAnyLabel,
        ),
        'core',
      ),
    ),
  ];

  // Exhaustive switch over ZorphyFilter sealed hierarchy.
  final tags = <String>{};
  for (final filter in filters) {
    final tag = switch (filter) {
      ZorphyEquals<dynamic, dynamic>() => 'eq',
      ZorphyNotEquals<dynamic, dynamic>() => 'neq',
      ZorphyIn<dynamic, dynamic>() => 'in',
      ZorphyIsNull<dynamic>() => 'isNull',
      ZorphyIsNotNull<dynamic>() => 'isNotNull',
      ZorphyLessThan<dynamic, dynamic>() => 'lt',
      ZorphyLessThanOrEqual<dynamic, dynamic>() => 'lte',
      ZorphyGreaterThan<dynamic, dynamic>() => 'gt',
      ZorphyGreaterThanOrEqual<dynamic, dynamic>() => 'gte',
      ZorphyContains<dynamic>() => 'contains',
      ZorphyStartsWith<dynamic>() => 'startsWith',
      ZorphyAnd<dynamic>() => 'and',
      ZorphyOr<dynamic>() => 'or',
      ZorphyNot<dynamic>() => 'not',
      ZorphyNested<dynamic, dynamic>() => 'nested',
    };
    tags.add(tag);
  }
  _expect(
    tags.length == 15,
    'all 15 ZorphyFilter subtypes constructed & matched',
  );

  // Per-filter field+operand assertions (finding: REQ-07 must not only count
  // tags). Asserts each constructed filter's field pointer and operand via its
  // wire form, alongside the exhaustive switch above.
  bool deepEq(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final k in a.keys) {
        if (!b.containsKey(k) || !deepEq(a[k], b[k])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!deepEq(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  final expectedWires = <Map<String, Object?>>[
    {'field': '/id', 'op': 'eq', 'value': '1'},
    {'field': '/id', 'op': 'neq', 'value': '2'},
    {
      'field': '/id',
      'op': 'in',
      'value': ['1', '3'],
    },
    {'field': '/note', 'op': 'isNull'},
    {'field': '/note', 'op': 'isNotNull'},
    {'field': '/count', 'op': 'lt', 'value': 10},
    {'field': '/count', 'op': 'lte', 'value': 10},
    {'field': '/count', 'op': 'gt', 'value': 1},
    {'field': '/count', 'op': 'gte', 'value': 5},
    {
      'op': 'and',
      'filters': [
        {'field': '/count', 'op': 'gte', 'value': 1},
        {'field': '/count', 'op': 'lte', 'value': 10},
      ],
    },
    {'field': '/note', 'op': 'eq', 'value': 'x'},
    {'field': '/optCount', 'op': 'gte', 'value': 1},
    {'field': '/active', 'op': 'eq', 'value': true},
    {
      'field': '/title',
      'op': 'contains',
      'value': 'widget',
      'caseSensitive': false,
    },
    {'field': '/title', 'op': 'startsWith', 'value': 'Alpha'},
    {
      'op': 'and',
      'filters': [
        {'field': '/id', 'op': 'eq', 'value': '1'},
        {'field': '/active', 'op': 'eq', 'value': true},
      ],
    },
    {
      'op': 'or',
      'filters': [
        {'field': '/id', 'op': 'eq', 'value': '1'},
        {'field': '/id', 'op': 'eq', 'value': '2'},
      ],
    },
    {
      'op': 'not',
      'filter': {'field': '/active', 'op': 'eq', 'value': false},
    },
    {
      'op': 'nested',
      'field': '/child',
      'filter': {'field': '/label', 'op': 'eq', 'value': 'core'},
    },
  ];
  _expect(filters.length == expectedWires.length, 'REQ-07 filter count');
  for (var i = 0; i < filters.length; i++) {
    _expect(
      deepEq(filters[i].toWire(), expectedWires[i]),
      'REQ-07 filter[$i] field/operand: ${filters[i].toWire()}',
    );
  }

  // ZorphySort & ZorphyKeySort.
  const e1 = _SampleEntity(id: '1', title: 'B', count: 2, active: true);
  const e2 = _SampleEntity(id: '2', title: 'A', count: 2, active: false);
  final singleSort = ZorphySort<_SampleEntity>(
    field: title.asObject,
    descending: true,
  );
  _expect(singleSort.sort([e2, e1]).first.id == '1', 'ZorphySort desc');
  final keySort = ZorphyKeySort<_SampleEntity>(
    components: [count.asObject, title.asObject],
    descending: false,
  );
  _expect(keySort.sort([e1, e2]).first.id == '2', 'ZorphyKeySort tie-break');
  print('[PASS] REQ-07: Extended Filter/Sort Descriptors & meta');
}

String _getId(_SampleEntity e) => e.id;
String? _getNote(_SampleEntity e) => e.note;
int _getCount(_SampleEntity e) => e.count;
int? _getOptCount(_SampleEntity e) => e.count;
bool _getActive(_SampleEntity e) => e.active;
_SampleValue _getChild(_SampleEntity e) => e.child;
Object? _getAnyLabel(Object? v) => v is _SampleValue ? v.label : null;

void main() {
  _runReq01();
  _runReq02();
  _runReq03();
  _runReq04();
  _runReq05();
  _runReq06();
  _runReq07();
  print('ALL CHECKS PASSED');
}
