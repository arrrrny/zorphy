import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/freezed_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

final _header = "import 'package:freezed_annotation/freezed_annotation.dart';\n";

const _reexport =
    "export 'package:freezed_annotation/freezed_annotation.dart';\n";

void main() {
  final dir = Directory(
    p.join(Directory.current.path, 'test', 'runtime', 'tmp', 'freezed_det'),
  );
  // All fixtures are written up front and resolved in ONE
  // AnalysisContextCollection pass: context construction dominates the cost,
  // and the focused sweep re-runs this suite per mutant — per-test contexts
  // would multiply a ~20 s fixed cost by 61 mutants × CI gate runs.
  final srcs = <String, String>{};
  final extras = <String, List<String>>{};
  final models = <String, List<FreezedClassModel>>{};

  void fixture(String name, String body, {List<String> extra = const []}) {
    srcs[name] = body;
    extras[name] = extra;
  }

  // ---- fixtures ----
  fixture('skip', _header + '''
class Plain { const Plain(); }
enum E { a, b }
''');

  fixture('explicit', _header + '''
@Freezed()
class A with _\$A {
  const factory A({required int x}) = _A;
}
''');

  fixture(
    'prefixed',
    _header + "import 'lib_0.dart' as fz;\n\n" + '''
@fz.freezed
class P with _\$P {
  const factory P({required int x}) = _P;
}
''',
    extra: [_reexport],
  );

  fixture('foreign', '''
class Freezed { const Freezed(); }
const freezed = Freezed();

@Freezed()
class NotIt { const NotIt(); }
''');

  fixture('unfreezed', _header + '''
@unfreezed
class U with _\$U {
  factory U({required int x}) = _U;
}
''');

  fixture('equalfalse', _header + '''
@Freezed(equal: false)
class E with _\$E {
  const factory E({required int x}) = _E;
}
''');

  fixture('fromjson', _header + '''
@freezed
class J with _\$J {
  const factory J({required int x}) = _J;
  const factory J.fromJson(Map<String, dynamic> json) = _J.fromJson;
}
''');

  fixture('coreredirect', _header + '''
@freezed
class C with _\$C {
  const factory C({required int x}) = _\$C;
}
''');

  fixture('noredirect', _header + '''
@freezed
class N with _\$N {
  const factory N({required int x});
}
''');

  fixture('union', _header + '''
@freezed
class S with _\$S {
  const factory S({required int x}) = _S;
  const factory S.a({required int y}) = SA;
  const factory S.b(String w) = SB;
}
''');

  fixture('genctor', _header + '''
@freezed
class G with _\$G {
  const G(this.x);
  final int x;
}
''');

  fixture('namedctor', _header + '''
@freezed
class G2 with _\$G2 {
  const G2.zero() : x = 0;
  final int x;
}
''');

  fixture('members', _header + '''
@freezed
class M with _\$M {
  const factory M({required int x}) = _M;
  int get doubled => x * 2;
  String label() => 'm';
}
''');

  fixture('jsonkey', _header + '''
@freezed
class K with _\$K {
  const factory K({
    @JsonKey(name: 'wire_x') required int x,
  }) = _K;
}
''');

  fixture('default', _header + '''
@freezed
class D with _\$D {
  const factory D({@Default(7) int n}) = _D;
}
''');

  fixture('selfdefault', _header + '''
@freezed
class SD with _\$SD {
  const factory SD({@Default(sd) String sd}) = _SD;
}
''');

  fixture('nameless', _header + '''
@freezed
class FN with _\$FN {
  const factory FN(void cb()) = _FN;
}
''');

  fixture('typed', _header + '''
@freezed
class T with _\$T {
  const factory T({required List<Map<String, int>> deep}) = _T;
}
''');

  fixture('tojson', _header + '''
@Freezed(toJson: true)
class TJ with _\$TJ {
  const factory TJ({required int x}) = _TJ;
}
''');

  fixture('doc', _header + '''
/// First line.
/// Second line.
@freezed
class Doc with _\$Doc {
  const factory Doc({required int x}) = _Doc;
}
''');

  fixture('typeparams', _header + '''
@freezed
class Box<A, B> with _\$Box<A, B> {
  const factory Box({required A a}) = _Box<A, B>;
}
''');

  fixture('span', _header + '''
@freezed
class Sp with _\$Sp {
  const factory Sp({required int x}) = _Sp;
}
''');

  fixture('lines', _header + '''
@freezed
class L with _\$L {
  const factory L({required int x}) = _L;

  int get doubled => x * 2;
}
''');

  // ---- single batched resolution ----
  setUpAll(() async {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    final paths = <String>[];
    for (final name in srcs.keys) {
      final sub = Directory(p.join(dir.path, name))..createSync(recursive: true);
      final extra = extras[name]!;
      for (final lib in extra.asMap().entries) {
        File(p.join(sub.path, 'lib_${lib.key}.dart'))
            .writeAsStringSync(lib.value);
      }
      final f = File(p.join(sub.path, 'input.dart'))
        ..writeAsStringSync(srcs[name]!);
      paths.add(f.absolute.path);
    }
    for (final m in await FreezedDetector().detect(paths)) {
      models.putIfAbsent(p.basename(p.dirname(m.filePath)), () => []).add(m);
    }
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  FreezedClassModel one(String name) {
    final ms = models[name] ?? const [];
    expect(ms, hasLength(1), reason: name);
    return ms.single;
  }

  group('detect entry', () {
    test('empty file list short-circuits', () async {
      expect(await FreezedDetector().detect(const []), isEmpty);
    });
  });

  group('annotation recognition', () {
    test('non-freezed and unnamed classes are skipped', () async {
      expect(models['skip'] ?? const [], isEmpty);
    });

    test('@Freezed() explicit form is detected', () async {
      expect(one('explicit').name, 'A');
      expect(one('explicit').isMigratable, isTrue);
    });

    test('prefixed re-export alias resolves to freezed', () async {
      expect(one('prefixed').name, 'P');
    });

    test('annotation from another library is not freezed', () async {
      // the annotation resolves to the local const whose library is the
      // fixture file itself — the URI check must reject it.
      expect(models['foreign'] ?? const [], isEmpty);
    });

    test('@unfreezed is mutable → manual item, not migratable', () async {
      final m = one('unfreezed');
      expect(m.isUnfreezed, isTrue);
      expect(m.isMigratable, isFalse);
      expect(m.manualItems.single.reason, contains('@unfreezed mutable model'));
    });

    test('Freezed(equal: false) is treated as unfreezed', () async {
      final m = one('equalfalse');
      expect(m.isUnfreezed, isTrue);
      expect(m.isMigratable, isFalse);
    });
  });

  group('constructors', () {
    test('fromJson factory is recognized, not a field or variant', () async {
      final m = one('fromjson');
      expect(m.hasFromJson, isTrue);
      expect(m.isUnion, isFalse);
      expect(m.fields.map((f) => f.name), ['x']);
    });

    test('core unnamed redirect with _\$Name target keeps fields', () async {
      final m = one('coreredirect');
      expect(m.isUnion, isFalse);
      expect(m.fields.map((f) => f.name), ['x']);
    });

    test('factory without redirect is a field source', () async {
      expect(one('noredirect').fields.map((f) => f.name), ['x']);
    });

    test('union variants split from core fields', () async {
      final m = one('union');
      expect(m.isUnion, isTrue);
      expect(m.variants.map((v) => v.factoryName), ['a', 'b']);
      expect(m.variants.first.className, 'SA');
      expect(m.variants.last.fields.single.name, 'w');
      expect(m.fields.map((f) => f.name), ['x']);
    });

    test('generative constructor is manual (non-factory)', () async {
      final m = one('genctor');
      expect(m.isMigratable, isFalse);
      expect(m.manualItems.single.construct, 'G.(unnamed)');
      expect(m.manualItems.single.reason, contains('non-factory constructor'));
    });

    test('named non-factory constructor names itself', () async {
      expect(one('namedctor').manualItems.single.construct, 'G2.zero');
    });

    test('custom getter and method become manual items', () async {
      final m = one('members');
      expect(m.isMigratable, isFalse);
      final reasons = m.manualItems.map((i) => i.reason).toList();
      expect(reasons, contains(contains('custom getter in class body')));
      expect(reasons, contains(contains('custom method in class body')));
      expect(
        m.manualItems.map((i) => i.construct),
        containsAll(['M.doubled', 'M.label']),
      );
    });
  });

  group('fields', () {
    test('@JsonKey is captured verbatim', () async {
      final f = one('jsonkey').fields.single;
      expect(f.jsonKeyAnnotations.single, contains("@JsonKey(name: 'wire_x')"));
    });

    test('@Default captured as defaultExpression', () async {
      final m = one('default');
      expect(m.fields.single.defaultExpression, '7');
      expect(m.manualItems, isEmpty);
    });

    test('@Default referencing its own field is manual', () async {
      final m = one('selfdefault');
      expect(m.manualItems.single.reason, contains('references its own field'));
      expect(m.isMigratable, isFalse);
    });

    test('old-syntax function-typed param keeps its name', () async {
      expect(one('nameless').fields.map((f) => f.name), ['cb']);
    });

    test('resolved display type survives nesting', () async {
      expect(one('typed').fields.single.type, 'List<Map<String, int>>');
    });
  });

  group('options and doc', () {
    test('@Freezed(toJson: true) sets hasToJson', () async {
      expect(one('tojson').hasToJson, isTrue);
    });

    test('class doc comment tokens are joined', () async {
      expect(one('doc').docComment, '/// First line.\n/// Second line.');
    });

    test('type parameters are carried', () async {
      expect(one('typeparams').typeParameters, ['A', 'B']);
    });

    test('span covers the class declaration', () async {
      final m = one('span');
      final src = srcs['span']!;
      final abs = File(
        p.join(dir.path, 'span', 'input.dart'),
      ).readAsStringSync();
      expect(abs, src);
      expect(
        abs.substring(m.spanStart, m.spanEnd),
        startsWith('@freezed\nclass Sp'),
      );
      expect(abs.substring(m.spanStart, m.spanEnd), endsWith('}'));
    });

    test('manual item line points at the member', () async {
      expect(one('lines').manualItems.single.line, 6);
    });
  });
}
