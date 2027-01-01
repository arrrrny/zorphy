import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

typedef _Item = ({
  String name,
  int score,
  List<String> tags,
  String? note,
  Object? payload,
});

void main() {
  final name = ZorphyDescriptorField<_Item, String>(
    'name',
    (item) => item.name,
  );
  final score = ZorphyDescriptorField<_Item, int>(
    'score',
    (item) => item.score,
  );
  final tags = ZorphyDescriptorField<_Item, List<String>>(
    'tags',
    (item) => item.tags,
  );
  final note = ZorphyDescriptorField<_Item, String?>(
    'note',
    (item) => item.note,
  );
  final payload = ZorphyDescriptorField<_Item, Object?>(
    'payload',
    (item) => item.payload,
  );
  final identity = ZorphyDescriptorField<dynamic, dynamic>(
    'identity',
    (value) => value,
  );

  const item = (
    name: 'alpha',
    score: 10,
    tags: ['red', 'blue'],
    note: null,
    payload: 'alpha',
  );
  const other = (
    name: 'beta',
    score: 20,
    tags: ['blue'],
    note: 'note',
    payload: 42,
  );

  test('always filters match every item and serialize empty', () {
    final always = Filter.always<_Item>();
    expect(always, isA<AlwaysMatch<_Item>>());
    expect(always.toJson(), isEmpty);
    expect(always.matches(item), isTrue);
    expect(always.matches(other), isTrue);
    expect(const AlwaysMatch<_Item>().matches(item), isTrue);
  });

  test('equality and inequality preserve operands, JSON, and matching', () {
    final eq = Eq<_Item, String>(name, 'alpha');
    expect(eq.field, same(name));
    expect(eq.value, 'alpha');
    expect(eq.toJson(), {'name': 'alpha'});
    expect(eq.matches(item), isTrue);
    expect(eq.matches(other), isFalse);

    final neq = Neq<_Item, String>(name, 'alpha');
    expect(neq.field, same(name));
    expect(neq.value, 'alpha');
    expect(neq.toJson(), {
      'name': {'neq': 'alpha'},
    });
    expect(neq.matches(item), isFalse);
    expect(neq.matches(other), isTrue);

    final nullEq = Eq<_Item, String?>(note, null);
    expect(nullEq.toJson(), {'note': null});
    expect(nullEq.matches(item), isTrue);
    expect(nullEq.matches(other), isFalse);
  });

  test('comparable filters preserve all four boundaries and JSON', () {
    final gt = Gt<_Item, int>(score, 9);
    expect(gt.toJson(), {
      'score': {'gt': 9},
    });
    expect(gt.matches(item), isTrue);
    expect(Gt<_Item, int>(score, 10).matches(item), isFalse);

    final gte = Gte<_Item, int>(score, 10);
    expect(gte.toJson(), {
      'score': {'gte': 10},
    });
    expect(gte.matches(item), isTrue);
    expect(Gte<_Item, int>(score, 9).matches(item), isTrue);
    expect(Gte<_Item, int>(score, 11).matches(item), isFalse);

    final lt = Lt<_Item, int>(score, 11);
    expect(lt.toJson(), {
      'score': {'lt': 11},
    });
    expect(lt.matches(item), isTrue);
    expect(Lt<_Item, int>(score, 10).matches(item), isFalse);

    final lte = Lte<_Item, int>(score, 10);
    expect(lte.toJson(), {
      'score': {'lte': 10},
    });
    expect(lte.matches(item), isTrue);
    expect(Lte<_Item, int>(score, 11).matches(item), isTrue);
    expect(Lte<_Item, int>(score, 9).matches(item), isFalse);
  });

  test('comparable filters reject null, mixed, and non-comparable values', () {
    final field = ZorphyDescriptorField<Object?, Object?>(
      'value',
      (value) => value,
    );
    final first = Object();
    final second = Object();
    final filters = <Filter<Object?>>[
      Gt<Object?, Object?>(field, first),
      Gte<Object?, Object?>(field, first),
      Lt<Object?, Object?>(field, first),
      Lte<Object?, Object?>(field, first),
    ];

    for (final filter in filters) {
      expect(filter.matches(second), isFalse);
      expect(filter.matches(null), isFalse);
      expect(filter.matches(1), isFalse);
    }
  });

  test('contains handles strings, iterables, nulls, and scalar fallback', () {
    final string = Contains<_Item, String>(name, 'ph');
    expect(string.toJson(), {
      'name': {'contains': 'ph'},
    });
    expect(string.matches(item), isTrue);
    expect(string.matches(other), isFalse);

    final iterable = Contains<_Item, Object?>(tags, 'red');
    expect(iterable.toJson(), {
      'tags': {'contains': 'red'},
    });
    expect(iterable.matches(item), isTrue);
    expect(iterable.matches(other), isFalse);

    final object = Contains<_Item, Object?>(payload, 'alpha');
    expect(object.matches(item), isTrue);
    expect(object.matches(other), isFalse);
    expect(Contains<_Item, Object?>(payload, 42).matches(other), isFalse);
    expect(Contains<_Item, String?>(note, 'note').matches(item), isFalse);
    expect(Contains<_Item, String?>(note, 'note').matches(other), isTrue);
  });

  test('inList preserves membership and JSON', () {
    final filter = InList<_Item, String>(name, ['alpha', 'gamma']);
    expect(filter.field, same(name));
    expect(filter.value, ['alpha', 'gamma']);
    expect(filter.toJson(), {
      'name': {
        'in': ['alpha', 'gamma'],
      },
    });
    expect(filter.matches(item), isTrue);
    expect(filter.matches(other), isFalse);
    expect(InList<_Item, String>(name, []).matches(item), isFalse);
  });

  test('and, or, and not preserve logic, empty identities, and JSON', () {
    final yes = name.eq('alpha');
    final no = name.eq('beta');
    final and = And<_Item>([yes, score.gt(5)]);
    expect(and.toJson(), {
      'and': [yes.toJson(), score.gt(5).toJson()],
    });
    expect(and.matches(item), isTrue);
    expect(And<_Item>([yes, no]).matches(item), isFalse);
    expect(And<_Item>([]).matches(item), isTrue);

    final or = Or<_Item>([no, yes]);
    expect(or.toJson(), {
      'or': [no.toJson(), yes.toJson()],
    });
    expect(or.matches(item), isTrue);
    expect(Or<_Item>([no, score.lt(5)]).matches(item), isFalse);
    expect(Or<_Item>([]).matches(item), isFalse);

    final not = Not<_Item>(yes);
    expect(not.toJson(), {'not': yes.toJson()});
    expect(not.matches(item), isFalse);
    expect(not.matches(other), isTrue);
  });

  test('and and or short-circuit in the same order as every and any', () {
    final yes = name.eq('alpha');
    final no = name.eq('beta');
    final unavailable = ZorphyDescriptorField<_Item, String>('missing');
    final throws = Eq<_Item, String>(unavailable, 'x');

    expect(And<_Item>([no, throws]).matches(item), isFalse);
    expect(Or<_Item>([yes, throws]).matches(item), isTrue);
    expect(
      () => And<_Item>([yes, throws]).matches(item),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('missing'),
        ),
      ),
    );
    expect(
      () => Or<_Item>([no, throws]).matches(item),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('missing'),
        ),
      ),
    );
  });

  test('nested handles null, scalar, empty iterable, and any element', () {
    final red = Eq<dynamic, dynamic>(identity, 'red');
    final collection = Nested<_Item, List<String>>(tags, red);
    expect(collection.toJson(), {
      'tags': {'identity': 'red'},
    });
    expect(collection.matches(item), isTrue);
    expect(collection.matches(other), isFalse);
    expect(
      Nested<_Item, List<String>>(
        tags,
        red,
      ).matches((name: 'empty', score: 0, tags: [], note: null, payload: null)),
      isFalse,
    );

    final scalar = Nested<_Item, String?>(
      note,
      Eq<dynamic, dynamic>(identity, 'note'),
    );
    expect(scalar.toJson(), {
      'note': {'identity': 'note'},
    });
    expect(scalar.matches(item), isFalse);
    expect(scalar.matches(other), isTrue);

    final object = Nested<_Item, Object?>(
      payload,
      Eq<dynamic, dynamic>(identity, 42),
    );
    expect(object.matches(item), isFalse);
    expect(object.matches(other), isTrue);
  });

  test('has and collection extensions preserve list membership', () {
    final has = Has<_Item, String>(tags, 'red');
    expect(has.field, same(tags));
    expect(has.value, 'red');
    expect(has.toJson(), {
      'tags': {'has': 'red'},
    });
    expect(has.matches(item), isTrue);
    expect(has.matches(other), isFalse);
    expect(tags.has('blue').matches(item), isTrue);
    expect(tags.has('green').matches(item), isFalse);
    expect(
      tags.filter(Eq<dynamic, dynamic>(identity, 'red')).matches(item),
      isTrue,
    );
  });

  test('string and nullable-string extensions build contains filters', () {
    expect(name.contains('ph').matches(item), isTrue);
    expect(name.contains('PH').matches(item), isFalse);
    expect(note.contains('note').matches(item), isFalse);
    expect(note.contains('note').matches(other), isTrue);
  });

  test('field and filter extensions preserve every operand', () {
    final eq = name.eq('alpha');
    final neq = name.neq('alpha');
    final gt = score.gt(5);
    final gte = score.gte(10);
    final lt = score.lt(11);
    final lte = score.lte(10);
    final inList = score.isIn([10, 20]);
    final nested = payload.filter(Eq<dynamic, dynamic>(identity, 'alpha'));

    expect(eq.field, same(name));
    expect(neq.field, same(name));
    expect(gt.field, same(score));
    expect(gte.field, same(score));
    expect(lt.field, same(score));
    expect(lte.field, same(score));
    expect(inList.field, same(score));
    expect(nested.field, same(payload));
    expect(eq.matches(item), isTrue);
    expect(neq.matches(other), isTrue);
    expect(gt.matches(item), isTrue);
    expect(gte.matches(item), isTrue);
    expect(lt.matches(item), isTrue);
    expect(lte.matches(item), isTrue);
    expect(inList.matches(item), isTrue);
    expect(nested.matches(item), isTrue);

    final not = eq.not();
    expect(not.filter, same(eq));
    expect(not.matches(item), isFalse);
    expect(not.matches(other), isTrue);
  });
}
