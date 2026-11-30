// Evaluated behavioral tests for the pure helpers in lib/src/helpers.dart
// (issue #419 — raise the runtime mutation sweep on helpers.dart to 100% by
// asserting the helpers' real behavior, not shape). Spawn-free: this file is
// part of the fast mutation scope (test/runtime/).

import 'package:test/test.dart';
import 'package:zorphy/src/common/classes.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/helpers.dart';

void main() {
  group('helpers.replaceDollarTypesWithConcrete (evaluated, #419)', () {
    test(r'strips $ from a plain interface type', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA'), 'DraftA');
    });

    test(r'strips $ recursively inside generics', () {
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, $Child>'),
        'Map<String, Child>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'List<List<$Item>>'),
        'List<List<Item>>',
      );
    });

    test('preserves outer nullability (mutant: drops ? -> killed)', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA?'), 'DraftA?');
      expect(replaceDollarTypesWithConcrete('String?'), 'String?');
    });

    test('leaves concrete types untouched', () {
      expect(replaceDollarTypesWithConcrete('String'), 'String');
      expect(replaceDollarTypesWithConcrete('int'), 'int');
    });

    test(r'strips $ only after the last dot of a prefixed base', () {
      // Prefix kept, $ removed from the type segment only.
      expect(replaceDollarTypesWithConcrete(r'foo.$Bar'), 'foo.Bar');
      expect(
        replaceDollarTypesWithConcrete(r'foo.$Outer<$Inner>'),
        'foo.Outer<Inner>',
      );
    });

    test('splits multiple generic args at top level only', () {
      expect(
        replaceDollarTypesWithConcrete(r'Map<$K, List<$V>>'),
        'Map<K, List<V>>',
      );
      // Nested comma inside inner brackets must not split the outer arg.
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, Map<$A, $B>>'),
        'Map<String, Map<A, B>>',
      );
    });

    test('inner nullable generic arg keeps its ?', () {
      expect(replaceDollarTypesWithConcrete(r'List<$Item?>'), 'List<Item?>');
    });

    test('closing bracket before the opening one is not a generic', () {
      // Kills both negations of `lastBracket > firstBracket`: with `>` before
      // any `<`, indexOf('<') == -1 so the generic path is skipped entirely.
      // A `>` with a `<` AFTER it (lastIndexOf('>') < indexOf('<')) is not a
      // generic either — e.g. 'a>b<c' keeps the simple path.
      expect(replaceDollarTypesWithConcrete('a>b<c'), 'a>b<c');
    });

    test('generic brackets must nest to be treated as one generic', () {
      // Kills the `char == '<'` / `char == '>'` -> `!=` mutants: with those
      // flipped, the bracket-depth tracking inverts and the output changes.
      expect(
        replaceDollarTypesWithConcrete('Map<String, List<int>>'),
        'Map<String, List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'Map<List<$A, $B>, $C>'),
        'Map<List<A, B>, C>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, Map<$A,$B>>'),
        'Map<String, Map<A,B>>',
      );
    });

    test(r'top-level comma split with $ args on both sides', () {
      // Kills the `bracketDepth == 0` -> `!= 0` mutant on the comma branch:
      // at top level (depth 0) the comma MUST split the arguments.
      expect(replaceDollarTypesWithConcrete(r'Map<$K, $V>'), 'Map<K, V>');
      expect(replaceDollarTypesWithConcrete('Map<int, int>'), 'Map<int, int>');
    });

    test('a comma inside nested brackets must NOT split the outer args', () {
      // Kills the `char == ',' && bracketDepth == 0` -> `||` mutant: under
      // `||` a nested comma (depth > 0) would wrongly split.
      expect(
        replaceDollarTypesWithConcrete('Map<String, Map<int, int>>'),
        'Map<String, Map<int, int>>',
      );
    });

    test('generic base and inner content use exact bracket offsets', () {
      // Kills the substring offset-swap mutants (54/55): the base is
      // everything before the FIRST '<' and the inner content is between
      // firstBracket+1 and lastBracket.
      expect(replaceDollarTypesWithConcrete(r'List<$A>'), 'List<A>');
      expect(
        replaceDollarTypesWithConcrete(r'Map<$K, List<$V>>'),
        'Map<K, List<V>>',
      );
    });

    test(
      'prefixed generic keeps the whole prefix and cleans only the tail',
      () {
        // Kills the lastIndexOf('.') ± 1 mutants on the generic path.
        expect(replaceDollarTypesWithConcrete(r'p.q.r<$X>'), 'p.q.r<X>');
      },
    );

    test('simple prefixed type cleans only after the LAST dot', () {
      // Kills the lastIndexOf('.') ± 1 mutants on the simple path: only the
      // segment after the last dot has its $ stripped.
      expect(replaceDollarTypesWithConcrete(r'foo.$Bar.Baz'), r'foo.$Bar.Baz');
    });

    test('inner nullable generic arg keeps its ?', () {
      // Kills the `input.length - 1` -> `+ 1` mutant on the simple path.
      expect(replaceDollarTypesWithConcrete(r'List<$X?>'), 'List<X?>');
    });

    test('bracket depth inc/dec keep nested generics intact', () {
      // Kills the `bracketDepth++` / `bracketDepth--` mutants: with the
      // depth tracking broken, nested brackets mis-split the arguments.
      expect(
        replaceDollarTypesWithConcrete('Map<int, List<int>>'),
        'Map<int, List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete('List<Map<int, int>>'),
        'List<Map<int, int>>',
      );
    });

    test('plain characters pass through the else branch verbatim', () {
      // Kills the else-branch mutants on the char loop.
      expect(replaceDollarTypesWithConcrete('List<int>'), 'List<int>');
    });

    test('no-prefix generic base is fully dollar-stripped', () {
      // Kills the baseType.replaceAll('\$', '') arg-swap mutant.
      expect(replaceDollarTypesWithConcrete(r'$A<$B>'), 'A<B>');
    });

    test('comma splitting preserves exact spacing of each argument', () {
      // Kills the remaining comma-branch mutants: the split happens at
      // top-level commas only and each argument keeps its own exact spacing
      // (no trim), e.g. 'Map<$K,$V>' joins back with ',' -> 'Map<K,V>'.
      expect(replaceDollarTypesWithConcrete(r'Map<$K,$V>'), 'Map<K,V>');
      // Regression: a '>' with no matching '<' must NOT enter the generic
      // branch (firstBracket == -1). The inverted-guard mutant crashed here
      // with RangeError on substring(0, -1); pin the master behaviour.
      expect(replaceDollarTypesWithConcrete('a>b'), 'a>b');
      expect(
        replaceDollarTypesWithConcrete('Map<int,List<int>>'),
        'Map<int,List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete('Map<int , int>'),
        'Map<int , int>',
      );
      expect(
        replaceDollarTypesWithConcrete('List<Map<int,int>>'),
        'List<Map<int,int>>',
      );
      expect(replaceDollarTypesWithConcrete('A<B,C<D,E>>'), 'A<B,C<D,E>>');
    });
  });

  group('helpers.getDistinctFields (evaluated, #419)', () {
    Interface ifaceWith(String name, String type) =>
        Interface('I', const [], const [], [NameType(name, type)]);

    test('class field matching an interface field keeps the class field', () {
      final result = getDistinctFields(
        [
          NameTypeClassComment('x', 'String', 'C'),
          NameTypeClassComment('y', 'bool', 'C'),
        ],
        [ifaceWith('x', 'int')],
      );
      expect(result.map((f) => f.name), ['x', 'y']);
      expect(result.first.type, 'String');
      expect(result.first.className, 'C');
    });

    test('matched interface fields are actually appended to the result', () {
      final result = getDistinctFields(
        [NameTypeClassComment('x', 'String', 'C')],
        [ifaceWith('x', 'int')],
      );
      expect(result, hasLength(1));
      expect(result.single.name, 'x');
      expect(result.single.type, 'String');
    });

    test('interface declaration order has priority over class field order', () {
      final result = getDistinctFields(
        [
          NameTypeClassComment('y', 'String', 'C'),
          NameTypeClassComment('x', 'int', 'C'),
        ],
        [
          Interface('I', const [], const [], [
            NameType('x', 'int'),
            NameType('y', 'String'),
          ]),
        ],
      );
      expect(result.map((field) => field.name), ['x', 'y']);
    });

    test('interface-only field is synthesized with the interface name', () {
      final result = getDistinctFields(
        [NameTypeClassComment('b', 'int', 'C')],
        [ifaceWith('a', 'String')],
      );
      expect(result.map((f) => f.name), ['a', 'b']);
      expect(result.first.type, 'String');
      expect(result.first.className, 'I');
    });

    test('duplicate class fields collapse to one', () {
      final result = getDistinctFields([
        NameTypeClassComment('x', 'String', 'C'),
        NameTypeClassComment('x', 'String', 'C'),
      ], const []);
      expect(result.length, 1);
    });

    test('field shared by two interfaces is added once', () {
      final result = getDistinctFields(const [], [
        ifaceWith('x', 'String'),
        ifaceWith('x', 'int'),
      ]);
      expect(result.length, 1);
      expect(result.single.type, 'String');
    });

    test('empty inputs yield an empty result', () {
      expect(getDistinctFields(const [], const []), isEmpty);
    });
  });

  group('helpers.parseListMapFieldType (evaluated, #419)', () {
    test('returns null for a non-list type', () {
      expect(parseListMapFieldType('String'), isNull);
      expect(parseListMapFieldType(r'$Draft'), isNull);
    });

    test('returns null for a list whose element is not a Map', () {
      expect(parseListMapFieldType('List<int>'), isNull);
      expect(parseListMapFieldType('List<String>'), isNull);
    });

    test('parses a bare Map element', () {
      final parsed = parseListMapFieldType('List<Map>');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map');
      expect(parsed.isNullable, isFalse);
    });

    test('parses a Map<K, V> element and keeps its full text', () {
      final parsed = parseListMapFieldType('List<Map<String, dynamic>>');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map<String, dynamic>');
      expect(parsed.isNullable, isFalse);
    });

    test('detects list-level nullability', () {
      final parsed = parseListMapFieldType('List<Map<String, int>>?');
      expect(parsed, isNotNull);
      expect(parsed!.isNullable, isTrue);
      expect(parsed.elementType, 'Map<String, int>');
    });

    test('trims surrounding whitespace before parsing', () {
      final parsed = parseListMapFieldType('  List<Map>  ');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map');
    });

    test('null when List< prefix present but closing > missing', () {
      // Kills the `!startsWith || !endsWith` -> `&&` mutant: only one side fails.
      expect(parseListMapFieldType('List<int'), isNull);
    });

    test('null when trailing > present but List< prefix absent', () {
      // The other single-sided failure of the same guard.
      expect(parseListMapFieldType('Map<String, int>'), isNull);
    });

    test('null when only one of the List<> guards fails', () {
      // Kills the `!startsWith('List<') || !endsWith('>')` -> `&&` mutant:
      // under `&&` a string failing exactly one side would wrongly pass.
      expect(parseListMapFieldType('List<int'), isNull); // no '>'
      expect(parseListMapFieldType('Map<String, int>'), isNull); // no List<
      expect(parseListMapFieldType('int'), isNull); // both fail
      expect(parseListMapFieldType('List'), isNull); // both fail
      expect(parseListMapFieldType('List<Map'), isNull); // no '>', Map arm
      expect(parseListMapFieldType('List<Map<String, int'), isNull);
    });
  });

  group('helpers.fieldCastExpression (evaluated, #419)', () {
    test('non list-map field keeps the plain hard cast', () {
      expect(fieldCastExpression('e', 'String'), 'e as String');
      expect(fieldCastExpression('e', r'$Draft'), r'e as $Draft');
      expect(fieldCastExpression('e', 'List<int>'), 'e as List<int>');
    });

    test('list-map field emits the checked element-wise conversion', () {
      final out = fieldCastExpression('e', 'List<Map<String, dynamic>>');
      expect(out, contains('e is List<Map<String, dynamic>> ? e :'));
      // Fast path returns the value untouched; slow path casts to List<dynamic>.
      expect(out, contains('(e as List<dynamic>). map('));
      expect(out, contains('e is Map<String, dynamic> ? e :'));
      expect(
        out,
        contains('Map<String, dynamic>.from(e as Map<dynamic, dynamic>)'),
      );
      expect(out, endsWith('toList())'));
    });

    test('bare Map element list-map uses the Map element in the guard', () {
      final out = fieldCastExpression('e', 'List<Map>');
      expect(out, contains('e is List<Map> ? e :'));
      expect(out, contains('e is Map ? e : Map.from('));
    });
  });

  group('helpers.enumMemberName (evaluated, #419)', () {
    test('leaves an ordinary name unchanged', () {
      expect(enumMemberName('id'), 'id');
      expect(enumMemberName('title'), 'title');
    });

    test('strips a single leading underscore', () {
      expect(enumMemberName('_private'), 'private');
    });

    test('escapes names colliding with implicit enum members', () {
      expect(enumMemberName('values'), 'values_');
      expect(enumMemberName('index'), 'index_');
      expect(enumMemberName('name'), 'name_');
    });

    test('escapes a stripped name that collides', () {
      expect(enumMemberName('_values'), 'values_');
    });
  });

  group('helpers.getEnumPropertyList (evaluated, #419)', () {
    test('empty field list yields an empty string', () {
      expect(getEnumPropertyList(const [], 'C'), '');
    });

    test(r'emits an enum named <Class>$ with one member per field', () {
      final out = getEnumPropertyList([
        NameTypeClassComment('a', 'String', 'C'),
        NameTypeClassComment('b', 'int', 'C'),
      ], 'C');
      expect(out, contains('enum C\$ {'));
      expect(out, contains('a,b'));
      expect(out, endsWith('}\n'));
    });

    test(r'strips $ from the class name in the enum name', () {
      final out = getEnumPropertyList([
        NameTypeClassComment('a', 'String', r'$C'),
      ], r'$C');
      expect(out, contains('enum C\$ {'));
    });

    test('escapes a reserved member name', () {
      final out = getEnumPropertyList([
        NameTypeClassComment('values', 'String', 'C'),
      ], 'C');
      expect(out, contains('values_'));
    });
  });

  group('helpers.getPatchClass (evaluated, #419)', () {
    test('fieldless class emits a minimal patch + placeholder enum', () {
      final out = getPatchClass(const [], 'Empty', const []);
      expect(
        out,
        contains('class EmptyPatch extends PatchBase<Empty, Empty\$>'),
      );
      expect(
        out,
        contains('EmptyPatch extends PatchBase<Empty, Empty\$> {\n\n'),
      );
      expect(out, contains('Empty applyTo(Empty entity)'));
      expect(
        out,
        contains(
          '  Empty applyTo(Empty entity) {\n'
          '    return entity.patchWithEmpty(this);\n'
          '  }',
        ),
      );
      expect(out, contains('enum Empty\$ { none }'));
      expect(out, contains('}\n\n/// Placeholder field enum'));
    });

    test('scalar field emits a withX setter with a nullable param', () {
      final out = getPatchClass(
        [NameTypeClassComment('title', 'String', 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withTitle(String? value)'));
      expect(out, contains('patchMap[C\$.title] = value;'));
      expect(out, contains('    return this;\n  }\n'));
      expect(out, contains('  }\n\n'));
      expect(
        out,
        contains(
          '  CPatch withTitle(String? value) {\n'
          '    patchMap[C\$.title] = value;\n'
          '    return this;\n'
          '  }',
        ),
      );
      // A scalar (non-Zorphy) field gets no nested patch methods: String is
      // not a known class, not a List</Map< of one, so the whole
      // isZorphyType disjunction is false and the else arm is skipped.
      expect(out, isNot(contains('withTitlePatch(')));
    });

    test('leading-underscore field name is stripped in the setter', () {
      final out = getPatchClass(
        [NameTypeClassComment('_count', 'int', 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withCount(int? value)'));
      expect(out, contains('patchMap[C\$.count] = value;'));
    });

    test('null field type falls back to dynamic', () {
      final out = getPatchClass(
        [NameTypeClassComment('x', null, 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withX(dynamic value)'));
    });

    test('already-nullable field type is not double-suffixed', () {
      final out = getPatchClass(
        [NameTypeClassComment('x', 'String?', 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withX(String? value)'));
    });

    test('generic type param emits a dynamic setter', () {
      // cleanBaseType 'T' is in genericTypeNames -> parameterType is dynamic.
      final out = getPatchClass(
        [NameTypeClassComment('value', 'T', 'C')],
        'C',
        const [],
        const ['T'],
      );
      expect(out, contains('CPatch withValue(dynamic value)'));
    });

    test('generic container of a type param emits a dynamic setter', () {
      // baseType.contains('<') && contains a generic name -> dynamic.
      final out = getPatchClass(
        [NameTypeClassComment('value', 'List<T>', 'C')],
        'C',
        const [],
        const ['T'],
      );
      expect(out, contains('CPatch withValue(dynamic value)'));
    });

    test(r'$Zorphy single field emits withXPatch + withXPatchFunc', () {
      final out = getPatchClass(
        [NameTypeClassComment('child', r'$Child', 'C')],
        'C',
        const ['Child'],
      );
      expect(out, contains('CPatch withChildPatch(ChildPatch patch)'));
      expect(out, contains('CPatch withChildPatchFunc('));
      expect(out, contains('ChildPatch Function(ChildPatch)'));
      expect(out, contains('    return this;\n  }\n\n'));
      expect(
        out,
        contains('      return patch(currentPatch).applyTo(current as Child);'),
      );
      expect(
        out,
        contains(
          '  CPatch withChildPatchFunc(ChildPatch Function(ChildPatch) patch) {\n'
          '    patchMap[C\$.child] = (dynamic current) {\n'
          '      var currentPatch = ChildPatch();\n'
          '      return patch(currentPatch).applyTo(current as Child);\n'
          '    };\n'
          '    return this;\n'
          '  }',
        ),
      );
      expect(out, contains('    };\n    return this;\n  }'));
      expect(
        out,
        contains(
          '  CPatch withChildPatch(ChildPatch patch) {\n'
          '    patchMap[C\$.child] = patch;\n'
          '    return this;\n'
          '  }',
        ),
      );
      expect(out, endsWith('}'));
    });

    test('known (cross-file) class field emits nested patch methods', () {
      final out = getPatchClass(
        [NameTypeClassComment('child', 'Child', 'C')],
        'C',
        const ['Child'],
      );
      expect(out, contains('CPatch withChildPatch(ChildPatch patch)'));
    });

    test(r'List<$Item> field emits updateXAt', () {
      final out = getPatchClass(
        [NameTypeClassComment('items', r'List<$Item>', 'C')],
        'C',
        const ['Item'],
      );
      expect(out, contains('CPatch updateItemsAt('));
      expect(out, contains('ItemPatch Function(ItemPatch)'));
      expect(out, contains('List<Item>.from(list)'));
      expect(
        out,
        contains(
          'updatedList[index] = patch(ItemPatch()).applyTo(updatedList[index]);',
        ),
      );
      expect(
        out,
        contains(
          '      if (index >= 0 && index < updatedList.length) {\n'
          '        updatedList[index] = patch(ItemPatch()).applyTo(updatedList[index]);\n'
          '      }',
        ),
      );
      expect(
        out,
        contains(
          '  CPatch updateItemsAt(int index, ItemPatch Function(ItemPatch) patch) {\n'
          '    patchMap[C\$.items] = (List<dynamic> list) {\n'
          '      var updatedList = List<Item>.from(list);\n'
          '      if (index >= 0 && index < updatedList.length) {\n'
          '        updatedList[index] = patch(ItemPatch()).applyTo(updatedList[index]);\n'
          '      }\n'
          '      return updatedList;\n'
          '    };\n'
          '    return this;\n'
          '  }',
        ),
      );
      expect(out, contains('      return updatedList;\n'));
      expect(out, contains('    return this;\n  }\n\n'));
    });

    test(r'Map<String, $Value> field emits updateXValue', () {
      final out = getPatchClass(
        [NameTypeClassComment('byKey', r'Map<String, $Value>', 'C')],
        'C',
        const ['Value'],
      );
      expect(out, contains('CPatch updateByKeyValue('));
      expect(out, contains('Map.from(map)'));
      expect(
        out,
        contains('patch(ValuePatch()).applyTo(updatedMap[key] as Value)'),
      );
      expect(
        out,
        contains(
          '      if (updatedMap.containsKey(key)) {\n'
          '        updatedMap[key] = patch(ValuePatch()).applyTo(updatedMap[key] as Value);\n'
          '      }',
        ),
      );
      expect(
        out,
        contains(
          '  CPatch updateByKeyValue(String key, ValuePatch Function(ValuePatch) patch) {\n'
          '    patchMap[C\$.byKey] = (Map<dynamic, dynamic> map) {\n'
          '      var updatedMap = Map.from(map);\n'
          '      if (updatedMap.containsKey(key)) {\n'
          '        updatedMap[key] = patch(ValuePatch()).applyTo(updatedMap[key] as Value);\n'
          '      }\n'
          '      return updatedMap;\n'
          '    };\n'
          '    return this;\n'
          '  }',
        ),
      );
      expect(out, contains('      return updatedMap;\n'));
      expect(out, contains('    return this;\n  }\n\n'));
    });

    test(r'$$abstract single field emits no nested patch (continue)', () {
      final out = getPatchClass(
        [NameTypeClassComment('base', r'$$Base', 'C')],
        'C',
        const ['Base'],
      );
      expect(out, isNot(contains('withBasePatch(')));
      // The scalar withBase setter is still present.
      expect(out, contains('CPatch withBase('));
    });

    test('Function-typed field is not treated as a Zorphy type', () {
      final out = getPatchClass(
        [NameTypeClassComment('cb', 'Function', 'C')],
        'C',
        const [],
      );
      expect(out, isNot(contains('withCbPatch(')));
    });

    test('enum field is not treated as a Zorphy type', () {
      final out = getPatchClass(
        [NameTypeClassComment('color', 'Color', 'C', isEnum: true)],
        'C',
        const ['Color'],
      );
      expect(out, isNot(contains('withColorPatch(')));
      expect(out, contains('CPatch withColor('));
    });

    test(r'List<$$Abstract> element suppresses updateXAt', () {
      final out = getPatchClass(
        [NameTypeClassComment('items', r'List<$$Shape>', 'C')],
        'C',
        const ['Shape'],
      );
      expect(out, isNot(contains('updateItemsAt(')));
    });

    test('Map<String, int> value is not Zorphy: no updateXValue', () {
      // Kills the `innerType.startsWith("Map<") && …` -> `||` mutant: a Map
      // field whose value is NOT a Zorphy type must not enter the Map arm
      // via the || fall-through.
      final out = getPatchClass(
        [NameTypeClassComment('m', 'Map<String, int>', 'C')],
        'C',
        const [],
      );
      expect(out, isNot(contains('updateMValue(')));
      // And the emitted updateByKeyValue guard keeps containsKey (kills the
      // `!(containsKey(key))` mutant on the Map arm).
      final zorphy = getPatchClass(
        [NameTypeClassComment('byKey', r'Map<String, $Value>', 'C')],
        'C',
        const ['Value'],
      );
      expect(zorphy, contains('if (updatedMap.containsKey(key)) {'));
    });

    test('List and Map Zorphy guards require the matching collection arm', () {
      final list = getPatchClass(
        [NameTypeClassComment('items', r'List<$Item>', 'C')],
        'C',
        const ['Item'],
      );
      expect(list, contains('updateItemsAt'));

      final map = getPatchClass(
        [NameTypeClassComment('values', r'Map<String, $Value>', 'C')],
        'C',
        const ['Value'],
      );
      expect(map, contains('updateValuesValue'));
      expect(map, contains('Map<dynamic, dynamic> map'));
    });

    test('non-List non-Map field is not treated as a collection', () {
      // Kills the `innerType.startsWith("List<") && …` -> `||` mutant: a
      // plain scalar must not enter the List arm via the || fall-through,
      // and a $Zorphy single type must not emit updateXAt either.
      final scalar = getPatchClass(
        [NameTypeClassComment('s', 'String', 'C')],
        'C',
        const [],
      );
      expect(scalar, isNot(contains('updateSAt(')));
      final single = getPatchClass(
        [NameTypeClassComment('x', r'$Child', 'C')],
        'C',
        const ['Child'],
      );
      expect(single, isNot(contains('updateXAt(')));
    });

    test('updateXAt body guards index bounds with &&', () {
      // Kills the `index >= 0 && index < length` -> `||` mutant inside the
      // emitted updateAt closure: the emitted source must carry the &&.
      final out = getPatchClass(
        [NameTypeClassComment('items', r'List<$Item>', 'C')],
        'C',
        const ['Item'],
      );
      expect(out, contains('if (index >= 0 && index < updatedList.length) {'));
    });

    test('dynamic-typed field keeps dynamic (no nullable suffix)', () {
      final out = getPatchClass(
        [NameTypeClassComment('x', 'dynamic', 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withX(dynamic value)'));
    });

    test('dynamic<...> and "dynamic " prefixed types keep their spelling', () {
      // Kills the `startsWith('dynamic<') || startsWith('dynamic ')` -> `&&`
      // mutant: each spelling satisfies exactly one side of the ||.
      final generic = getPatchClass(
        [NameTypeClassComment('d', 'dynamic<String>', 'C')],
        'C',
        const [],
      );
      expect(generic, contains('CPatch withD(dynamic<String> value)'));
      final spaced = getPatchClass(
        [NameTypeClassComment('d', 'dynamic list', 'C')],
        'C',
        const [],
      );
      expect(spaced, contains('CPatch withD(dynamic list value)'));
    });

    test('List<int> and Map<String, int> scalars emit only the setter', () {
      final list = getPatchClass(
        [NameTypeClassComment('g', 'List<int>', 'C')],
        'C',
        const [],
      );
      expect(list, contains('CPatch withG(List<int>? value)'));
      expect(list, isNot(contains('updateGAt(')));
      final map = getPatchClass(
        [NameTypeClassComment('m', 'Map<String, int>', 'C')],
        'C',
        const [],
      );
      expect(map, contains('CPatch withM(Map<String, int>? value)'));
      expect(map, isNot(contains('updateMValue(')));
    });

    test('Function(int) field is not a Zorphy type but gets the else arm', () {
      final out = getPatchClass(
        [NameTypeClassComment('fn', 'Function(int)', 'C')],
        'C',
        const [],
      );
      expect(out, contains('CPatch withFn(Function(int)? value)'));
      // isKnownClassType returns false for Function, so the else arm is
      // skipped and no patch pair is emitted.
      expect(out, isNot(contains('withFnPatch(')));
    });

    test(r'$ class name is dollar-stripped in the patch class name', () {
      final out = getPatchClass(
        [NameTypeClassComment('c', r'$Child', 'C')],
        r'$C',
        const ['Child'],
      );
      expect(out, contains(r'class CPatch extends PatchBase<C, C$>'));
      expect(out, contains('CPatch withCPatch(ChildPatch patch)'));
    });

    test(
      'escaped field names emit wireNameFor override mapping to original names',
      () {
        final out = getPatchClass(
          [
            NameTypeClassComment('name', 'String', 'C'),
            NameTypeClassComment('values', 'int', 'C'),
            NameTypeClassComment('index', 'bool', 'C'),
            NameTypeClassComment('other', 'double', 'C'),
          ],
          'C',
          const [],
        );
        expect(
          out,
          contains(
            '  @override\n  String wireNameFor(C\$ key) {\n    switch (key) {\n      case C\$.name_:\n        return \'name\';\n      case C\$.values_:\n        return \'values\';\n      case C\$.index_:\n        return \'index\';\n    }\n    return key.name;\n  }',
          ),
        );
        expect(out, contains('patchMap[C\$.name_] = value;'));
        expect(out, contains('patchMap[C\$.values_] = value;'));
        expect(out, contains('patchMap[C\$.index_] = value;'));
        expect(out, contains('patchMap[C\$.other] = value;'));
      },
    );
  });

  // Full-output equality (issue #433 mutation-gate completion): dropping any
  // `lines.add(...)` in these emitters changes the exact string, so pinning the
  // whole output kills every removeVoidCall mutant in getEnumPropertyList /
  // getPatchClass at once (lines 205/225/229/238/274/341/345/373/377/397/414/419).
  group('helpers emit full-output equality (#433 mutation gate)', () {
    test('enum output is byte-exact', () {
      expect(
        getEnumPropertyList([
          NameTypeClassComment('a', 'String', 'C'),
          NameTypeClassComment('b', 'int', 'C'),
        ], 'C'),
        "enum C\$ {\na,b\n}\n",
      );
    });
    test('fieldless output is byte-exact', () {
      expect(
        getPatchClass(const [], 'Empty', const []),
        "class EmptyPatch extends PatchBase<Empty, Empty\$> {\n\n  Empty applyTo(Empty entity) {\n    return entity.patchWithEmpty(this);\n  }\n\n}\n\n/// Placeholder field enum for fieldless [Empty].\nenum Empty\$ { none }",
      );
    });
    test('scalar output is byte-exact', () {
      expect(
        getPatchClass(
          [NameTypeClassComment('title', 'String', 'C')],
          'C',
          const [],
        ),
        "class CPatch extends PatchBase<C, C\$> {\n\n  C applyTo(C entity) {\n    return entity.patchWithC(this);\n  }\n\n  CPatch withTitle(String? value) {\n    patchMap[C\$.title] = value;\n    return this;\n  }\n\n}",
      );
    });
    test('list output is byte-exact', () {
      expect(
        getPatchClass(
          [NameTypeClassComment('items', r'List<$Item>', 'C')],
          'C',
          const ['Item'],
        ),
        "class CPatch extends PatchBase<C, C\$> {\n\n  C applyTo(C entity) {\n    return entity.patchWithC(this);\n  }\n\n  CPatch withItems(List<Item>? value) {\n    patchMap[C\$.items] = value;\n    return this;\n  }\n\n  CPatch updateItemsAt(int index, ItemPatch Function(ItemPatch) patch) {\n    patchMap[C\$.items] = (List<dynamic> list) {\n      var updatedList = List<Item>.from(list);\n      if (index >= 0 && index < updatedList.length) {\n        updatedList[index] = patch(ItemPatch()).applyTo(updatedList[index]);\n      }\n      return updatedList;\n    };\n    return this;\n  }\n\n}",
      );
    });
    test('map output is byte-exact', () {
      expect(
        getPatchClass(
          [NameTypeClassComment('byKey', r'Map<String, $Value>', 'C')],
          'C',
          const ['Value'],
        ),
        "class CPatch extends PatchBase<C, C\$> {\n\n  C applyTo(C entity) {\n    return entity.patchWithC(this);\n  }\n\n  CPatch withByKey(Map<String, Value>? value) {\n    patchMap[C\$.byKey] = value;\n    return this;\n  }\n\n  CPatch updateByKeyValue(String key, ValuePatch Function(ValuePatch) patch) {\n    patchMap[C\$.byKey] = (Map<dynamic, dynamic> map) {\n      var updatedMap = Map.from(map);\n      if (updatedMap.containsKey(key)) {\n        updatedMap[key] = patch(ValuePatch()).applyTo(updatedMap[key] as Value);\n      }\n      return updatedMap;\n    };\n    return this;\n  }\n\n}",
      );
    });
    test('single output is byte-exact', () {
      expect(
        getPatchClass(
          [NameTypeClassComment('child', r'$Child', 'C')],
          'C',
          const ['Child'],
        ),
        "class CPatch extends PatchBase<C, C\$> {\n\n  C applyTo(C entity) {\n    return entity.patchWithC(this);\n  }\n\n  CPatch withChild(Child? value) {\n    patchMap[C\$.child] = value;\n    return this;\n  }\n\n  CPatch withChildPatch(ChildPatch patch) {\n    patchMap[C\$.child] = patch;\n    return this;\n  }\n\n  CPatch withChildPatchFunc(ChildPatch Function(ChildPatch) patch) {\n    patchMap[C\$.child] = (dynamic current) {\n      var currentPatch = ChildPatch();\n      return patch(currentPatch).applyTo(current as Child);\n    };\n    return this;\n  }\n\n}",
      );
    });
  });

  group('helpers operator mutants distinguished (#433 mutation gate)', () {
    test(
      'replaceDollarTypesWithConcrete keeps a nested generic arg with a comma (kills the char-loop ==/!= and depth mutants on lines 64/67/70)',
      () {
        // A '<' that opens a NESTED generic before the outer comma: flipping
        // `char == '<'`/`char == '>'` or the `bracketDepth == 0` comma guard
        // mis-splits the arguments and drops the `, C>` tail.
        expect(replaceDollarTypesWithConcrete('Map<A<B>, C>'), 'Map<A<B>, C>');
        expect(
          replaceDollarTypesWithConcrete(r'Map<$A<B>, $C>'),
          'Map<A<B>, C>',
        );
      },
    );
    test(
      'parseListMapFieldType proceeds only when BOTH List< and > hold (kills the || -> && mutant on line 129)',
      () {
        // 'List<Mapx' has the List< prefix but no closing >: the original OR
        // returns null; the AND mutant proceeds and yields element 'Map'.
        expect(parseListMapFieldType('List<Mapx'), isNull);
        expect(parseListMapFieldType('List<Map>'), isNotNull);
      },
    );
    test(
      'getDistinctFields adds a class field via the interface loop in interface order (kills the removeVoidCall on line 21)',
      () {
        // Interface field order [x, a] with x matching a class field: the
        // interface loop must add the CLASS x before the synthesized a. Dropping
        // that add re-orders the result to [a, x, y].
        final result = getDistinctFields(
          [
            NameTypeClassComment('x', 'String', 'C'),
            NameTypeClassComment('y', 'bool', 'C'),
          ],
          [
            Interface('I', const [], const [], [
              NameType('x', 'int'),
              NameType('a', 'String'),
            ]),
          ],
        );
        expect(result.map((f) => f.name), ['x', 'a', 'y']);
        expect(result.first.className, 'C');
      },
    );
  });
}
