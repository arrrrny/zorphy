import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/exchangeable_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Row 79 (specs/440): pin `ExchangeableDetector` over temp fixtures. The
/// dialect annotations match by simple NAME (no import needed), so fixtures
/// resolve inside the surrounding zorphy_migrator analysis context. All
/// fixtures are resolved in ONE batched `detect` pass — context construction
/// dominates the per-mutant cost of the focused sweep.
void main() {
  final dir = Directory(
    p.join(Directory.current.path, 'test', 'runtime', 'tmp', 'exch_det'),
  );
  final srcs = <String, String>{};
  final models = <String, List<FreezedClassModel>>{};
  final inputs = <String, String>{};

  void fixture(String name, String body) {
    srcs[name] = body;
  }

  // ---- fixtures ----
  fixture('plain', '''
class Nothing { const Nothing(); }
enum Real { a, b }
''');

  fixture('precedence', '''
@ExchangeableObject()
@ExchangeableEnum()
class Both_ {
  static const one = _internal(0);
}
''');

  fixture('prefixed', '''
@lib0.ExchangeableEnum()
class Prefixed_ {
  static const one = _internal(0);
}
''');

  fixture('bare_annotation', '''
@ExchangeableObject
class Bare_ {
  final int id;
  Bare_({required this.id});
}
''');

  fixture('nosuffix', '''
@ExchangeableObject()
class Plain {
  final int id;
  Plain({required this.id});
}
''');

  fixture('annot_empty_ctor', '''
@ExchangeableObject()
class A_ {
  final int x;
  @ExchangeableObjectConstructor()
  A_({required this.x});
}
''');

  fixture('annot_asserts', '''
@ExchangeableObject()
class AA_ {
  final int x;
  @ExchangeableObjectConstructor()
  AA_({required this.x}) {
    assert(x > 0);
  }
}
''');

  fixture('annot_body', '''
@ExchangeableObject()
class AB_ {
  final int x;
  int get y;
  @ExchangeableObjectConstructor()
  AB_({required this.x}) {
    x + 1;
  }
}
''');

  fixture('annot_inits', '''
@ExchangeableObject()
class AI_ {
  final int x;
  @ExchangeableObjectConstructor()
  AI_({int? v}) : x = (v ?? 0);
}
''');

  fixture('plain_inits', '''
@ExchangeableObject()
class PI_ {
  final int x;
  PI_({required this.x}) : assert(x != 0);
}
''');

  fixture('factory_skip', '''
@ExchangeableObject()
class F_ {
  final int x;
  F_({required this.x});
  factory F_.from(int v) => F_(x: v);
}
''');

  fixture('statics', '''
@ExchangeableObject()
class S_ {
  final int x;
  S_({required this.x});
  /// Preserved doc line
  static S_ empty() => S_(x: 0);
  static S_ get none => S_(x: 1);
  static lib.Other make() => throw UnimplementedError();
  int helper() => x;
}
''');

  fixture('field_kinds', '''
@ExchangeableObject()
class FK_ {
  final int x;
  late int tmp;
  static final int counter = 0;
  FK_({required this.x});
}
''');

  fixture('const_field', '''
@ExchangeableObject()
class K_ {
  final int x;
  const int c = 1;
  K_({required this.x});
}
''');

  fixture('param_matrix', '''
@ExchangeableObject()
class Q_ {
  final int z;
  final String w;
  final int x;
  final int? y;
  Q_(this.z, {this.w = 'k', this.x = 5, this.y});
}
''');

  fixture('field_doc', '''
@ExchangeableObject()
class D_ {
  /// The identifier.
  final int id;
  D_({required this.id});
}
''');

  fixture('class_doc_tp', '''
/// Top doc.
/// More doc.
@ExchangeableObject()
class Gen_<T> {
  final T v;
  Gen_({required this.v});
}
''');

  fixture('enum_int_ok', '''
@ExchangeableEnum()
class Color_ {
  static const red = _internal(0);
  static const green = _internal(1);
  static const int hidden = 5;
  static final int runtime = 7;
}
''');

  fixture('enum_int_gap', '''
@ExchangeableEnum()
class Gap_ {
  static const a = _internal(0);
  static const b = _internal(2);
}
''');

  fixture('enum_int_offset', '''
@ExchangeableEnum()
class One_ {
  static const a = _internal(1);
  static const b = _internal(2);
}
''');

  fixture('enum_str_same', '''
@ExchangeableEnum()
class Same_ {
  /// Doc for a.
  static const a = _internal('a');
  static const b = _internal("b");
}
''');

  fixture('enum_str_diff', '''
@ExchangeableEnum()
class Diff_ {
  static const a = _internal('wireA');
}
''');

  fixture('enum_sym_arg', '''
@ExchangeableEnum()
class Sym_ {
  static const a = _internal(other);
}
''');

  fixture('non_block_body', '''
@ExchangeableObject()
class NB_ {}
''');

  // ---- single batched resolution ----
  setUpAll(() async {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    final paths = <String>[];
    for (final name in srcs.keys) {
      final sub = Directory(p.join(dir.path, name))
        ..createSync(recursive: true);
      final f = File(p.join(sub.path, 'input.dart'))
        ..writeAsStringSync(srcs[name]!);
      paths.add(f.absolute.path);
      inputs[name] = srcs[name]!;
    }
    for (final m in await ExchangeableDetector().detect(paths)) {
      models.putIfAbsent(p.basename(p.dirname(m.filePath)), () => []).add(m);
    }
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  List<FreezedClassModel> found(String name) => models[name] ?? const [];
  FreezedClassModel one(String name) {
    expect(found(name), hasLength(1), reason: name);
    return found(name).single;
  }

  group('entry and recognition', () {
    test('empty file list short-circuits', () async {
      expect(await ExchangeableDetector().detect(const []), isEmpty);
    });

    test('unannotated classes and real enums are skipped', () async {
      expect(found('plain'), isEmpty);
    });

    test('object annotation wins over enum on the same class', () async {
      expect(one('precedence').dialect, ModelDialect.exchangeableObject);
    });

    test('prefixed annotation name still matches by simple name', () async {
      expect(one('prefixed').dialect, ModelDialect.exchangeableEnum);
    });

    test('annotation without call parens matches', () async {
      expect(one('bare_annotation').name, 'Bare');
    });

    test('trailing underscore is stripped, others pass through', () async {
      expect(one('nosuffix').name, 'Plain');
      expect(one('bare_annotation').fields.single.type, 'int');
    });
  });

  group('object model', () {
    test('annotated ctor with empty body stays convertible', () async {
      final m = one('annot_empty_ctor');
      expect(m.isMigratable, isTrue);
      expect(m.fields.map((f) => f.name), ['x']);
      expect(m.hasFromJson, isTrue);
      expect(m.hasToJson, isFalse);
    });

    test('assert-only body is informational, conversion proceeds', () async {
      final m = one('annot_asserts');
      expect(m.isMigratable, isTrue);
      expect(
        m.informationalItems.single.reason,
        contains('assert-only constructor body dropped'),
      );
    });

    test('annotated ctor with statements is manual', () async {
      final m = one('annot_body');
      expect(m.isMigratable, isFalse);
      expect(
        m.manualItems.any(
          (i) => i.reason.contains('non-empty body or initializers'),
        ),
        isTrue,
      );
      expect(
        m.manualItems.any((i) => i.reason.contains('custom getter')),
        isTrue,
        reason: 'int get y also reported',
      );
    });

    test('annotated ctor with initializers is manual', () async {
      final m = one('annot_inits');
      expect(m.isMigratable, isFalse);
      expect(
        m.manualItems.any(
          (i) => i.reason.contains('non-empty body or initializers'),
        ),
        isTrue,
      );
    });

    test('unannotated ctor initializers are fine', () async {
      final m = one('plain_inits');
      expect(m.isMigratable, isTrue);
      expect(m.manualItems, isEmpty);
    });

    test('factory ctors contribute nothing', () async {
      final m = one('factory_skip');
      expect(m.fields.map((f) => f.name), ['x']);
      expect(m.manualItems, isEmpty);
    });

    test('static self-returning members are preserved verbatim', () async {
      final m = one('statics');
      expect(m.staticMethods, hasLength(2));
      expect(m.staticMethods.first, startsWith('  /// Preserved doc line'));
      expect(m.staticMethods.first, contains('static S_ empty()'));
      expect(m.staticMethods.last, contains('static S_ get none'));
      expect(
        m.informationalItems.map((i) => i.construct),
        containsAll(['S.empty', 'S.none']),
      );
      expect(m.informationalItems.first.reason, contains('preserved verbatim'));
    });

    test('foreign statics and instance methods are manual', () async {
      final m = one('statics');
      expect(m.isMigratable, isFalse);
      final constructs = m.manualItems.map((i) => i.construct).toList();
      expect(constructs, containsAll(['S.make', 'S.helper']));
      expect(
        m.manualItems.firstWhere((i) => i.construct == 'S.make').reason,
        contains('custom method'),
      );
    });

    test('instance field not in ctor is manual; static is skipped', () async {
      final m = one('field_kinds');
      expect(
        m.manualItems.single.construct,
        'FK.tmp',
      );
      expect(
        m.manualItems.single.reason,
        contains('instance field not a constructor parameter'),
      );
    });

    test('const instance field is skipped, not manual', () async {
      final m = one('const_field');
      expect(m.manualItems, isEmpty);
      expect(m.fields.map((f) => f.name), ['x']);
    });

    test('param matrix: positional, defaulted, named', () async {
      final m = one('param_matrix');
      final byName = {for (final f in m.fields) f.name: f};
      expect(byName.keys, containsAll(['z', 'w', 'x', 'y']));
      expect(byName['z']!.type, 'int');
      expect(byName['z']!.isRequired, isTrue);
      expect(byName['w']!.type, 'String');
      expect(byName['w']!.isRequired, isFalse);
      expect(byName['w']!.defaultExpression, "'k'");
      expect(byName['x']!.defaultExpression, '5');
      expect(byName['y']!.type, 'int?');
      expect(m.manualItems, isEmpty);
    });

    test('field docs ride the matching param', () async {
      expect(one('field_doc').fields.single.docComment, '/// The identifier.');
    });

    test('class doc joined and type params kept', () async {
      final m = one('class_doc_tp');
      expect(m.name, 'Gen');
      expect(m.typeParameters, ['T']);
      expect(m.docComment, '/// Top doc.\n/// More doc.');
      expect(m.fields.single.type, 'T');
    });

    test('empty class body yields no members', () async {
      final m = one('non_block_body');
      expect(m.fields, isEmpty);
      expect(m.manualItems, isEmpty);
      expect(m.isMigratable, isTrue);
    });

    test('span covers the class declaration', () async {
      final m = one('field_doc');
      final abs = File(p.join(dir.path, 'field_doc', 'input.dart'))
          .readAsStringSync();
      expect(
        abs.substring(m.spanStart, m.spanEnd),
        startsWith('@ExchangeableObject()'),
      );
      expect(abs.substring(m.spanStart, m.spanEnd), endsWith('}'));
    });
  });

  group('enum model', () {
    test('const members listed in order; non-consts and wire args sorted', () async {
      final m = one('enum_int_ok');
      expect(m.dialect, ModelDialect.exchangeableEnum);
      expect(m.name, 'Color');
      expect(m.enumMembers, ['red', 'green', 'hidden']);
      expect(m.informationalItems, isEmpty);
      expect(m.hasFromJson, isFalse);
    });

    test('non-sequential int wire is informational', () async {
      final m = one('enum_int_gap');
      expect(
        m.informationalItems.single.reason,
        contains('not sequential 0..n-1'),
      );
      expect(m.informationalItems.single.reason, contains('0, 2'));
    });

    test('offset-but-sequential-looking ints are non-sequential', () async {
      final m = one('enum_int_offset');
      expect(m.informationalItems.single.reason, contains('1, 2'));
    });

    test('string wire equal to name is silent (both quote styles)', () async {
      final m = one('enum_str_same');
      expect(m.informationalItems, isEmpty);
      expect(m.enumMembers, ['a', 'b']);
      expect(m.enumMemberDocs.first, '/// Doc for a.');
    });

    test('string wire differing from name is informational', () async {
      final m = one('enum_str_diff');
      expect(
        m.informationalItems.single.reason,
        contains('differs from the member name'),
      );
      expect(m.informationalItems.single.construct, 'Diff.a');
    });

    test('symbolic wire arg is ignored quietly', () async {
      final m = one('enum_sym_arg');
      expect(m.enumMembers, ['a']);
      expect(m.informationalItems, isEmpty);
    });
  });
}
