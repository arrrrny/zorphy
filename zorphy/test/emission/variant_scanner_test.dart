// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/variant_scanner.dart:
// the `$Variant(...)` -> `Variant.fromTrusted(...)` retargeting — positional
// binding and the argument splitter (nested brackets/braces and string
// literals must not split the argument list).
//
// Each fixture is a union with a body factory that constructs a variant; the
// emitted `fromTrusted` call is asserted so a scanner regression shows up as a
// wrong forwarded argument list.

@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<String> _compose(String source) async {
  final root = Directory('test/.variant_scanner_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/nodes.dart').writeAsStringSync(source);
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final emitted = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return emitted;
}

void main() {
  test(r'positional $Variant binds each positional to its field', () async {
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make2(int x, String y) {
    return $V(x, y);
  }
}

@ZorphyValue()
class $V implements $U {
  final int a;
  final String b;
  const $V(this.a, this.b);
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    // Positional 1 -> a, positional 2 -> b (positionalIndex advances).
    expect(flat, contains('V.fromTrusted(a:x,b:y)'), reason: flat);
  });

  test('nested brackets/braces/parens with commas are not split', () async {
    // Commas inside nested collections/records must not split the argument
    // list (the bracket or-chain and the `&& depth == 0` comma guard).
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make3() {
    return $V(data: [1, 2, 3], m: {'a': 1, 'b': 2}, n: (1, 2), s: 'x,y {z} [w] (q)');
  }
}

@ZorphyValue()
class $V implements $U {
  final List<int> data;
  final Map<String, int> m;
  // The factory still passes a Record expression `(1, 2)`; the field type is
  // Object? because the boundary codec refuses Record-typed fields (#1440).
  final Object? n;
  final String s;
  const $V({required this.data, required this.m, required this.n, required this.s});
}
''';
    final raw = await _compose(source);
    // Whitespace-tolerant: fail if a nested comma was split apart OR the
    // close-chain mutant (L64) merges args by not decrementing depth on a
    // close — so assert the FULL arg grouping, not just substrings.
    expect(
      raw,
      contains(RegExp(r'data:\s*\[\s*1\s*,\s*2\s*,\s*3\s*\]')),
      reason: raw,
    );
    expect(
      raw,
      contains(RegExp(r"m:\s*\{\s*'a'\s*:\s*1\s*,\s*'b'\s*:\s*2\s*\}")),
      reason: raw,
    );
    expect(raw, contains(RegExp(r'n:\s*\(\s*1\s*,\s*2\s*\)')), reason: raw);
    // The string literal with commas/brackets stays whole (not split, no depth
    // change).
    expect(raw, contains(r"'x,y {z} [w] (q)'"), reason: raw);
    // L64: the four args must be SEPARATE top-level args in this exact order
    // (a close-chain `or`→`and` mutant merges them, so this full grouping is
    // absent).
    final flat = raw.replaceAll(RegExp(r'\s+'), '');
    expect(
      flat,
      contains(
        "V.fromTrusted(data:[1,2,3],m:{'a':1,'b':2},n:(1,2),s:'x,y{z}[w](q)'",
      ),
      reason: flat,
    );
  });

  test('a string literal containing a bracket/comma is not a group', () async {
    // A `,` or bracket INSIDE a string literal must not affect splitting/depth.
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make4() {
    return $V(a: 'x,y', b: '[z]', c: '(q)', d: 'plain');
  }
}

@ZorphyValue()
class $V implements $U {
  final String a;
  final String b;
  final String c;
  final String d;
  const $V({required this.a, required this.b, required this.c, required this.d});
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains('V.fromTrusted('), reason: flat);
    expect(flat, contains(r"a:'x,y'"), reason: flat);
    expect(flat, contains(r"b:'[z]'"), reason: flat);
    expect(flat, contains(r"c:'(q)'"), reason: flat);
    expect(flat, contains(r"d:'plain'"), reason: flat);
  });

  test(r'named $Variant args are forwarded and marked supplied', () async {
    // L22/L23: a named argument must be forwarded verbatim and recorded as
    // supplied (removing either `.add` drops or re-adds it).
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make5() {
    return $V(message: 'hi', count: 2);
  }
}

@ZorphyValue()
class $V implements $U {
  final String message;
  final int count;
  const $V({required this.message, required this.count});
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains("V.fromTrusted(message:'hi',count:2)"), reason: flat);
  });

  test(r'an omitted defaulted field gets its default filled', () async {
    // L39: a non-nullable field with a constructor default that is omitted must
    // get the default injected via the default-fill add (removing that add
    // drops it).
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make6() {
    return $V(label: 'x');
  }
}

@ZorphyValue()
class $V implements $U {
  final String label;
  final int retries;
  const $V({required this.label, this.retries = 3});
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains("V.fromTrusted(label:'x',retries:3)"), reason: flat);
  });

  test(
    r'omitted nullable-with-default named arg is not defaulted (guard OR)',
    () async {
      // L35/L36: the default-fill guard is an OR (`isNullable || default == null ||
      // supplied`). A NULLABLE field with a default that is omitted by name must be
      // skipped (no default injected) — an AND mutant would wrongly inject it.
      const source =
          _annotationImport +
          r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make7() {
    return $V(label: 'x');
  }
}

@ZorphyValue()
class $V implements $U {
  final String label;
  final String? note;
  const $V({required this.label, this.note = 'none'});
}
''';
      final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
      // Clean skips the omitted nullable-with-default `note` in the make7 call:
      // V.fromTrusted(label:'x') with NO note injected. An AND mutant (L35/L36)
      // would append the default -> V.fromTrusted(label:'x',note:...).
      expect(flat, contains("V.fromTrusted(label:'x')"), reason: flat);
      expect(
        flat,
        isNot(contains("V.fromTrusted(label:'x',note")),
        reason: flat,
      );
    },
  );

  test(
    r'named arg that also has a default is forwarded and supplied',
    () async {
      // L23: a named argument that has a constructor default must still be
      // forwarded and recorded supplied (removing the second `.add` changes the
      // forwarded list / re-adds a default).
      const source =
          _annotationImport +
          r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make8() {
    return $V(label: 'x', retries: 5);
  }
}

@ZorphyValue()
class $V implements $U {
  final String label;
  final int retries;
  const $V({required this.label, this.retries = 3});
}
''';
      final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
      // Supplied named `retries: 5` is forwarded as-is (not replaced by the default 3).
      expect(
        flat,
        contains("V.fromTrusted(label:'x',retries:5)"),
        reason: flat,
      );
    },
  );

  test(r'trailing comma in a $Variant arg list still retargets correctly', () async {
    // L73: the tail-add condition (`pieces.isNotEmpty`) must not invert — a
    // trailing comma (empty tail after a split) must still retarget to a valid
    // fromTrusted (the mutant renders the tail condition inverted).
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.make9() {
    return $V(a: 1, b: 2,);
  }
}

@ZorphyValue()
class $V implements $U {
  final int a;
  final int b;
  const $V({required this.a, required this.b});
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    expect(flat, contains('V.fromTrusted('), reason: flat);
    expect(flat, contains('a:1'), reason: flat);
    expect(flat, contains('b:2'), reason: flat);
  });

  test('each nested positional group splits from the next argument', () async {
    // L64: a close-chain mutation that stops decrementing on `)`, `]` or `}`
    // leaves depth positive, so the comma AFTER that group is no longer a
    // top-level split. Named arguments swallow that silently (the merged
    // piece forwards verbatim), so positional groups are what expose it:
    // every later positional would bind to the wrong field.
    const source =
        _annotationImport +
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $U {
  factory $U.make() = $V;
  factory $U.makePos() {
    return $V([1, 2], (3, 4), {'a': 1}, 5);
  }
}

@ZorphyValue()
class $V implements $U {
  final List<int> list;
  // Record expression `(3, 4)` below; Object? field so #1440's codec guard
  // does not reject the fixture.
  final Object? pair;
  final Map<String, int> map;
  final int tail;
  const $V({
    required this.list,
    required this.pair,
    required this.map,
    required this.tail,
  });
}
''';
    final flat = (await _compose(source)).replaceAll(RegExp(r'\s+'), '');
    expect(
      flat,
      contains("V.fromTrusted(list:[1,2],pair:(3,4),map:{'a':1},tail:5)"),
      reason: flat,
    );
  });
}
