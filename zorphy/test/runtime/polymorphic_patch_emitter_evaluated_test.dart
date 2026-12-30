// Evaluated structural assertions for every region of
// `PolymorphicPatchEmitter` (issue #420 — push the runtime mutation sweep on
// lib/src/emission/polymorphic_patch_emitter.dart to 100%, 234 mutants).
//
// The emitter's output IS the behavior under test: each assertion pins the
// exact emitted fragment a builtin mutation_test rule flips (&&/||, ==/!=,
// `if (!(...))`, swapped call arguments, `!x && y` chain negation, list
// clearing), so the mutant changes the string and the test fails. Fixtures
// under test/runtime/fixtures/ are byte-identical emitter output pinned by
// test/golden/polymorphic_patch_golden_test.dart; the evaluated runtime
// behavior of those same shapes is proven in patch_wire_evaluated_test.dart.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

NameTypeClassComment field(
  String name,
  String type, {
  bool isEnum = false,
  List<String> enumValues = const [],
  Set<String> enumElementTypes = const {},
}) => NameTypeClassComment(
  name,
  type,
  '',
  isEnum: isEnum,
  enumValues: enumValues,
  enumElementTypes: enumElementTypes,
);

const _emitter = PolymorphicPatchEmitter();

/// Whitespace-insensitive, token-exact containment: the builtin mutation
/// rules flip operators and swap/clear tokens, never whitespace, so
/// normalizing runs of whitespace away loses no kill power while staying
/// robust to the emitter's line-wrapping.
bool has(String src, String expected) => src
    .replaceAll(RegExp(r'\s+'), ' ')
    .contains(expected.replaceAll(RegExp(r'\s+'), ' '));

/// Standalone patch carrying one field of each wire-relevant kind.
String standaloneAllKinds() => _emitter.emitStandalone(
  name: 'Doc',
  fields: [
    field('tags', 'List<String>'),
    field('matrix', 'Map<String, List<int>>'),
    field('when', 'DateTime'),
    field('status', 'Status', isEnum: true, enumValues: const ['active']),
    field('ratio', 'double'),
    field('n', 'num'),
    field('opt', 'String?'),
    field('optList', 'List<int?>'),
    field('set', 'Set<String>'),
    field('dollar', r'$DraftA'),
  ],
);

