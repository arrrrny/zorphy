import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_extractor.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The real `package:zorphy_annotation` surface, stubbed in memory so
/// `build_test` resolves the annotation constants without a pub resolution.
///
/// Every archetype names the tag field `discriminator` (default `'kind'`) and
/// lists cross-library subtypes in `explicitSubTypes`; there is no
/// `discriminatorValue` and no `subTypes`.
const String _annotationStub = r'''
library zorphy_annotation;

final class ZorphyValue {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyEntity {
  final Symbol? principalKey;
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyEntity({
    this.principalKey,
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyUnion {
  final String discriminator;
  final List<Type> explicitSubTypes;
  final List<Type> subTypes;
  const ZorphyUnion({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
    this.subTypes = const <Type>[],
  });
}

final class ZorphyState {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyState({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyIntent {
  final bool replaySafe;
  final String? name;
  final String discriminator;
  final List<Type> explicitSubTypes;
  final List<Symbol>? identity;
  const ZorphyIntent({
    required this.replaySafe,
    this.name,
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
    this.identity,
  });
}

final class JsonKey {
  final String? name;
  const JsonKey({this.name});
}

final class Rename {
  final String name;
  const Rename(this.name);
}
''';

void main() {
  const extractor = ZorphyContractExtractor();

  group('ZorphyContractExtractor', () {
    test('reads declared state fields and ignores computed getters', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaWalRecord {
  String get streamId;
  int get sequence;
  DateTime get recordedAt;
  String? get checksum;

  bool get hasChecksum => checksum != null;
  String get debugLabel => '$streamId:$sequence';
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/durable/zfa_wal_record.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/durable/zfa_wal_record.dart'),
            allowSyntaxErrors: true,
          );
          final spec = extractor.extractFromLibrary(library).single;
          final variant = spec.variants.single;

          expect(spec.archetypeName, equals('ZfaWalRecord'));
          expect(spec.kind, equals(ZorphyArchetypeKind.value));
          // No `discriminator:` argument, so the annotation default applies.
          expect(spec.discriminatorKey, equals('kind'));

          expect(
            variant.fields.map((ZorphyContractFieldSpec f) => f.name),
            equals(<String>['streamId', 'sequence', 'recordedAt', 'checksum']),
          );
          expect(
            variant.fields.map((ZorphyContractFieldSpec f) => f.typeKind),
            equals(<ContractFieldTypeKind>[
              ContractFieldTypeKind.string,
              ContractFieldTypeKind.int,
              ContractFieldTypeKind.dateTime,
              ContractFieldTypeKind.string,
            ]),
          );
          expect(variant.fields[3].isNullable, isTrue);
          expect(
            variant.pointerPaths,
            equals(<String>[
              '/streamId',
              '/sequence',
              '/recordedAt',
              '/checksum',
            ]),
          );
        },
        rootPackage: 'sample_pkg',
      );
    });

    test(
      'extracts entity fields, enums and nested records with imports',
      () async {
        const priority = '''
enum TaskPriority { low, normal, high }
''';
        const checkpoint = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaTaskCheckpoint {
  String get phaseName;
}
''';
        const taskRecord = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'task_priority.dart';
import 'zfa_task_checkpoint.dart';

@ZorphyEntity()
abstract class $ZfaTaskRecord {
  String get taskId;
  TaskPriority get priority;
  List<$ZfaTaskCheckpoint> get checkpoints;
}
''';

        await resolveSources<void>(
          <String, String>{
            'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
            'sample_pkg|lib/src/durable/task_priority.dart': priority,
            'sample_pkg|lib/src/durable/zfa_task_checkpoint.dart': checkpoint,
            'sample_pkg|lib/src/durable/zfa_task_record.dart': taskRecord,
          },
          (Resolver resolver) async {
            final library = await resolver.libraryFor(
              AssetId('sample_pkg', 'lib/src/durable/zfa_task_record.dart'),
              allowSyntaxErrors: true,
            );
            final spec = extractor.extractFromLibrary(library).single;
            expect(spec.kind, equals(ZorphyArchetypeKind.entity));
            expect(
              spec.extraImports,
              containsAll(<String>[
                'package:sample_pkg/src/durable/task_priority.dart',
                'package:sample_pkg/src/durable/zfa_task_checkpoint.dart',
              ]),
            );

            final fields = spec.variants.single.fields;
            expect(
              fields[1].enumValues,
              equals(<String>['low', 'normal', 'high']),
            );
            // `$ZfaTaskCheckpoint` is rewritten to the generated concrete name.
            expect(fields[2].dartTypeSource, equals('List<ZfaTaskCheckpoint>'));
            expect(
              fields[2].elementType?.nestedVariant?.concreteClassName,
              equals('ZfaTaskCheckpoint'),
            );
          },
          rootPackage: 'sample_pkg',
        );
      },
    );

    test('resolves union members from in-library implementers and inherited getters', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $SyncEvent {
  String get eventId;

  bool get isTerminal => false;
}

@ZorphyValue()
abstract class $SyncStarted implements $SyncEvent {
  DateTime get startedAt;
}

@ZorphyValue()
abstract class $SyncCompleted implements $SyncEvent {
  int get syncedCount;
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/sync/sync_event.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/sync/sync_event.dart'),
            allowSyntaxErrors: true,
          );
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere(
                (ZorphyContractSpec s) => s.archetypeName == 'SyncEvent',
              );

          expect(spec.kind, equals(ZorphyArchetypeKind.union));
          expect(spec.discriminatorKey, equals('kind'));
          expect(
            spec.variants.map(
              (ZorphyContractVariantSpec v) => v.concreteClassName,
            ),
            equals(<String>['SyncStarted', 'SyncCompleted']),
          );
          // The inherited `$SyncEvent` getter precedes the variant's own, and
          // the computed `isTerminal` helper is not a field.
          expect(
            spec.variants.first.fields.map(
              (ZorphyContractFieldSpec f) => f.name,
            ),
            equals(<String>['eventId', 'startedAt']),
          );
        },
        rootPackage: 'sample_pkg',
      );
    });

    test('samples the first concrete member for a field typed as a union', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $AppFailure {
  String get message;
}

@ZorphyValue()
abstract class $NetworkFailure implements $AppFailure {
  bool get isRetryable;
}

@ZorphyValue()
abstract class $CompositeAbortFailure implements $AppFailure {
  List<$AppFailure> get failures;
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/failure/app_failure.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/failure/app_failure.dart'),
            allowSyntaxErrors: true,
          );
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere(
                (ZorphyContractSpec s) => s.archetypeName == 'AppFailure',
              );
          final composite = spec.variants.firstWhere(
            (ZorphyContractVariantSpec v) =>
                v.concreteClassName == 'CompositeAbortFailure',
          );
          final failures = composite.fields.firstWhere(
            (ZorphyContractFieldSpec f) => f.name == 'failures',
          );

          // A sealed union base has no `fromTrusted`, so the element samples a
          // concrete member that IS an `AppFailure`.
          expect(
            failures.elementType?.nestedVariant?.concreteClassName,
            equals('NetworkFailure'),
          );
        },
        rootPackage: 'sample_pkg',
      );
    });

    test('recovers an unresolved field type from a declared override', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $AppFailure {
  String get message;
}

@ZorphyValue()
abstract class $NetworkFailure implements $AppFailure {
  bool get isRetryable;
}

@ZorphyValue()
abstract class $CompositeAbortFailure implements $AppFailure {
  // `AppFailure` is generated into the part, so it is unresolved here.
  List<AppFailure> get failures;
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/failure/app_failure.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/failure/app_failure.dart'),
            allowSyntaxErrors: true,
          );
          // Without the override the element is an `InvalidType`, which samples
          // as an unsynthesizable `object`.
          final plain = extractor
              .extractFromLibrary(library)
              .firstWhere(
                (ZorphyContractSpec s) => s.archetypeName == 'AppFailure',
              );
          final plainField = plain.variants
              .firstWhere(
                (ZorphyContractVariantSpec v) =>
                    v.concreteClassName == 'CompositeAbortFailure',
              )
              .fields
              .firstWhere((ZorphyContractFieldSpec f) => f.name == 'failures');
          expect(
            plainField.elementType?.typeKind,
            equals(ContractFieldTypeKind.object),
          );

          // With it, the element resolves to the union's first concrete member.
          const overriding = ZorphyContractExtractor(
            typeOverrides: <String, String>{
              'CompositeAbortFailure.failures': 'AppFailure',
            },
          );
          final spec = overriding
              .extractFromLibrary(library)
              .firstWhere(
                (ZorphyContractSpec s) => s.archetypeName == 'AppFailure',
              );
          final field = spec.variants
              .firstWhere(
                (ZorphyContractVariantSpec v) =>
                    v.concreteClassName == 'CompositeAbortFailure',
              )
              .fields
              .firstWhere((ZorphyContractFieldSpec f) => f.name == 'failures');

          expect(field.typeKind, equals(ContractFieldTypeKind.list));
          // The override also supplies the emitted type name.
          expect(field.dartTypeSource, equals('List<AppFailure>'));
          expect(field.elementType?.dartTypeSource, equals('AppFailure'));
          expect(
            field.elementType?.nestedVariant?.concreteClassName,
            equals('NetworkFailure'),
          );
        },
        rootPackage: 'sample_pkg',
      );
    });

    test('terminates on a self-referential archetype', () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $TreeNode {
  String get id;
  $TreeNode? get parent;
  List<$TreeNode> get children;
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/tree/tree_node.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/tree/tree_node.dart'),
            allowSyntaxErrors: true,
          );
          final variant = extractor
              .extractFromLibrary(library)
              .single
              .variants
              .single;

          expect(
            variant.fields.map((ZorphyContractFieldSpec f) => f.name),
            equals(<String>['id', 'parent', 'children']),
          );
          // Recursion stops, and the top-level pointers survive.
          expect(variant.fields[1].nestedVariant, isNull);
          expect(variant.fields[2].elementType?.nestedVariant, isNull);
          expect(
            variant.pointerPaths,
            equals(<String>['/id', '/parent', '/children']),
          );
        },
        rootPackage: 'sample_pkg',
      );
    });

    test('produces no spec for a library without archetypes', () async {
      const source = '''
abstract class \$Unannotated {
  String get id;
}

final class PlainService {
  final String name;
  const PlainService(this.name);
}
''';

      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/plain/plain_service.dart': source,
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/plain/plain_service.dart'),
            allowSyntaxErrors: true,
          );
          expect(extractor.extractFromLibrary(library), isEmpty);
        },
        rootPackage: 'sample_pkg',
      );
    });
  });

  group('ZorphyContractExtractor pinned surface', () {
    Future<void> withLibrary(
      Map<String, String> sources,
      Future<void> Function(Resolver) body,
    ) => resolveSources<void>(
      <String, String>{
        'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
        ...sources,
      },
      body,
      rootPackage: 'sample_pkg',
    );

    Future<LibraryElement> libraryOf(Resolver resolver, String path) => resolver
        .libraryFor(AssetId('sample_pkg', path), allowSyntaxErrors: true);

    test('skips a generic archetype it cannot call', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Box<T> {
  T get value;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/box.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/box.dart');
          expect(extractor.extractFromLibrary(library), isEmpty);
        },
      );
    });

    test('facade: extractFromClass returns null for an unannotated class and a spec for an annotated one', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaAnnotated {
  String get id;
}

// No annotation: the facade entry point must not emit a spec for it.
final class Plain {
  String get value;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/annotated.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/annotated.dart');
          final annotated = library.classes.firstWhere(
            (c) => c.name == '\$ZfaAnnotated',
          );
          final plain = library.classes.firstWhere((c) => c.name == 'Plain');

          // The facade's own entry point (kept in the facade root by the
          // split): null for the unannotated class, a spec for the
          // annotated one.
          expect(extractor.extractFromClass(plain), isNull);
          final spec = extractor.extractFromClass(annotated);
          expect(spec, isNotNull);
          expect(spec!.archetypeName, equals('ZfaAnnotated'));
          expect(spec.kind, ZorphyArchetypeKind.value);
          expect(spec.variants.single.concreteClassName, 'ZfaAnnotated');
        },
      );
    });

    test('reads a custom discriminator', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(discriminator: 'type')
abstract class $Event {
  String get id;
}

@ZorphyValue()
abstract class $Started implements $Event {
  DateTime get at;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/event.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/event.dart');
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere((s) => s.archetypeName == 'Event');
          expect(spec.discriminatorKey, equals('type'));
        },
      );
    });

    test('maps every supported scalar kind', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Scalars {
  double get ratio;
  num get amount;
  bool get active;
  Duration get elapsed;
  Uri get endpoint;
  BigInt get total;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/scalars.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/scalars.dart');
          final variant = extractor
              .extractFromLibrary(library)
              .single
              .variants
              .single;
          expect(
            variant.fields.map((f) => f.typeKind),
            equals(<ContractFieldTypeKind>[
              ContractFieldTypeKind.double,
              ContractFieldTypeKind.num,
              ContractFieldTypeKind.bool,
              ContractFieldTypeKind.duration,
              ContractFieldTypeKind.uri,
              ContractFieldTypeKind.bigInt,
            ]),
          );
        },
      );
    });

    test('a raw collection falls back to object', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Raw {
  List get items;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/raw.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/raw.dart');
          final field = extractor
              .extractFromLibrary(library)
              .single
              .variants
              .single
              .fields
              .single;
          expect(field.typeKind, equals(ContractFieldTypeKind.list));
          expect(
            field.elementType?.typeKind,
            equals(ContractFieldTypeKind.object),
          );
          expect(field.dartTypeSource, equals('List<dynamic>'));
        },
      );
    });

    test('skips static and private getters', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Filtered {
  static String get shared => 'x';
  String get _hidden;
  String get shown;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/filtered.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/filtered.dart');
          final variant = extractor
              .extractFromLibrary(library)
              .single
              .variants
              .single;
          expect(variant.fields.map((f) => f.name), equals(<String>['shown']));
        },
      );
    });

    test(
      'explicit and legacy subtypes come first, generics are skipped',
      () async {
        const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(explicitSubTypes: [$Remote], subTypes: [$Legacy])
abstract class $Event {
  String get id;
}

@ZorphyValue()
abstract class $Local implements $Event {
  int get code;
}

@ZorphyValue()
abstract class $Remote implements $Event {
  bool get ok;
}

@ZorphyValue()
abstract class $Legacy implements $Event {
  String get old;
}

@ZorphyValue()
abstract class $Generic<T> implements $Event {
  T get value;
}
""";
        await withLibrary(
          <String, String>{'sample_pkg|lib/src/event.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/event.dart');
            final spec = extractor
                .extractFromLibrary(library)
                .firstWhere((s) => s.archetypeName == 'Event');
            expect(
              spec.variants.map((v) => v.concreteClassName),
              equals(<String>['Remote', 'Legacy', 'Local']),
            );
          },
        );
      },
    );

    Future<void> withExtractor(
      ZorphyContractExtractor custom,
      Map<String, String> sources,
      Future<void> Function(Resolver) body,
    ) => resolveSources<void>(
      <String, String>{
        'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
        ...sources,
      },
      body,
      rootPackage: 'sample_pkg',
    );

    test(
      'classifies real containers and leaves a foreign generic object',
      () async {
        const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

class Pair<A, B> {}

@ZorphyValue()
abstract class $Containers {
  List<int> get listField;
  Set<String> get setField;
  Map<String, int> get mapField;
  Pair<String, int> get pairField;
}
""";
        await withLibrary(
          <String, String>{'sample_pkg|lib/src/containers.dart': source},
          (resolver) async {
            final library = await libraryOf(
              resolver,
              'lib/src/containers.dart',
            );
            final variant = extractor
                .extractFromLibrary(library)
                .single
                .variants
                .single;
            expect(
              variant.fields.map((f) => f.typeKind),
              equals(<ContractFieldTypeKind>[
                ContractFieldTypeKind.list,
                ContractFieldTypeKind.set,
                ContractFieldTypeKind.map,
                ContractFieldTypeKind.object,
              ]),
            );
            expect(
              variant.fields[0].elementType?.typeKind,
              ContractFieldTypeKind.int,
            );
            expect(
              variant.fields[1].elementType?.typeKind,
              ContractFieldTypeKind.string,
            );
            expect(
              variant.fields[2].keyType?.typeKind,
              ContractFieldTypeKind.string,
            );
            expect(
              variant.fields[2].elementType?.typeKind,
              ContractFieldTypeKind.int,
            );
          },
        );
      },
    );

    test(
      'a shadowed container name keeps its spelled type over an override',
      () async {
        const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

class List<T> {}
class Set<T> {}
class Map<K, V> {}

@ZorphyValue()
abstract class $Shadowed {
  List<int> get listLike;
  Set<int> get setLike;
  Map<String, int> get mapLike;
}
""";
        final custom = ZorphyContractExtractor(
          typeOverrides: const <String, String>{
            'Shadowed.listLike': 'L',
            'Shadowed.setLike': 'S',
            'Shadowed.mapLike': 'M',
          },
        );
        await withExtractor(
          custom,
          <String, String>{'sample_pkg|lib/src/shadowed.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/shadowed.dart');
            final variant = custom
                .extractFromLibrary(library)
                .single
                .variants
                .single;
            expect(
              variant.fields.map((f) => f.dartTypeSource),
              equals(<String>['List<int>', 'Set<int>', 'Map<String, int>']),
            );
          },
        );
      },
    );

    test('JsonKey renames, and only a non-empty name wins', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Keys {
  @JsonKey(name: 'wire_name') String get renamed;
  @JsonKey() String get bare;
  @JsonKey(name: '') String get emptyName;
  @Rename('custom') String get other;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/keys.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/keys.dart');
          final variant = extractor
              .extractFromLibrary(library)
              .single
              .variants
              .single;
          expect(
            variant.fields.map((f) => f.wireKey),
            equals(<String>['wire_name', 'bare', 'emptyName', 'other']),
          );
        },
      );
    });

    test('a union keeps only its own implementers', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $Event {
  String get id;
}

@ZorphyValue()
abstract class $Started implements $Event {
  DateTime get at;
}

@ZorphyValue()
abstract class $Unrelated {
  int get n;
}

@ZorphyValue()
abstract class $Generic<T> implements $Event {
  T get value;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/union.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/union.dart');
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere((s) => s.archetypeName == 'Event');
          expect(
            spec.variants.map((v) => v.concreteClassName),
            equals(<String>['Started']),
          );
        },
      );
    });

    test(
      'an override resolves an unresolved field type to its archetype',
      () async {
        const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Failure {
  String get message;
}

@ZorphyValue()
abstract class $Holder {
  Failure get failure;
}
""";
        final custom = ZorphyContractExtractor(
          typeOverrides: const <String, String>{'Holder.failure': 'Failure'},
        );
        await withExtractor(
          custom,
          <String, String>{'sample_pkg|lib/src/holder.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/holder.dart');
            final spec = custom
                .extractFromLibrary(library)
                .firstWhere((s) => s.archetypeName == 'Holder');
            final field = spec.variants.single.fields.single;
            expect(field.typeKind, ContractFieldTypeKind.nestedZorphy);
          },
        );
      },
    );

    test('same-library fields add no import', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

class Local {}

@ZorphyValue()
abstract class $Holder {
  Local get local;
  String get text;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/imports.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/imports.dart');
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere((s) => s.archetypeName == 'Holder');
          expect(spec.extraImports, isEmpty);
        },
      );
    });

    test(
      'a plain class field resolves back to its annotated archetype',
      () async {
        const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Holder {
  AppFailure get failure;
}

class AppFailure {
  final String message = '';
}

@ZorphyValue()
abstract class $AppFailure {
  String get message;
}
""";
        await withLibrary(
          <String, String>{'sample_pkg|lib/src/holder2.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/holder2.dart');
            final spec = extractor
                .extractFromLibrary(library)
                .firstWhere((s) => s.archetypeName == 'Holder');
            final field = spec.variants.single.fields.single;
            expect(field.typeKind, ContractFieldTypeKind.nestedZorphy);
            expect(field.nestedVariant?.concreteClassName, 'AppFailure');
          },
        );
      },
    );

    test('an annotated declaration wins over a same-named archetype', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class Foo {
  String get a;
}

@ZorphyValue()
abstract class $Foo {
  int get b;
}

@ZorphyValue()
abstract class $Holder {
  Foo get foo;
}
""";
      await withLibrary(
        <String, String>{'sample_pkg|lib/src/precedence.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/precedence.dart');
          final spec = extractor
              .extractFromLibrary(library)
              .firstWhere((s) => s.archetypeName == 'Holder');
          final nested = spec.variants.single.fields.single.nestedVariant;
          expect(nested?.fields.map((f) => f.name), equals(<String>['a']));
        },
      );
    });

    test('an archetype declared in a part still resolves by name', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'holder_part.dart';

@ZorphyValue()
abstract class $Holder {
  Failure get failure;
}
""";
      const part = r"""
part of 'holder.dart';

@ZorphyValue()
abstract class $Failure {
  String get message;
}
""";
      final custom = ZorphyContractExtractor(
        typeOverrides: const <String, String>{'Holder.failure': 'Failure'},
      );
      await withExtractor(
        custom,
        <String, String>{
          'sample_pkg|lib/src/holder.dart': source,
          'sample_pkg|lib/src/holder_part.dart': part,
        },
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/holder.dart');
          final spec = custom
              .extractFromLibrary(library)
              .firstWhere((s) => s.archetypeName == 'Holder');
          expect(
            spec.variants.single.fields.single.typeKind,
            ContractFieldTypeKind.nestedZorphy,
          );
        },
      );
    });

    test('an override on a collection base name still applies', () async {
      const source = r"""
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Holder {
  int get fooKey;
}
""";
      final custom = ZorphyContractExtractor(
        typeOverrides: const <String, String>{'Holder.foo': 'Overridden'},
      );
      await withExtractor(
        custom,
        <String, String>{'sample_pkg|lib/src/override.dart': source},
        (resolver) async {
          final library = await libraryOf(resolver, 'lib/src/override.dart');
          final field = custom
              .extractFromLibrary(library)
              .single
              .variants
              .single
              .fields
              .single;
          expect(field.dartTypeSource, equals('Overridden'));
        },
      );
    });

    group('issue 1454: state/intent archetypes and uint8List', () {
      test('extracts @ZorphyState and @ZorphyIntent with their kinds and intent metadata', () async {
        const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyState()
abstract class $ZfaStateNode {
  String get id;
  int get revision;
}

@ZorphyIntent(replaySafe: false, name: 'RefreshSession')
abstract class $ZfaRefreshIntent {
  String get target;
  int get attempt;
}
''';
        await withExtractor(
          extractor,
          <String, String>{'sample_pkg|lib/src/state_intent.dart': source},
          (resolver) async {
            final library = await libraryOf(
              resolver,
              'lib/src/state_intent.dart',
            );
            final specs = extractor.extractFromLibrary(library);
            final state = specs.firstWhere(
              (s) => s.archetypeName == 'ZfaStateNode',
            );
            final intent = specs.firstWhere(
              (s) => s.archetypeName == 'ZfaRefreshIntent',
            );
            expect(state.kind, equals(ZorphyArchetypeKind.state));
            expect(intent.kind, equals(ZorphyArchetypeKind.intent));
            expect(intent.replaySafe, isFalse);
            expect(intent.intentName, equals('RefreshSession'));
            expect(
              intent.digestFieldNames,
              isEmpty,
            ); // no identity -> every field digests
          },
        );
      });

      test('honours the intent identity symbols and defaults the name to the class', () async {
        const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class $ZfaScopedIntent {
  String get target;
  String get ephemeral;
}
''';
        await withExtractor(
          extractor,
          <String, String>{'sample_pkg|lib/src/scoped.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/scoped.dart');
            final intent = extractor
                .extractFromLibrary(library)
                .singleWhere((s) => s.archetypeName == 'ZfaScopedIntent');
            expect(intent.replaySafe, isTrue);
            expect(intent.intentName, equals('ZfaScopedIntent'));
            expect(intent.digestFieldNames, equals(<String>['target']));
          },
        );
      });

      test('types a Uint8List field as uint8List, not object', () async {
        const source = r'''
import 'dart:typed_data';
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaBlob {
  Uint8List get bytes;
}
''';
        await withExtractor(
          extractor,
          <String, String>{'sample_pkg|lib/src/blob.dart': source},
          (resolver) async {
            final library = await libraryOf(resolver, 'lib/src/blob.dart');
            final field = extractor
                .extractFromLibrary(library)
                .single
                .variants
                .single
                .fields
                .single;
            expect(field.typeKind, equals(ContractFieldTypeKind.uint8List));
          },
        );
      });
    });
  });
}