void main() {
  group('standalone class shape (issue #420)', () {
    test('implements the contract directly, no extends edge', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        has(src, 'final class DocPatch implements ZorphyPatch<Doc>'),
        isTrue,
      );
      expect(has(src, 'extends'), isFalse);
    });

    test(
      'constructor defaults every field to const PatchValue.unchanged()',
      () {
        final src = _emitter.emitStandalone(
          name: 'Doc',
          fields: [field('a', 'String'), field('b', 'int')],
        );
        expect(
          has(src, 'PatchValue<String> a = const PatchValue.unchanged()'),
          isTrue,
        );
        expect(
          has(src, 'PatchValue<int> b = const PatchValue.unchanged()'),
          isTrue,
        );
        expect(has(src, ': a = a,'), isTrue);
        expect(has(src, 'b = b;'), isTrue);
      },
    );

    test('declares final PatchValue fields with the concrete type', () {
      final src = standaloneAllKinds();
      expect(has(src, 'final PatchValue<List<String>> tags;'), isTrue);
      expect(
        has(src, 'final PatchValue<Map<String, List<int>>> matrix;'),
        isTrue,
      );
      expect(has(src, 'final PatchValue<DateTime> when;'), isTrue);
      expect(has(src, 'final PatchValue<Status> status;'), isTrue);
      expect(has(src, 'final PatchValue<double> ratio;'), isTrue);
      expect(has(src, 'final PatchValue<num> n;'), isTrue);
      expect(has(src, 'final PatchValue<String?> opt;'), isTrue);
      expect(has(src, 'final PatchValue<List<int?>> optList;'), isTrue);
      expect(has(src, 'final PatchValue<Set<String>> set;'), isTrue);
    });

    test(r'$-types are spelled concrete ($DraftA -> DraftA)', () {
      final src = standaloneAllKinds();
      expect(has(src, 'final PatchValue<DraftA> dollar;'), isTrue);
      expect(has(src, 'DocPatch withDollar(DraftA value)'), isTrue);
      expect(has(src, r'PatchValue<$DraftA>'), isFalse);
    });
  });

  group('fluent builders', () {
    test('withX sets only its own field and carries the rest', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(has(src, 'DocPatch withA(String value)'), isTrue);
      expect(
        has(src, 'return DocPatch(a: PatchValue.set(value), b: this.b);'),
        isTrue,
      );
      expect(
        has(src, 'return DocPatch(a: this.a, b: PatchValue.set(value));'),
        isTrue,
      );
    });

    test('builder parameter uses the concrete field type', () {
      final src = standaloneAllKinds();
      expect(has(src, 'DocPatch withTags(List<String> value)'), isTrue);
      expect(has(src, 'DocPatch withOpt(String? value)'), isTrue);
      expect(has(src, 'DocPatch withWhen(DateTime value)'), isTrue);
      expect(has(src, 'DocPatch withStatus(Status value)'), isTrue);
      expect(has(src, 'DocPatch withRatio(double value)'), isTrue);
    });

    test('builder name capitalizes the member name', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('itemCount', 'int')],
      );
      expect(has(src, 'DocPatch withItemCount(int value)'), isTrue);
    });
  });

  group('isEmpty / isNotEmpty', () {
    test('isEmpty ANDs every field, isNotEmpty negates it', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(has(src, 'return a.isUnchanged && b.isUnchanged;'), isTrue);
      expect(has(src, 'return !isEmpty;'), isTrue);
    });

    test('a field-less patch isEmpty is the constant true', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(has(src, 'bool get isEmpty { return true; }'), isTrue);
    });
  });

  group('apply', () {
    test('standalone apply: isEmpty fast path, then copyWith per field', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(has(src, 'Doc apply(covariant Doc target)'), isTrue);
      expect(has(src, 'if (isEmpty) return target;'), isTrue);
      expect(has(src, 'return target.copyWith('), isTrue);
      expect(
        has(src, 'a: this.a.isUnchanged ? target.a : this.a.valueOrNull,'),
        isTrue,
      );
      expect(
        has(src, 'b: this.b.isUnchanged ? target.b : this.b.valueOrNull,'),
        isTrue,
      );
    });

    test('a field-less apply returns the target directly', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(
        has(src, 'Empty apply(covariant Empty target) { return target; }'),
        isTrue,
      );
    });
  });

  group('compose', () {
    test('standalone compose guards the kind BEFORE the isEmpty fast path', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, 'DocPatch compose(ZorphyPatch<Doc> next)'), isTrue);
      // Order matters: `if (next.isEmpty) return this;` first, then the
      // guard, then `if (isEmpty) return next;`.
      final emptyNext = src.indexOf('if (next.isEmpty) return this;');
      final guard = src.indexOf('if (next is! DocPatch) {');
      final emptyThis = src.indexOf('if (isEmpty) return next;');
      expect(emptyNext, greaterThanOrEqualTo(0));
      expect(guard, greaterThan(emptyNext));
      expect(emptyThis, greaterThan(guard));
      expect(
        has(src, r"'DocPatch cannot compose ${next.runtimeType}',"),
        isTrue,
      );
    });

    test('compose prefers next for set fields, this otherwise', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(has(src, 'a: next.a.isUnchanged ? this.a : next.a,'), isTrue);
      expect(has(src, 'b: next.b.isUnchanged ? this.b : next.b,'), isTrue);
    });

    test('a field-less compose returns this after the guards', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(has(src, 'if (isEmpty) return next; return this;'), isTrue);
    });
  });

  group('invert', () {
    test(
      'invert reads prior values from before, unchanged stays unchanged',
      () {
        final src = _emitter.emitStandalone(
          name: 'Doc',
          fields: [field('a', 'String')],
        );
        expect(has(src, 'DocPatch invert(Doc before)'), isTrue);
        expect(
          has(
            src,
            'a: this.a.isUnchanged ? const PatchValue.unchanged() : PatchValue.set(before.a),',
          ),
          isTrue,
        );
      },
    );

    test('a field-less invert returns this', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(
        has(src, 'EmptyPatch invert(Empty before) { return this; }'),
        isTrue,
      );
    });
  });

  group('toWire', () {
    test('emits only SET fields', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(
        has(src, "if (this.a.isSet) wire['a'] = this.a.valueOrNull;"),
        isTrue,
      );
      expect(
        has(src, "if (this.b.isSet) wire['b'] = this.b.valueOrNull;"),
        isTrue,
      );
      expect(has(src, 'return wire;'), isTrue);
    });

    test('a field-less toWire returns the const empty map', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(has(src, 'return const {};'), isTrue);
    });

    test('List fields encode element-wise through map/toList', () {
      final src = standaloneAllKinds();
      expect(
        has(
          src,
          "wire['tags'] = this.tags.valueOrNull?.map((element) => element).toList();",
        ),
        isTrue,
      );
    });

    test(
      'Map fields encode entry-wise through MapEntry (nested list recurses)',
      () {
        final src = standaloneAllKinds();
        expect(
          has(
            src,
            "wire['matrix'] = this.matrix.valueOrNull?.map( (key, value) => MapEntry(key, value.map((element) => element).toList()), )",
          ),
          isTrue,
        );
      },
    );

    test('DateTime encodes as ISO string, enum as its EnumName identifier', () {
      final src = standaloneAllKinds();
      expect(
        has(src, "wire['when'] = this.when.valueOrNull?.toIso8601String();"),
        isTrue,
      );
      expect(
        has(
          src,
          "wire['status'] = this.status.valueOrNull == null ? null : EnumName(this.status.valueOrNull!).name;",
        ),
        isTrue,
      );
    });

    test('double/num/nullable/scalar encode as the raw value', () {
      final src = standaloneAllKinds();
      expect(has(src, "wire['ratio'] = this.ratio.valueOrNull;"), isTrue);
      expect(has(src, "wire['n'] = this.n.valueOrNull;"), isTrue);
      expect(has(src, "wire['opt'] = this.opt.valueOrNull;"), isTrue);
      // A Set is not JSON-encodable as an instance: it goes element-wise to a
      // sorted List, so the transport hop survives (#1002; ordering parity
      // with the boundary codec, #1451).
      expect(
        has(
          src,
          "wire['set'] = (() { final _src = this.set.valueOrNull?.map((element) => element); if (_src == null) return null; final _l = List<Object?>.of(_src, growable: false); _l.sort(); return _l; })();",
        ),
        isTrue,
      );
      expect(has(src, "wire['dollar'] = this.dollar.valueOrNull;"), isTrue);
    });
  });

  // Issue #1002: an enum inside a collection is a first-class recursive wire
  // kind. The field's own enum metadata (`isEnum`) only describes a top-level
  // enum, so collection elements arrive as `enumElementTypes` and must encode
  // `.name` / decode `enumByName` exactly like a scalar enum.
  group('collection enum wire (#1002)', () {
    List<NameTypeClassComment> enumFields() => [
      field('statuses', 'List<Status>', enumElementTypes: {'Status'}),
      field('labels', 'Map<String, Status>', enumElementTypes: {'Status'}),
      field('byStatus', 'Map<Status, String>', enumElementTypes: {'Status'}),
      field('statusSet', 'Set<Status>', enumElementTypes: {'Status'}),
      field('optionalStatus', 'Status?', isEnum: true),
    ];

    test('List and Set elements encode by name', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      expect(
        has(
          src,
          "wire['statuses'] = this.statuses.valueOrNull ?.map((element) => EnumName(element).name) .toList();",
        ),
        isTrue,
      );
      expect(
        has(
          src,
          "wire['statusSet'] = (() { final _src = this.statusSet.valueOrNull?.map( (element) => EnumName(element).name, ); if (_src == null) return null; final _l = List<Object?>.of(_src, growable: false); _l.sort(); return _l; })();",
        ),
        isTrue,
      );
    });

    test('Map values encode by name', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      expect(
        has(
          src,
          "wire['labels'] = this.labels.valueOrNull?.map( (key, value) => MapEntry(key, EnumName(value).name), );",
        ),
        isTrue,
      );
    });

    test('List and Set elements decode through enumByName', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      expect(has(src, 'ZorphyPatchWire.listValue<Status>( rawValue,'), isTrue);
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Status>( Status.values, element, elementPath, violations,',
        ),
        isTrue,
      );
    });

    test('Map values decode through enumByName', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Status>( Status.values, entry, entryPath, violations,',
        ),
        isTrue,
      );
    });

    test('Map keys take the enum arm on BOTH encode and decode', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      // The key position shares `_encodeValue`/`_readValue` with the value
      // position, but a split between `key` and `value` would regress it
      // silently: pin both arms for a `Map<Status, String>` (#1003 review).
      expect(
        has(
          src,
          "wire['byStatus'] = this.byStatus.valueOrNull?.map( (key, value) => MapEntry(EnumName(key).name, value), );",
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Status>( Status.values, key, keyPath, violations,',
        ),
        isTrue,
      );
    });

    test('a nullable enum field decodes by name behind the null branch', () {
      final src = _emitter.emitStandalone(name: 'Doc', fields: enumFields());
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Status>( Status.values, rawValue,',
        ),
        isTrue,
      );
    });

    test('nested one level deep still reaches the enum', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('matrix', 'List<List<Status>>', enumElementTypes: {'Status'}),
          field(
            'nestedMap',
            'Map<String, List<Status>>',
            enumElementTypes: {'Status'},
          ),
        ],
      );
      expect(
        has(
          src,
          "wire['matrix'] = this.matrix.valueOrNull ?.map( (element) => element.map((element) => EnumName(element).name).toList(), ) .toList();",
        ),
        isTrue,
      );
      expect(
        has(
          src,
          "wire['nestedMap'] = this.nestedMap.valueOrNull?.map( (key, value) => MapEntry( key, value.map((element) => EnumName(element).name).toList(), ), );",
        ),
        isTrue,
      );
    });
  });

  group('toEnvelope', () {
    test('standalone envelope names the entity and its own kind', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, "'entityType': 'Doc',"), isTrue);
      expect(has(src, "'patchKind': 'Doc',"), isTrue);
      expect(has(src, "'principalKey': principalKey,"), isTrue);
      expect(has(src, "'ops': toWire(),"), isTrue);
    });
  });

  group('diff', () {
    test('identical fast path returns the canonical empty patch', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      // The emitter returns the CANONICAL empty patch on the identity fast
      // path and otherwise builds one patch from per-field change locals
      // (#1001/#1009 replaced the `var changes` accumulator so a collection
      // field can carry a delta instead of a whole new value).
      expect(
        has(src, 'if (identical(previous, next)) return DocPatch();'),
        isTrue,
      );
      expect(has(src, 'final patch_a = previous.a != next.a'), isTrue);
      expect(has(src, 'return DocPatch(a: patch_a);'), isTrue);
      expect(has(src, 'var changes'), isFalse);
    });

    test(
      'scalar fields compare with !=, collections with content equality',
      () {
        // Each field's change test is the condition of its `patch_<field>`
        // local (#1001/#1009); the comparison OPERATOR and the collection
        // branch are what the mutants flip, so both stay pinned.
        final src = standaloneAllKinds();
        expect(has(src, 'patch_when = previous.when != next.when'), isTrue);
        expect(
          has(src, 'patch_status = previous.status != next.status'),
          isTrue,
        );
        expect(has(src, 'patch_ratio = previous.ratio != next.ratio'), isTrue);
        expect(has(src, 'patch_opt = previous.opt != next.opt'), isTrue);
        expect(
          has(
            src,
            'patch_tags = !zorphyCollectionEquals(previous.tags, next.tags)',
          ),
          isTrue,
        );
        expect(
          has(
            src,
            'patch_matrix = !zorphyCollectionEquals(previous.matrix, next.matrix)',
          ),
          isTrue,
        );
        expect(
          has(
            src,
            'patch_optList = !zorphyCollectionEquals(previous.optList, next.optList)',
          ),
          isTrue,
        );
        expect(
          has(
            src,
            'patch_set = !zorphyCollectionEquals(previous.set, next.set)',
          ),
          isTrue,
        );
      },
    );

    test('a changed field carries the new value as a SET', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        has(
          src,
          'final patch_a = previous.a != next.a '
          '? PatchValue<String>.set(next.a) '
          ': const PatchValue<String>.unchanged();',
        ),
        isTrue,
      );
    });
  });

  group('fromWire (concrete)', () {
    test('reads ops, tracks the envelope prefix, collects violations', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, 'final violations = <FieldViolation>[];'), isTrue);
      expect(
        has(src, "final ops = ZorphyPatchWire.opsOf(raw, '', violations);"),
        isTrue,
      );
      expect(
        has(src, 'final prefix = ZorphyPatchWire.opsPathOf(raw);'),
        isTrue,
      );
      expect(has(src, "if (ops != null && ops.containsKey('a')) {"), isTrue);
      expect(has(src, 'PatchValue<String>? aValue;'), isTrue);
    });

    test(
      'per-field decode wraps the wire reader in an IIFE with null check',
      () {
        final src = _emitter.emitStandalone(
          name: 'Doc',
          fields: [field('a', 'String')],
        );
        expect(
          has(
            src,
            r"""aValue = (() { final aDecoded = ZorphyPatchWire.as<String>( rawValue, '$prefix/a', violations, ); return aDecoded == null ? null : PatchValue<String>.set(aDecoded); })();""",
          ),
          isTrue,
        );
      },
    );

    test('violations produce BoundaryErr, clean reads BoundaryOk', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, 'if (violations.isNotEmpty) {'), isTrue);
      expect(has(src, 'return BoundaryErr<DocPatch>('), isTrue);
      expect(has(src, "targetType: 'DocPatch',"), isTrue);
      expect(has(src, 'return BoundaryOk<DocPatch>('), isTrue);
      expect(
        has(src, 'a: aValue ?? const PatchValue<String>.unchanged()'),
        isTrue,
      );
    });

    test('a field-less fromWire skips the ops read entirely', () {
      final src = _emitter.emitStandalone(name: 'Empty', fields: []);
      expect(has(src, 'opsOf'), isFalse);
      expect(has(src, 'return BoundaryOk<EmptyPatch>(EmptyPatch());'), isTrue);
    });

    test('List fields decode with listValue + element reader', () {
      final src = standaloneAllKinds();
      expect(
        has(
          src,
          r"""final tagsDecoded = ZorphyPatchWire.listValue<String>( rawValue, '$prefix/tags', violations, (element, elementPath, violations) => ZorphyPatchWire.as<String>(element, elementPath, violations), );"""
          ' ',
        ),
        isTrue,
      );
    });

    test('Map fields decode with mapValue + decodeKey/decodeValue', () {
      // A map field decodes BOTH wire shapes since #1001: a whole map through
      // `mapValue` and an element-level delta through `mapDelta`, each branch
      // guarded by the runtime shape of the raw value.
      final src = standaloneAllKinds();
      expect(
        has(
          src,
          'if (rawValue is Map) { final decoded = '
          'ZorphyPatchWire.mapValue<String, List<int>>(',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'if (rawValue is List) { final decoded = '
          'ZorphyPatchWire.mapDelta<String, List<int>>(',
        ),
        isTrue,
      );
      expect(has(src, 'decodeKey: (key, keyPath, violations) =>'), isTrue);
      expect(
        has(src, 'decodeValue: (entry, entryPath, violations) =>'),
        isTrue,
      );
    });

    test('Map<String, dynamic> value decoder passes nullable: true (#433)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('argSchema', 'Map<String, dynamic>?')],
      );
      expect(has(src, 'ZorphyPatchWire.mapValue<String, dynamic>('), isTrue);
      // `dynamic` admits null, so a legal `{'const': null}` entry must not
      // record a violation: the value decoder needs `nullable: true`.
      expect(
        has(
          src,
          'ZorphyPatchWire.as<dynamic>( entry, entryPath, violations, '
          'nullable: true, )',
        ),
        isTrue,
      );
    });

    test('DateTime/double/num/enum decode through their wire helpers', () {
      final src = standaloneAllKinds();
      expect(has(src, 'ZorphyPatchWire.asDateTime('), isTrue);
      expect(has(src, 'ZorphyPatchWire.asDouble('), isTrue);
      expect(has(src, 'ZorphyPatchWire.asNum('), isTrue);
      expect(
        has(src, 'ZorphyPatchWire.enumByName<Status>( Status.values,'),
        isTrue,
      );
    });

    test('nullable fields get the explicit-null CLEAR branch', () {
      final src = standaloneAllKinds();
      expect(
        has(src, 'if (rawValue == null) return PatchValue<String?>.set(null);'),
        isTrue,
      );
    });

    test('top-level dynamic field gets the explicit-null CLEAR branch (#433)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('payload', 'dynamic')],
      );
      // `dynamic` admits null, so an explicit null is a deliberate set-to-null
      // rather than a failed read that would degrade to `unchanged()`.
      expect(
        has(src, 'if (rawValue == null) return PatchValue<dynamic>.set(null);'),
        isTrue,
      );
      // Non-null values stay on the existing nullable read path.
      expect(
        has(
          src,
          r"""ZorphyPatchWire.as<dynamic>( rawValue, '$prefix/payload', violations, nullable: true, )""",
        ),
        isTrue,
      );
    });

    test('nullable list elements keep their ? in the element reader', () {
      final src = standaloneAllKinds();
      expect(has(src, 'ZorphyPatchWire.listValue<int?>('), isTrue);
      expect(
        has(
          src,
          '(element, elementPath, violations) => (element == null ? null : ZorphyPatchWire.as<int>(element, elementPath, violations)),',
        ),
        isTrue,
      );
    });
  });

  group('root class (sealed)', () {
    test('sealed root implements the contract and has a const constructor', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(src, 'sealed class NotePatch implements ZorphyPatch<Note>'),
        isTrue,
      );
      expect(has(src, 'const NotePatch();'), isTrue);
    });

    test('the .shared factory forwards every field to the shared patch', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('title', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(has(src, 'factory NotePatch.shared({'), isTrue);
      expect(has(src, 'return NoteSharedPatch(id: id, title: title);'), isTrue);
    });

    test('root declares abstract getters + the abstract algebra surface', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(has(src, 'PatchValue<String> get id;'), isTrue);
      expect(has(src, 'Note apply(covariant Note target);'), isTrue);
      expect(has(src, 'NotePatch compose(covariant NotePatch next);'), isTrue);
      expect(has(src, 'NotePatch invert(Note before);'), isTrue);
      expect(has(src, 'Map<String, Object?> toWire();'), isTrue);
      expect(
        has(src, 'Map<String, Object?> toEnvelope({Object? principalKey});'),
        isTrue,
      );
    });

    test('root diff builds the SHARED patch with per-field change locals', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('tags', 'List<String>')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(src, 'if (identical(previous, next)) return NoteSharedPatch();'),
        isTrue,
      );
      // The change locals are `patch_<member>` since #1001/#1009: the prefix
      // keeps a field named `previous`/`next` from shadowing `diff`'s
      // parameters, and each local now carries the field's own delta shape.
      expect(
        has(
          src,
          'final patch_id = previous.id != next.id ? PatchValue<String>.set(next.id) : const PatchValue<String>.unchanged();',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'final patch_tags = !zorphyCollectionEquals(previous.tags, next.tags) ? PatchValue<List<String>>.set(next.tags) : const PatchValue<List<String>>.unchanged();',
        ),
        isTrue,
      );
      expect(
        has(src, 'return NoteSharedPatch(id: patch_id, tags: patch_tags);'),
        isTrue,
      );
    });
  });

  group('root fromWire dispatch', () {
    test('missing patchKind is a BoundaryErr naming the valid kinds', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(
        has(src, 'final kind = ZorphyPatchWire.patchKindOf(raw);'),
        isTrue,
      );
      expect(has(src, 'if (kind == null) {'), isTrue);
      expect(has(src, "path: '/patchKind',"), isTrue);
      expect(
        has(src, "expected: 'String (one of: shared, Leaf, Other)',"),
        isTrue,
      );
    });

    test('entityType is validated against the whole hierarchy', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(src, "final hierarchy = const <String>['Note', 'Leaf'];"),
        isTrue,
      );
      expect(
        has(
          src,
          'if (entityType != null && !hierarchy.contains(entityType)) {',
        ),
        isTrue,
      );
      expect(has(src, "path: '/entityType',"), isTrue);
    });

    test('a non-map ops is a BoundaryErr', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(
          src,
          "final ops = ZorphyPatchWire.opsOf(raw, '', <FieldViolation>[]);",
        ),
        isTrue,
      );
      expect(has(src, 'if (ops == null) {'), isTrue);
      expect(has(src, "path: '/ops',"), isTrue);
      expect(has(src, "expected: 'Map<String, Object?>',"), isTrue);
    });

    test('shared and subtype kinds decode onto the shared surface', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(
          src,
          "if (kind == 'shared' || const <String>['Leaf'].contains(kind)) {",
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'final decoded = NoteSharedPatch.fromWire( ops, mode: mode, maxDepth: maxDepth, depth: depth, );',
        ),
        isTrue,
      );
      expect(has(src, "final sharedKeys = const <String>['id'];"), isTrue);
    });

    test('unknown op keys are violations for EVERY kind', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(has(src, 'final unknown = <FieldViolation>[];'), isTrue);
      expect(has(src, 'for (final key in ops.keys) {'), isTrue);
      expect(has(src, 'if (!sharedKeys.contains(key)) {'), isTrue);
      expect(
        has(
          src,
          r"""path: '$prefix/$key', expected: 'one of: ${sharedKeys.join(', ')}', actual: ZorphyPatchWire.describe(ops[key]),""",
        ),
        isTrue,
      );
    });

    test('decode folds: ok+no-unknown is BoundaryOk, errors get prefixed', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(has(src, '(value) => unknown.isEmpty'), isTrue);
      expect(has(src, '? BoundaryOk<NotePatch>(value)'), isTrue);
      expect(
        has(
          src,
          '...ZorphyPatchWire.prefix(error.violations, prefix), ...unknown, ], ), );',
        ),
        isTrue,
      );
    });

    test('an unrecognized kind is a BoundaryErr', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      // The final fall-through return (after the shared/subtype branch).
      final tail = src.substring(
        src.lastIndexOf('return BoundaryErr<NotePatch>('),
      );
      expect(has(tail, 'actual: ZorphyPatchWire.describe(kind),'), isTrue);
    });
  });

  group('shared class', () {
    test('extends the root patch, final, overrides every root field', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('tags', 'List<String>')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, 'final class NoteSharedPatch extends NotePatch'), isTrue);
      expect(has(src, '@override final PatchValue<String> id;'), isTrue);
      expect(
        has(src, '@override final PatchValue<List<String>> tags;'),
        isTrue,
      );
    });

    test('apply dispatches each subtype arm through copyWith', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, 'if (isEmpty) return target;'), isTrue);
      expect(has(src, 'if (target is Leaf) {'), isTrue);
      expect(has(src, 'if (target is Other) {'), isTrue);
      expect(has(src, 'return target.copyWith('), isTrue);
      expect(
        has(src, 'id: this.id.isUnchanged ? target.id : this.id.valueOrNull,'),
        isTrue,
      );
    });

    test('a narrowed subtype field type casts the written value', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {
          'Leaf': {'id': 'String'},
        },
      );
      expect(
        has(
          src,
          'id: this.id.isUnchanged ? target.id : this.id.valueOrNull as String,',
        ),
        isTrue,
      );
    });

    test('an unmatched target throws ArgumentError naming the root', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(
        has(src, "'NotePatch cannot apply to \${target.runtimeType}'"),
        isTrue,
      );
    });

    test('shared compose guards against a non-shared next', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, 'if (next.isEmpty) return this;'), isTrue);
      expect(has(src, 'if (isEmpty) return next;'), isTrue);
      expect(has(src, 'if (next is! NoteSharedPatch) {'), isTrue);
      expect(
        has(src, r"'NoteSharedPatch cannot compose ${next.runtimeType}',"),
        isTrue,
      );
      expect(
        has(
          src,
          'return NoteSharedPatch(id: next.id.isUnchanged ? this.id : next.id);',
        ),
        isTrue,
      );
    });

    test('shared invert has NO kind guard and reads root fields', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, 'NoteSharedPatch invert(Note before)'), isTrue);
      expect(has(src, 'cannot invert'), isFalse);
      expect(
        has(
          src,
          'return NoteSharedPatch( id: this.id.isUnchanged ? const PatchValue.unchanged() : PatchValue.set(before.id), );',
        ),
        isTrue,
      );
    });

    test('shared toEnvelope uses patchKind shared and the root entityType', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, "'entityType': 'Note',"), isTrue);
      expect(has(src, "'patchKind': 'shared',"), isTrue);
    });
  });

  group('subtype class', () {
    test('extends the root patch by default, basePatchName when given', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      expect(has(src, 'final class LeafPatch extends NotePatch'), isTrue);

      final viaBase = _emitter.emitSubtypePatch(
        subtypeName: 'DeployEvent',
        rootName: 'Event',
        basePatchName: 'SystemEventPatch',
        fields: [field('env', 'String')],
        sharedFields: const [],
      );
      expect(
        has(viaBase, 'final class DeployEventPatch extends SystemEventPatch'),
        isTrue,
      );
    });

    test('shared fields are marked @override, own fields are not', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('id', 'String'), field('body', 'String')],
        sharedFields: const ['id'],
      );
      expect(has(src, '@override final PatchValue<String> id;'), isTrue);
      expect(has(src, 'final PatchValue<String> body;'), isTrue);
      expect(has(src, '@override final PatchValue<String> body;'), isFalse);
    });

    test('apply is narrowed to the subtype and covariant', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      expect(has(src, 'Leaf apply(covariant Leaf target)'), isTrue);
      expect(has(src, 'if (isEmpty) return target;'), isTrue);
      expect(
        has(
          src,
          'body: this.body.isUnchanged ? target.body : this.body.valueOrNull,',
        ),
        isTrue,
      );
    });

    test(
      'compose keeps the ROOT parameter type and guards after fast paths',
      () {
        final src = _emitter.emitSubtypePatch(
          subtypeName: 'Leaf',
          rootName: 'Note',
          fields: [field('body', 'String')],
          sharedFields: const [],
        );
        expect(has(src, 'NotePatch compose(covariant NotePatch next)'), isTrue);
        final emptyNext = src.indexOf('if (next.isEmpty) return this;');
        final emptyThis = src.indexOf('if (isEmpty) return next;');
        final guard = src.indexOf('if (next is! LeafPatch) {');
        expect(emptyNext, greaterThanOrEqualTo(0));
        expect(emptyThis, greaterThan(emptyNext));
        expect(guard, greaterThan(emptyThis));
        expect(
          has(src, r"'LeafPatch cannot compose ${next.runtimeType}',"),
          isTrue,
        );
      },
    );

    test('invert guards the entity kind then reads prior values', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      expect(has(src, 'LeafPatch invert(Note before)'), isTrue);
      expect(has(src, 'if (before is! Leaf) {'), isTrue);
      expect(
        has(src, "'LeafPatch cannot invert \${before.runtimeType}',"),
        isTrue,
      );
      expect(
        has(
          src,
          'body: this.body.isUnchanged ? const PatchValue.unchanged() : PatchValue.set(before.body),',
        ),
        isTrue,
      );
    });

    test('a field-less subtype: apply returns target, invert returns this', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Bare',
        rootName: 'Note',
        fields: [],
        sharedFields: const [],
      );
      expect(
        has(src, 'Bare apply(covariant Bare target) { return target; }'),
        isTrue,
      );
      expect(
        has(src, 'BarePatch invert(Note before) { return this; }'),
        isTrue,
      );
      expect(has(src, 'return const {};'), isTrue);
    });

    test('subtype envelope names the subtype as entityType and patchKind', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      expect(has(src, "'entityType': 'Leaf',"), isTrue);
      expect(has(src, "'patchKind': 'Leaf',"), isTrue);
    });
  });

  group('intermediate class', () {
    test('extends the base patch and is NOT sealed/final', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'SystemEvent',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('source', 'String')],
        sharedFields: const [],
        leafNames: const ['DeployEvent'],
      );
      expect(has(src, 'class SystemEventPatch extends EventPatch'), isTrue);
    });

    test('apply dispatches each leaf arm and throws on unmatched', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'SystemEvent',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('id', 'String'), field('source', 'String')],
        sharedFields: const ['id'],
        leafNames: const ['DeployEvent', 'AlertEvent'],
        leafFieldTypes: const {
          'DeployEvent': {'id': 'String'},
        },
      );
      expect(
        has(src, 'SystemEvent apply(covariant SystemEvent target)'),
        isTrue,
      );
      expect(has(src, 'if (isEmpty) return target;'), isTrue);
      expect(has(src, 'if (target is DeployEvent) {'), isTrue);
      expect(has(src, 'if (target is AlertEvent) {'), isTrue);
      expect(
        has(
          src,
          'id: this.id.isUnchanged ? target.id : this.id.valueOrNull as String,',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'source: this.source.isUnchanged ? target.source : this.source.valueOrNull,',
        ),
        isTrue,
      );
      expect(
        has(src, "'SystemEventPatch cannot apply to \${target.runtimeType}',"),
        isTrue,
      );
    });

    test('an intermediate private field sharing a member name with a shared '
        'field overrides the shared one', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'Mid',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('_foo', 'String')],
        sharedFields: const ['foo'],
        leafNames: const ['Leaf'],
      );
      // the patch member is the underscore-stripped `foo`, which the root also
      // owns, so the intermediate must redeclare it as an override
      expect(has(src, '@override final PatchValue<String> foo'), isTrue);
    });

    test('an intermediate with no leaves always throws on apply', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'Sys',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('id', 'String')],
        sharedFields: const ['id'],
        leafNames: const [],
      );
      expect(
        has(
          src,
          "Sys apply(covariant Sys target) { if (isEmpty) return target; throw ArgumentError.value( target, 'target', 'SysPatch cannot apply to \${target.runtimeType}', ); }",
        ),
        isTrue,
      );
    });

    test('intermediate invert guards the intermediate kind', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'SystemEvent',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('source', 'String')],
        sharedFields: const [],
        leafNames: const ['DeployEvent'],
      );
      expect(has(src, 'if (before is! SystemEvent) {'), isTrue);
      expect(
        has(src, "'SystemEventPatch cannot invert \${before.runtimeType}',"),
        isTrue,
      );
    });

    test('the intermediate carries its own compose method (#1303)', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'SystemEvent',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('source', 'String')],
        sharedFields: const [],
        leafNames: const ['DeployEvent'],
      );
      // removing the concrete compose add (emit_stage L196) drops this
      // method from the intermediate class
      expect(has(src, 'compose(covariant EventPatch next)'), isTrue);
    });
  });

  group('guards', () {
    test('reserved envelope keys are rejected in every emit path', () {
      for (final reserved in const [
        'ops',
        'patchKind',
        'entityType',
        'principalKey',
      ]) {
        expect(
          () => _emitter.emitStandalone(
            name: 'Doc',
            fields: [field(reserved, 'String')],
          ),
          throwsArgumentError,
        );
        expect(
          () => _emitter.emitRoot(
            rootName: 'Doc',
            fields: [field(reserved, 'String')],
            subtypeNames: const ['Leaf'],
          ),
          throwsArgumentError,
        );
        expect(
          () => _emitter.emitSubtypePatch(
            subtypeName: 'Leaf',
            rootName: 'Doc',
            fields: [field(reserved, 'String')],
            sharedFields: const [],
          ),
          throwsArgumentError,
        );
        expect(
          () => _emitter.emitIntermediatePatch(
            name: 'Mid',
            rootName: 'Doc',
            basePatchName: 'DocPatch',
            fields: [field(reserved, 'String')],
            sharedFields: const [],
            leafNames: const ['Leaf'],
          ),
          throwsArgumentError,
        );
      }
    });

    test(
      'a private _-prefixed field name is checked without the underscore',
      () {
        expect(
          () => _emitter.emitStandalone(
            name: 'Doc',
            fields: [field('_ops', 'String')],
          ),
          throwsArgumentError,
        );
      },
    );

    test('an empty subtype list is rejected for root and shared builds', () {
      expect(
        () => _emitter.emitRoot(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        ),
        throwsArgumentError,
      );
      expect(
        () => _emitter.buildRootClass(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        ),
        throwsArgumentError,
      );
      expect(
        () => _emitter.buildSharedClass(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        ),
        throwsArgumentError,
      );
    });

    test(r'$ in root/subtype names is stripped from emitted identifiers', () {
      final src = _emitter.emitRoot(
        rootName: r'$Note',
        fields: [field('id', 'String')],
        subtypeNames: const [r'$Leaf'],
      );
      expect(
        has(src, 'sealed class NotePatch implements ZorphyPatch<Note>'),
        isTrue,
      );
      expect(has(src, 'if (target is Leaf) {'), isTrue);
      expect(has(src, r'$Note'), isFalse);
    });
  });

  group('helpers', () {
    test('collection types are List/Map/Set with any nullability', () {
      // Pinned through the diff branch choice: collections use
      // zorphyCollectionEquals, everything else !=.
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('a', 'List<String>'),
          field('b', 'Map<String, int>'),
          field('c', 'Set<String>'),
          field('d', 'List<String>?'),
          field('e', 'String'),
        ],
      );
      expect(
        has(src, 'patch_a = !zorphyCollectionEquals(previous.a, next.a)'),
        isTrue,
      );
      expect(
        has(src, 'patch_b = !zorphyCollectionEquals(previous.b, next.b)'),
        isTrue,
      );
      expect(
        has(src, 'patch_c = !zorphyCollectionEquals(previous.c, next.c)'),
        isTrue,
      );
      expect(
        has(src, 'patch_d = !zorphyCollectionEquals(previous.d, next.d)'),
        isTrue,
      );
      expect(has(src, 'patch_e = previous.e != next.e'), isTrue);
    });

    test('type arguments split on top-level commas only', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('m', 'Map<String, Map<String, int>>')],
      );
      // The nested map value must survive as its own type argument.
      expect(
        has(src, 'ZorphyPatchWire.mapValue<String, Map<String, int>>('),
        isTrue,
      );
      expect(
        has(
          src,
          'decodeValue: (entry, entryPath, violations) => ZorphyPatchWire.mapValue<String, int>( entry, entryPath, violations,',
        ),
        isTrue,
      );
    });
  });

  // ── survivors of the #420 baseline sweep (53 mutants) ───────────────────
  // Each test below pins the exact emitted fragment of one surviving mutant
  // site, so the re-sweep kills it.

  group('baseline-survivor kills (issue #420)', () {
    test('shared/intermediate field override matches both raw and member name '
        '(lines 236-237 / 520-521: || between the two contains checks)', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'Mid',
        rootName: 'R',
        basePatchName: 'RPatch',
        fields: [field('_priv', 'String'), field('pub', 'int')],
        sharedFields: const ['_priv', 'pub'],
        leafNames: const ['L'],
      );
      // `_priv` matches only via the _-stripped member name; `pub` via the
      // raw name — both must be marked @override.
      expect(has(src, '@override final PatchValue<String> priv;'), isTrue);
      expect(has(src, '@override final PatchValue<int> pub;'), isTrue);
      // And a NON-shared field stays unmarked.
      final own = _emitter.emitIntermediatePatch(
        name: 'Mid',
        rootName: 'R',
        basePatchName: 'RPatch',
        fields: [field('own', 'int')],
        sharedFields: const ['pub'],
        leafNames: const ['L'],
      );
      expect(has(own, '@override final PatchValue<int> own;'), isFalse);
    });

    test('narrowed subtype field casts, unnarrowed does not '
        '(lines 312 / 793: == null ternary arms)', () {
      final plain = _emitter.emitRoot(
        rootName: 'N',
        fields: [field('id', 'String')],
        subtypeNames: const ['L'],
        subtypeFieldTypes: const {},
      );
      expect(
        has(
          plain,
          'id: this.id.isUnchanged ? target.id : this.id.valueOrNull,',
        ),
        isTrue,
      );
      final narrowed = _emitter.emitRoot(
        rootName: 'N',
        fields: [field('id', 'String')],
        subtypeNames: const ['L'],
        subtypeFieldTypes: const {
          'L': {'id': 'String'},
        },
      );
      expect(
        has(
          narrowed,
          'id: this.id.isUnchanged ? target.id : this.id.valueOrNull as String,',
        ),
        isTrue,
      );
    });

    test('standalone compose takes the interface type, subtype the root type '
        '(line 963: covariant = parameterType == null)', () {
      final sa = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(sa, 'DocPatch compose(ZorphyPatch<Doc> next)'), isTrue);
      expect(has(sa, 'DocPatch compose(covariant'), isFalse);
      final sub = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      expect(has(sub, 'NotePatch compose(covariant NotePatch next)'), isTrue);
    });

    test('guard placement differs by parameterType (lines 987 / 989)', () {
      final sa = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      // standalone: guard BEFORE `if (isEmpty) return next;`
      expect(
        sa.indexOf('if (next is! DocPatch)') <
            sa.indexOf('if (isEmpty) return next;'),
        isTrue,
      );
      final sub = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('body', 'String')],
        sharedFields: const [],
      );
      // subtype: guard AFTER `if (isEmpty) return next;`
      expect(
        sub.indexOf('if (next is! LeafPatch)') >
            sub.indexOf('if (isEmpty) return next;'),
        isTrue,
      );
    });

    test('wire encode: List recurses element-wise, Map entry-wise, DateTime ISO '
        '(lines 1324 / 1328 / 1333)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('l', 'List<String>'),
          field('m', 'Map<String, int>'),
          field('d', 'DateTime'),
          field('s', 'String'),
        ],
      );
      expect(
        has(
          src,
          "wire['l'] = this.l.valueOrNull?.map((element) => element).toList();",
        ),
        isTrue,
      );
      expect(
        has(
          src,
          "wire['m'] = this.m.valueOrNull?.map((key, value) => MapEntry(key, value));",
        ),
        isTrue,
      );
      expect(
        has(src, "wire['d'] = this.d.valueOrNull?.toIso8601String();"),
        isTrue,
      );
      expect(has(src, "wire['s'] = this.s.valueOrNull;"), isTrue);
    });

    test('nullable decode: explicit-null CLEAR branch, local null check, '
        'nullable element reader (lines 1387 / 1391 / 1404)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('opt', 'String?'), field('ol', 'List<int?>')],
      );
      expect(
        has(src, 'if (rawValue == null) return PatchValue<String?>.set(null);'),
        isTrue,
      );
      expect(
        has(
          src,
          'return optDecoded == null ? null : PatchValue<String?>.set(optDecoded);',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          '(element, elementPath, violations) => (element == null ? null : ZorphyPatchWire.as<int>(element, elementPath, violations)),',
        ),
        isTrue,
      );
    });

    test('scalar wire decode arms: DateTime / double / num (lines 1425 / 1428 / 1431)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('d', 'DateTime'),
          field('r', 'double'),
          field('n', 'num'),
        ],
      );
      expect(has(src, 'ZorphyPatchWire.asDateTime('), isTrue);
      expect(has(src, 'ZorphyPatchWire.asDouble('), isTrue);
      expect(has(src, 'ZorphyPatchWire.asNum('), isTrue);
    });

    test('root fromWire guard branches (lines 1163 / 1173 / 1182 / 1189) and '
        'concrete ops guard (line 1286)', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('t', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(has(root, 'if (kind == null) {'), isTrue);
      expect(
        has(
          root,
          'if (entityType != null && !hierarchy.contains(entityType)) {',
        ),
        isTrue,
      );
      expect(has(root, 'if (ops == null) {'), isTrue);
      expect(
        has(
          root,
          "if (kind == 'shared' || const <String>['Leaf', 'Other'].contains(kind)) {",
        ),
        isTrue,
      );
      final concrete = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        has(concrete, "if (ops != null && ops.containsKey('a')) {"),
        isTrue,
      );
    });

    test('multi-element const list literals keep every element '
        '(lines 1078 / 1158: list.clear mutant drops the second element)', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('t', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(
        has(root, "const <String>['Leaf', 'Other'].contains(kind)"),
        isTrue,
      );
      expect(
        has(root, "final sharedKeys = const <String>['id', 't'];"),
        isTrue,
      );
      final wire = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(wire, 'final wire = <String, Object?>{};'), isTrue);
    });

    test('leafNames.isEmpty branch (line 295) and _isCollectionType arms '
        '(lines 623 / 624)', () {
      final empty = _emitter.emitIntermediatePatch(
        name: 'Sys',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: [field('id', 'String')],
        sharedFields: const ['id'],
        leafNames: const [],
      );
      expect(
        has(
          empty,
          'Sys apply(covariant Sys target) { if (isEmpty) return target; '
          'throw ArgumentError.value(',
        ),
        isTrue,
      );
      // _isCollectionType || chain: List, Map, Set all take the content path.
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('l', 'List<String>'),
          field('m', 'Map<String, int>'),
          field('s', 'Set<String>'),
        ],
      );
      expect(
        has(src, 'patch_l = !zorphyCollectionEquals(previous.l, next.l)'),
        isTrue,
      );
      expect(
        has(src, 'patch_m = !zorphyCollectionEquals(previous.m, next.m)'),
        isTrue,
      );
      expect(
        has(src, 'patch_s = !zorphyCollectionEquals(previous.s, next.s)'),
        isTrue,
      );
    });

    test('diff != arms for scalar fields (lines 878 / 928)', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(
        has(
          root,
          'final patch_id = previous.id != next.id ? PatchValue<String>.set(next.id) : const PatchValue<String>.unchanged();',
        ),
        isTrue,
      );
      final sa = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(sa, 'final patch_a = previous.a != next.a'), isTrue);
    });
  });

  // ── second-round survivors (26 mutants after the first kill pass) ────────

  group('round-2 survivor kills (issue #420)', () {
    test('every emitted member builder call lands: the class carries all '
        'algebra members (removeVoidCall2 on c.methods.add / ..returns / '
        '..requiredParameters sites)', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      // Root: abstract algebra surface + getters typed bool.
      expect(has(root, 'bool get isEmpty'), isTrue);
      expect(has(root, 'bool get isNotEmpty'), isTrue);
      expect(has(root, 'Note apply(covariant Note target);'), isTrue);
      expect(has(root, 'NotePatch compose(covariant NotePatch next);'), isTrue);
      expect(has(root, 'NotePatch invert(Note before);'), isTrue);
      expect(has(root, 'Map<String, Object?> toWire();'), isTrue);
      expect(
        has(root, 'Map<String, Object?> toEnvelope({Object? principalKey});'),
        isTrue,
      );
      // Intermediate: concrete toWire + fromWire + covariant apply.
      final inter = _emitter.emitIntermediatePatch(
        name: 'M',
        rootName: 'R',
        basePatchName: 'RP',
        fields: [field('x', 'String')],
        sharedFields: const [],
        leafNames: const ['L'],
      );
      expect(has(inter, 'Map<String, Object?> toWire()'), isTrue);
      expect(
        has(inter, 'static ZorphyBoundaryResult<MPatch> fromWire'),
        isTrue,
      );
      expect(has(inter, 'M apply(covariant M target)'), isTrue);
      // Subtype: covariant narrowed apply.
      final sub = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('b', 'String')],
        sharedFields: const [],
      );
      expect(has(sub, 'Leaf apply(covariant Leaf target)'), isTrue);
    });

    test(r'fieldValue decode args in order: (ops[name], "$prefix/name", violations) '
        '(lines 1288-1289 arg3 swap)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        has(
          src,
          r"final Object? rawValue = ZorphyPatchWire.fieldValue( ops['a'], '$prefix/a', violations, );",
        ),
        isTrue,
      );
    });

    test('ArgumentError.value args in order: (value, paramName, message) '
        '(line 1511 arg4 swap)', () {
      // The empty-subtype guard throws ArgumentError.value(subtypeNames,
      // 'subtypeNames', <message>) — check the parameter name and that the
      // thrown value IS the subtype list.
      try {
        _emitter.emitRoot(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        );
        fail('expected ArgumentError');
      } on ArgumentError catch (e) {
        expect(e.name, 'subtypeNames');
        expect(e.invalidValue, isA<List<String>>());
        expect((e.invalidValue as List<String>).isEmpty, isTrue);
        expect(e.message, contains('at least one concrete subtype'));
      }
    });

    test('root fromWire literals: describe(null) on the missing-kind path, '
        'describe(kind) on the unknown-kind path (lines 1167 / 1223)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(has(src, 'actual: ZorphyPatchWire.describe(null)'), isTrue);
      expect(has(src, 'actual: ZorphyPatchWire.describe(kind)'), isTrue);
    });

    test('shared-override || chain matches the _-stripped member name too '
        '(line 520)', () {
      final src = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('_priv', 'String')],
        sharedFields: const ['_priv'],
      );
      expect(has(src, '@override final PatchValue<String> priv;'), isTrue);
    });

    test('non-generic field type takes the plain as<T> read (line 1339 || '
        'guard: no type arguments)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, 'ZorphyPatchWire.as<String>('), isTrue);
      expect(has(src, 'listValue'), isFalse);
      expect(has(src, 'mapValue'), isFalse);
    });
  });

  // ── round-3 survivors (23 mutants: removeVoidCall on builder statements,
  //    string-literal arith.div, and two boolean chains) ────────────────────
  // Deleting a builder statement changes WHICH members the emitted class
  // carries, so asserting each member's exact emitted declaration kills it.

  group('round-3 survivor kills (issue #420)', () {
    test('root class carries the abstract getter, algebra surface, and bool '
        'getters (lines 393 / 664 / 680 / 690 / 707 / 722 / 730)', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(has(root, 'PatchValue<String> get id;'), isTrue);
      expect(has(root, 'bool get isEmpty'), isTrue);
      expect(has(root, 'bool get isNotEmpty'), isTrue);
      expect(has(root, 'Note apply(covariant Note target);'), isTrue);
      expect(has(root, 'NotePatch compose(covariant NotePatch next);'), isTrue);
      expect(has(root, 'NotePatch invert(Note before);'), isTrue);
      expect(has(root, 'Map<String, Object?> toWire();'), isTrue);
    });

    test('shared class carries the override field and the NON-covariant apply '
        'target (lines 441 / 768)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(src, '@override final PatchValue<String> id;'), isTrue);
      // The shared patch's apply takes a plain (non-covariant) root target —
      // distinct from the root's abstract covariant declaration.
      expect(has(src, 'Note apply(Note target)'), isTrue);
      expect(has(src, 'if (target is Leaf) {'), isTrue);
    });

    test(
      'intermediate carries fluent builders for every field plus concrete '
      'toWire/fromWire and a covariant apply (lines 245 / 267 / 275 / 292)',
      () {
        final src = _emitter.emitIntermediatePatch(
          name: 'M',
          rootName: 'R',
          basePatchName: 'RP',
          fields: [field('x', 'String'), field('y', 'int')],
          sharedFields: const [],
          leafNames: const ['L'],
        );
        expect(has(src, 'MPatch withX(String value)'), isTrue);
        expect(has(src, 'MPatch withY(int value)'), isTrue);
        expect(has(src, 'Map<String, Object?> toWire()'), isTrue);
        expect(
          has(src, 'static ZorphyBoundaryResult<MPatch> fromWire'),
          isTrue,
        );
        expect(has(src, 'M apply(covariant M target)'), isTrue);
      },
    );

    test('subtype carries a covariant narrowed apply (line 816); standalone '
        'compose/invert declarations and concrete toWire return type '
        '(lines 966 / 1028 / 1070)', () {
      final sub = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('b', 'String')],
        sharedFields: const [],
      );
      expect(has(sub, 'Leaf apply(covariant Leaf target)'), isTrue);
      final sa = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(sa, 'DocPatch compose(ZorphyPatch<Doc> next)'), isTrue);
      expect(has(sa, 'DocPatch invert(Doc before)'), isTrue);
      expect(has(sa, 'Map<String, Object?> toWire()'), isTrue);
    });

    test('root diff emits one change local per field (line 883)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('t', 'String')],
        subtypeNames: const ['Leaf'],
      );
      expect(has(src, 'final patch_id = previous.id != next.id'), isTrue);
      expect(has(src, 'final patch_t = previous.t != next.t'), isTrue);
    });

    test('root fromWire emits the /patchKind path literal on BOTH error paths '
        '(lines 1167 / 1223 arith.div inside the string literal)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      // missing-kind path and unknown-kind fall-through both carry it
      expect(src.split("path: '/patchKind',").length - 1, 2);
      expect(has(src, 'actual: ZorphyPatchWire.describe(null)'), isTrue);
      expect(has(src, 'actual: ZorphyPatchWire.describe(kind)'), isTrue);
    });

    test('root fromWire entityType guard keeps both && arms (line 1173)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf', 'Other'],
      );
      expect(
        has(
          src,
          'if (entityType != null && !hierarchy.contains(entityType)) {',
        ),
        isTrue,
      );
    });

    test('generic vs non-generic decode split (line 1339 || guard)', () {
      final gen = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('l', 'List<String>')],
      );
      expect(has(gen, 'ZorphyPatchWire.listValue<String>('), isTrue);
      final plain = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(plain, 'ZorphyPatchWire.as<String>('), isTrue);
      expect(has(plain, 'listValue'), isFalse);
    });

    test('empty-subtype guard still fires after the emitRoot body head '
        '(line 101 removeVoidCall1 on _requireSubtypes call)', () {
      expect(
        () => _emitter.emitRoot(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        ),
        throwsArgumentError,
      );
    });
  });

  // ── round-4 survivors: removeVoidCall deletes `m.annotations.add(refer(
  //    'override'))` (the @override annotation disappears from emitted
  //    source) and a handful of member-builder calls. Each is killed by
  //    asserting the exact @override-annotated declaration / member. ────────

  group('round-4 survivor kills (issue #420)', () {
    test('every algebra member on the root is @override-annotated '
        '(lines 690 / 707 / 722 / 730 removeVoidCall2)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      for (final decl in [
        'Note apply(covariant Note target);',
        'NotePatch compose(covariant NotePatch next);',
        'NotePatch invert(Note before);',
        'Map<String, Object?> toWire();',
      ]) {
        expect(has(src, '@override $decl'), isTrue, reason: decl);
      }
    });

    test('isEmpty / isNotEmpty getters are @override bool getters '
        '(lines 664 / 680)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, '@override bool get isEmpty'), isTrue);
      expect(has(src, '@override bool get isNotEmpty'), isTrue);
    });

    test('shared apply and subtype apply are @override '
        '(lines 768 / 816)', () {
      final shared = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
        subtypeFieldTypes: const {},
      );
      expect(has(shared, '@override Note apply(Note target)'), isTrue);
      final sub = _emitter.emitSubtypePatch(
        subtypeName: 'Leaf',
        rootName: 'Note',
        fields: [field('b', 'String')],
        sharedFields: const [],
      );
      expect(has(sub, '@override Leaf apply(covariant Leaf target)'), isTrue);
    });

    test('intermediate apply is @override (line 292)', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'M',
        rootName: 'R',
        basePatchName: 'RP',
        fields: [field('x', 'String')],
        sharedFields: const [],
        leafNames: const ['L'],
      );
      expect(has(src, '@override M apply(covariant M target)'), isTrue);
    });

    test('concrete compose / invert / toWire are @override '
        '(lines 966 / 1028 / 1070)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        has(src, '@override DocPatch compose(ZorphyPatch<Doc> next)'),
        isTrue,
      );
      expect(has(src, '@override DocPatch invert(Doc before)'), isTrue);
      expect(has(src, '@override Map<String, Object?> toWire()'), isTrue);
    });

    test('isEmpty getter is added on the intermediate and root/shared classes '
        '(lines 245 / 393 / 441 removeVoidCall2 on _isEmptyGetter)', () {
      final inter = _emitter.emitIntermediatePatch(
        name: 'M',
        rootName: 'R',
        basePatchName: 'RP',
        fields: [field('x', 'String')],
        sharedFields: const [],
        leafNames: const ['L'],
      );
      expect(has(inter, 'bool get isEmpty'), isTrue);
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      // root + shared both declare it
      expect(root.split('bool get isEmpty').length - 1, 2);
    });

    test('intermediate carries toEnvelope and diff (lines 267 / 275)', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'M',
        rootName: 'R',
        basePatchName: 'RP',
        fields: [field('x', 'String')],
        sharedFields: const [],
        leafNames: const ['L'],
      );
      expect(has(src, "'patchKind': 'M',"), isTrue);
      expect(has(src, 'static MPatch diff(M previous, M next)'), isTrue);
    });

    test('root diff emits one args entry per field (line 883 '
        'removeVoidCall2 on args.add)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String'), field('t', 'String')],
        subtypeNames: const ['Leaf'],
      );
      final diffStart = src.indexOf('static NotePatch diff(');
      expect(diffStart, greaterThanOrEqualTo(0));
      final diffBlock = src.substring(diffStart);
      expect(
        has(diffBlock, 'return NoteSharedPatch(id: patch_id, t: patch_t);'),
        isTrue,
      );
      expect(has(diffBlock, 'return NoteSharedPatch(id: patch_id);'), isFalse);
    });

    test('emitRoot runs the subtype guard BEFORE the reserved-field guard '
        '(line 101 removeVoidCall1 on the _requireSubtypes call)', () {
      // With both violations present, the original emitRoot throws the
      // subtype error first (its _requireSubtypes call precedes
      // _requireNoReservedFields); the mutant skips it and throws the
      // reserved-field error ('fields') instead.
      expect(
        () => _emitter.emitRoot(
          rootName: 'Note',
          fields: [field('ops', 'String')],
          subtypeNames: const [],
        ),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'subtypeNames'),
        ),
      );
    });

    test('_typeArguments: a non-generic type returns null (plain as<T> read), '
        'a generic type splits (line 1339 || chain)', () {
      final plain = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      final gen = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('l', 'List<String>')],
      );
      // plain: no listValue/mapValue anywhere, only as<String>
      expect(has(plain, 'ZorphyPatchWire.as<String>('), isTrue);
      expect(has(plain, 'listValue'), isFalse);
      // generic: listValue present, no bare as<List<String>>
      expect(has(gen, 'ZorphyPatchWire.listValue<String>('), isTrue);
      expect(has(gen, 'as<List<String>>'), isFalse);
      // A type ending in '>' but containing no '<' exercises the `open < 0`
      // arm of the ||: the original returns null (plain as<T> read), the
      // or->and mutant proceeds to split and emits a collection reader.
      final weird = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('w', 'Foo>')],
      );
      expect(has(weird, 'ZorphyPatchWire.as<Foo>'), isTrue);
      expect(has(weird, 'listValue'), isFalse);
      expect(has(weird, 'mapValue'), isFalse);
      final missingClose = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('w', 'Foo<Bar')],
      );
      expect(has(missingClose, 'ZorphyPatchWire.as<Foo<Bar>'), isTrue);
      expect(has(missingClose, 'listValue'), isFalse);
      expect(has(missingClose, 'mapValue'), isFalse);
      final map = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('m', 'Map<String, int>')],
      );
      expect(has(map, 'ZorphyPatchWire.mapValue<String, int>('), isTrue);
      // A Map with the wrong arity ('Map<String>' — one arg) must NOT take
      // the mapValue branch: the `args.length == 2` arm of the && chain.
      final badMap = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('m', 'Map<String>')],
      );
      expect(has(badMap, 'mapValue'), isFalse);
    });

    test('fromWire guards ops with `ops != null && ops.containsKey` — both '
        'arms pinned (line 1173 && chain)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(has(src, "if (ops != null && ops.containsKey('a')) {"), isTrue);
      // The guard text appears exactly once per field; a mutant dropping the
      // `ops != null` arm changes the literal.
      expect(src.split("ops != null && ops.containsKey('a')").length - 1, 1);
    });

    test('root diff constructor call carries every field arg (line 791 '
        'removeVoidCall2 on args.add in the root diff)', () {
      final src = _emitter.emitRoot(
        rootName: 'Note',
        fields: [
          field('id', 'String'),
          field('t', 'String'),
          field('x', 'int'),
        ],
        subtypeNames: const ['Leaf'],
      );
      // All three args in declaration order; the mutant drops the last add.
      // The root `diff` passes each field's change local (#1001/#1009), so the
      // args are the `patch_<member>` locals, not bare members.
      expect(
        has(
          src,
          'return NoteSharedPatch(id: patch_id, t: patch_t, x: patch_x);',
        ),
        isTrue,
      );
      expect(
        has(src, 'return NoteSharedPatch(id: patch_id, t: patch_t);'),
        isFalse,
      );
    });

    test(
      'root diff method itself carries every field arg (line 883 '
      'removeVoidCall2 — the .shared factory emits the same string, so pin '
      'the COUNT: factory + diff = 2; dropping the diff args.add leaves 1)',
      () {
        final src = _emitter.emitRoot(
          rootName: 'Note',
          fields: [
            field('id', 'String'),
            field('t', 'String'),
            field('x', 'int'),
          ],
          subtypeNames: const ['Leaf'],
        );
        // The `.shared` factory (line 380) forwards its own parameters while
        // the abstract root's `diff` (line 886) forwards the change locals
        // (#1001/#1009), so the two returns are distinct strings. The
        // removeVoidCall2 mutant drops only the diff's args.add: pin BOTH full
        // returns, so losing either one still fails.
        expect(
          src.split('return NoteSharedPatch(id: id, t: t, x: x);').length - 1,
          1,
        );
        expect(
          src
                  .split(
                    'return NoteSharedPatch(id: patch_id, t: patch_t, x: patch_x);',
                  )
                  .length -
              1,
          1,
        );
      },
    );

    test('intermediate shared-override || chain matches raw AND member names '
        '(line 222)', () {
      final src = _emitter.emitIntermediatePatch(
        name: 'M',
        rootName: 'R',
        basePatchName: 'RP',
        fields: [
          field('_priv', 'String'),
          field('pub', 'int'),
          field('own', 'int'),
        ],
        sharedFields: const ['_priv', 'pub'],
        leafNames: const ['L'],
      );
      expect(has(src, '@override final PatchValue<String> priv;'), isTrue);
      expect(has(src, '@override final PatchValue<int> pub;'), isTrue);
      expect(has(src, '@override final PatchValue<int> own;'), isFalse);
    });

    test('wire encode List arm requires the List< prefix (line 1211 && chain): '
        'a Map field takes the MapEntry arm, never the element map', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('m', 'Map<String, int>')],
      );
      expect(
        has(
          src,
          "wire['m'] = this.m.valueOrNull?.map((key, value) => MapEntry(key, value));",
        ),
        isTrue,
      );
      expect(
        has(src, "wire['m'] = this.m.valueOrNull?.map((element)"),
        isFalse,
      );
    });

    test(
      '_typeArguments || guard (line 1226): Foo> (no <) takes the plain read',
      () {
        final weird = _emitter.emitStandalone(
          name: 'Doc',
          fields: [field('w', 'Foo>')],
        );
        expect(has(weird, 'ZorphyPatchWire.as<Foo>'), isTrue);
        expect(has(weird, 'listValue'), isFalse);
        expect(has(weird, 'mapValue'), isFalse);
      },
    );
  });

  group('round-5 survivor kills (issue #420)', () {
    test('changedPaths composes the field name into the pointer '
        '(lines 848 / 851 arith.div)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('tags', 'List<String>')],
      );
      expect(
        has(src, r"paths.add(pointer.isEmpty ? '/tags' : '/tags$pointer');"),
        isTrue,
      );
    });

    test('a keyed list is element-level: diffKeyed, listDelta and a delta '
        'wrapper (lines 665 / 677 / 684)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          NameTypeClassComment('tags', 'List<DraftA>', '', elementKey: 'id'),
        ],
      );
      expect(has(src, 'ListPatchDelta.diffKeyed('), isTrue);
      expect(has(src, 'keyOf: (element) => element.id'), isTrue);
      expect(has(src, 'ZorphyPatchWire.listDelta<DraftA>('), isTrue);
      expect(
        has(
          src,
          'return decoded == null '
          '? null '
          ': PatchValue<List<DraftA>>.delta(decoded);',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'return decoded == null '
          '? null '
          ': PatchValue<List<DraftA>>.set(decoded);',
        ),
        isTrue,
      );
      // `_carriesDelta` decides the apply/compose/invert arms too: a keyed
      // list must keep the delta branch there, not fall back to a set value.
      expect(
        has(
          src,
          'this.tags.isDelta ? this.tags.deltaOrNull!.apply(target.tags)',
        ),
        isTrue,
      );
    });

    test('the list-delta classifier keys on the List type, not elementKey '
        'alone (line 682 || guard)', () {
      // `_elementKeyFor` only ever sets elementKey on a `List<E>`, but the
      // classifier itself must still reject a non-List type: otherwise a
      // 1-argument generic that is not a list is diffed as a keyed list.
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          NameTypeClassComment('tags', 'Set<int>', '', elementKey: 'id'),
        ],
      );
      expect(has(src, 'ListPatchDelta.diffKeyed('), isFalse);
      // #1462: a non-nullable Set<int> diffs through SetPatchDelta, never a
      // keyed-list delta, even when elementKey is set.
      expect(has(src, 'PatchValue<Set<int>>.delta('), isTrue);
      expect(has(src, 'SetPatchDelta.diff(previous.tags, next.tags)'), isTrue);
    });

    test('a non-Map 2-argument generic is not a map delta '
        '(line 671 || guard)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('pair', 'Pair<String, int>')],
      );
      expect(has(src, 'ZorphyPatchWire.mapDelta<'), isFalse);
      expect(has(src, 'MapPatchDelta.diff('), isFalse);
      expect(has(src, 'ZorphyPatchWire.as<Pair<String, int>>'), isTrue);
    });

    test('a nullable map is not a map delta (line 671 || guard)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('optMap', 'Map<String, int>?')],
      );
      expect(has(src, 'ZorphyPatchWire.mapValue<String, int>('), isTrue);
      expect(has(src, 'ZorphyPatchWire.mapDelta<'), isFalse);
    });

    test('a map decode keeps both null guards (lines 1670 / 1679)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('matrix', 'Map<String, List<int>>')],
      );
      expect(
        has(
          src,
          'return decoded == null '
          '? null '
          ': PatchValue<Map<String, List<int>>>.set(decoded);',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'return decoded == null '
          '? null '
          ': PatchValue<Map<String, List<int>>>.delta(decoded);',
        ),
        isTrue,
      );
    });

    test('a nullable enum ELEMENT encodes its null guard (line 1572)', () {
      // The scalar arm has its own guard (line 1516); the element arm is a
      // different line, so it needs a collection whose element is nullable.
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field(
            'statuses',
            'List<Status?>',
            enumElementTypes: const {'Status'},
          ),
        ],
      );
      expect(
        has(src, 'element == null ? null : EnumName(element).name'),
        isTrue,
      );
    });

    test('a Set decodes through setValue and rebuilds the set '
        '(line 1738 == guard)', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('set', 'Set<String>')],
      );
      expect(has(src, 'ZorphyPatchWire.setValue<String>('), isTrue);
      expect(has(src, 'strict: mode == ZorphyWireMode.strict,'), isTrue);
    });
  });
}
