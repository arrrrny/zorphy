import 'package:test/test.dart';
import 'package:zorphy/src/merge/declaration_scanner.dart';

/// Kill-set for the declaration_scanner.dart survivors harvested from the
/// batched merge-tier sweep (specs/440 row 51).
void main() {
  group('Declaration value equality (L43-L53)', () {
    const a = Declaration(kind: 'class', name: 'A', startLine: 0, endLine: 2);
    const aSame = Declaration(
      kind: 'class',
      name: 'A',
      startLine: 0,
      endLine: 2,
    );
    const aKind = Declaration(
      kind: 'enum',
      name: 'A',
      startLine: 0,
      endLine: 2,
    );
    const aName = Declaration(
      kind: 'class',
      name: 'B',
      startLine: 0,
      endLine: 2,
    );
    const aStart = Declaration(
      kind: 'class',
      name: 'A',
      startLine: 1,
      endLine: 2,
    );
    const aEnd = Declaration(
      kind: 'class',
      name: 'A',
      startLine: 0,
      endLine: 3,
    );
    const aUnsafe = Declaration(
      kind: 'class',
      name: 'A',
      startLine: 0,
      endLine: 2,
      unsafeLineReplace: true,
    );

    test('identical declarations are equal and deduplicate in a set', () {
      expect(a, equals(aSame));
      final dedup = <Declaration>{}..addAll(<Declaration>[a, aSame]);
      expect(dedup, hasLength(1));
    });

    test('each differing field breaks equality', () {
      expect(a, isNot(equals(aKind)));
      expect(a, isNot(equals(aName)));
      expect(a, isNot(equals(aStart)));
      expect(a, isNot(equals(aEnd)));
      expect(a, isNot(equals(aUnsafe)));
    });

    test('equality with a non-Declaration is false, not an error', () {
      const Object notADeclaration = 'class A';
      expect(a == notADeclaration, isFalse);
    });

    test('toString carries kind, name and line range', () {
      expect(a.toString(), 'class A (lines 0..2)');
    });
  });

  group('declaration keyword scan (L65-L69, L143-L153)', () {
    test('every kind and modifier prefix is recognized in order', () {
      final source = [
        'abstract class AbstractThing {}',
        'sealed class SealedThing {}',
        'final class FinalThing {}',
        'base class BaseThing {}',
        'interface class InterfaceThing {}',
        'class \$Counter {}',
        'extension Ext on AbstractThing {}',
        'enum Color { red, green }',
        'mixin Loggable {}',
        'typedef Predicate = bool Function(int);',
        'int compute(int a) {',
        '  return a;',
        '}',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls.map((d) => d.name).toList(), [
        'AbstractThing',
        'SealedThing',
        'FinalThing',
        'BaseThing',
        'InterfaceThing',
        r'$Counter',
        'Ext',
        'Color',
        'Loggable',
        'Predicate',
        'compute',
      ]);
      expect(decls.map((d) => d.kind).toList(), [
        'class',
        'class',
        'class',
        'class',
        'class',
        'class',
        'extension',
        'enum',
        'mixin',
        'typedef',
        'function',
      ]);
    });

    test('keyword-led control lines are not functions', () {
      final source = [
        'if (x) {',
        'for (var i = 0; i < 1; i++) {',
        'while (y) {',
        'switch (z) {',
        '} catch (e) {',
      ].join('\n');
      expect(extractDeclarationsFromSource(source), isEmpty);
    });
  });

  group('identifier character classes (L67-L68, L334-L335)', () {
    test('a class name may not start with +', () {
      expect(extractDeclarationsFromSource('class +Foo {}'), isEmpty);
    });

    test('a class name stops at + inside the identifier', () {
      final decls = extractDeclarationsFromSource('class Fo+o {}');
      expect(decls, hasLength(1));
      expect(decls.single.name, 'Fo');
    });
  });

  group('top-level function pattern (L73-L76, L353-L381)', () {
    test('a digit-led return type is not a function', () {
      expect(extractDeclarationsFromSource('42 foo() {}'), isEmpty);
    });

    test('a + led return type is not a function', () {
      expect(extractDeclarationsFromSource('+ foo() {}'), isEmpty);
    });

    test('a + inside the return type is not a function', () {
      expect(extractDeclarationsFromSource('Map+ foo() {}'), isEmpty);
    });

    test('a + led function name is not a function', () {
      expect(extractDeclarationsFromSource('String +foo() {}'), isEmpty);
    });

    test('a + inside the function name is not a function', () {
      expect(extractDeclarationsFromSource('String fo+o() {}'), isEmpty);
    });

    test('an assignment statement is not a function', () {
      final source = [
        'result = compute(1);',
        'x += call(2);',
        '= call(3);',
        'int y = 2;',
      ].join('\n');
      expect(extractDeclarationsFromSource(source), isEmpty);
    });

    test('a bare call is not a function', () {
      expect(extractDeclarationsFromSource('foo(x);'), isEmpty);
    });
  });

  group('arrow bodies and end detection (L271-L312)', () {
    test('an arrow set-literal body ends at the line-initial semicolon', () {
      final source = ['int f() => {1: 2}', ';', 'int g = 2;'].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 2);
    });

    test('a line ending in = does not crash the scan', () {
      final decls = extractDeclarationsFromSource(
        ['int f() =', '    3;'].join('\n'),
      );
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 2);
    });

    test('a >= before the body opens does not fake an arrow', () {
      final source = [
        'int f() >= 0 {',
        '  return 1;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });

    test('a bare = before the body opens does not fake an arrow', () {
      final source = [
        'int f() = 3 {',
        '  return 1;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });

    test('>> is not an arrow', () {
      final source = [
        'int f() a>>b {',
        '  return 1;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });

    test('a parenthesized default value does not fake an arrow', () {
      final source = [
        'void f((x) = y) {',
        '  int z = 1;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.name, 'f');
      expect(decls.single.endLine, 3);
    });

    test('a named-parameter default keeps the real body brace as the end', () {
      final source = [
        'int f({int a = 1}) {',
        '  return a;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });

    test('a brace inside a parameter list is not the body', () {
      final source = [
        'void g({required void cb()?}) {',
        '  body();',
        '}',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });
  });

  group('closing braces inside parens (L295-L297)', () {
    test('a } inside a call keeps its line from ending the declaration', () {
      final source = [
        'void run() {',
        '  xs.forEach(() {',
        "    print('x');",
        '  });',
        '}',
        'int trailing = 1;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.name, 'run');
      expect(decls.single.endLine, 5);
    });
  });

  group('string lexing (L222-L244, L256-L267, L339-L346)', () {
    test('a triple-quoted literal hides its braces and semicolons', () {
      final source = [
        'class A {',
        "  String s = '''",
        "''';",
        '  int t = 1;',
        '}',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 5);
    });

    test('a quote at end of line does not crash the boundary check', () {
      final source = [
        'class A {',
        '  String s = "',
        '  int t = 1;',
        '}',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 5);
    });

    test('four consecutive quotes leave a single-quoted string open', () {
      final source = ["int f() => ''''", ';', 'int g = 2;'].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });

    test('a triple quote closing at end of line is still a close', () {
      final source = ["int f() => '''", "abc''';", 'int g = 2;'].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 2);
    });

    test('an escaped quote does not close a single-quoted string', () {
      final source = ["int f() => 'it\\'s'", ';', 'int g = 2;'].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 2);
    });

    test('a double quote inside a single-quoted string is inert', () {
      final source = [
        'int f() => {',
        '  1: 2',
        '}["a\\""];',
        'int g = 2;',
      ].join('\n');
      final decls = extractDeclarationsFromSource(source);
      expect(decls, hasLength(1));
      expect(decls.single.endLine, 3);
    });
  });

  group('shared-line declarations (L114-L133, L320-L336)', () {
    test('a second plain class on one line is flagged unsafe', () {
      final decls = extractDeclarationsFromSource('class A {} class B {}');
      expect(decls, hasLength(1));
      expect(decls.single.name, 'A');
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('no trailing code means the line is safe to replace', () {
      final decls = extractDeclarationsFromSource('class A {}');
      expect(decls.single.unsafeLineReplace, isFalse);
    });

    test('an extension neighbour is a second declaration', () {
      final decls = extractDeclarationsFromSource(
        'class A {} extension E on A {}',
      );
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('a mixin neighbour is a second declaration', () {
      final decls = extractDeclarationsFromSource('class A {} mixin M {}');
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('an enum neighbour is a second declaration', () {
      final decls = extractDeclarationsFromSource('class A {} enum E { a }');
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('a typedef neighbour is a second declaration', () {
      final decls = extractDeclarationsFromSource(
        'class A {} typedef T = void Function(int);',
      );
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('a modifier-prefixed neighbour is a second declaration', () {
      final decls = extractDeclarationsFromSource(
        'class A {} sealed class B {}',
      );
      expect(decls.single.unsafeLineReplace, isTrue);
    });

    test('a + led neighbour name is not a second declaration', () {
      final decls = extractDeclarationsFromSource('class A {} class +B {}');
      expect(decls.single.unsafeLineReplace, isFalse);
    });

    test('a digit-led neighbour name is not a second declaration', () {
      // `\w` matched the digit in a trailing comment (`// class 1`), so the
      // scanner flagged the line unsafe and the orchestrator reported a
      // phantom conflict. An identifier starts with a letter, `_` or `$`.
      final decls = extractDeclarationsFromSource('class A {} // class 1');
      expect(decls.single.unsafeLineReplace, isFalse);
    });

    test('a dollar-prefixed neighbour name is still a second declaration', () {
      final decls = extractDeclarationsFromSource('class A {} class \$B {}');
      expect(decls.single.unsafeLineReplace, isTrue);
    });
  });

  // The forward-progress guard both declaration sites use. It protects the scan
  // from an end finder that stops advancing (a regression, or the sweep's
  // `startLine + 1` -> `startLine - 1`), but a non-advancing end is unreachable
  // from real input — so an INLINED guard left both of its mutants alive and
  // the runtime sweep counts survivors as failures (CodeRabbit Major on #803).
  // Driving the guard directly is what kills them: the `>` arm is distinguished
  // by an end that equals the start, the fallback `+ 1` by one that precedes it.
  group('forward progress past a declaration (L136, L174)', () {
    test('an advancing end line is the next scan index', () {
      expect(nextScanLine(7, 5), 7);
    });

    test('an end equal to the start still advances one line', () {
      expect(nextScanLine(5, 5), 6);
    });

    test('an end BEFORE the start still advances one line', () {
      expect(nextScanLine(4, 5), 6);
    });
  });

  // The cursor guard `_findDeclarationEnd` runs at the top of every character.
  // Its throwing arm is unreachable from valid input — the branches all advance
  // the cursor — but a dropped increment (`j += 3` -> `j = 3` in the
  // triple-quote branch) lands on it, and without the guard that mutant spins
  // on the same delimiter and the sweep grades a hang instead of a failure. The
  // arms are reached here rather than through the scanner, for the reason the
  // `nextScanLine` group above records.
  group('forward progress inside a line (L246-L249)', () {
    test('a cursor past the previous index is the cursor', () {
      expect(requireForwardScan(3, 9), 9);
    });

    test('a repeated index is a state error, not a re-scan', () {
      expect(() => requireForwardScan(4, 4), throwsStateError);
    });

    test('a cursor BEHIND the previous index is a state error too', () {
      expect(() => requireForwardScan(9, 3), throwsStateError);
    });
  });

  group('a declaration end that never went negative (L350-L361)', () {
    test('a body line that closes the brace ends the declaration', () {
      final decls = extractDeclarationsFromSource('class A {\n  int x = 1;\n}');
      expect(decls.single.endLine, 3);
    });

    test('a typedef ends at its own semicolon, not at the file end', () {
      final decls = extractDeclarationsFromSource(
        'typedef T = void Function(int);\nclass A {}',
      );
      expect(decls.first.kind, 'typedef');
      expect(decls.first.endLine, 1);
    });

    test('an extra closing brace does not shift the next declaration', () {
      // A stray `}` would drive a signed depth below zero; the scan reports the
      // first line after the body regardless, so the second declaration still
      // starts where it really starts.
      final decls = extractDeclarationsFromSource(
        'class A {\n}\n}\nclass B {}',
      );
      expect(decls.map((d) => d.name), ['A', 'B']);
      expect(decls.last.startLine, 3);
    });
  });

  // The forward-progress guard both declaration sites use. It protects the scan
  // from an end finder that stops advancing (a regression, or the sweep's
  // `startLine + 1` -> `startLine - 1`), but a non-advancing end is unreachable
  // from real input — so an INLINED guard left both of its mutants alive and
  // the runtime sweep counts survivors as failures (CodeRabbit Major on #803).
  // Driving the guard directly is what kills them: the `>` arm is distinguished
  // by an end that equals the start, the fallback `+ 1` by one that precedes it.
  group('forward progress past a declaration (L136, L174)', () {
    test('an advancing end line is the next scan index', () {
      expect(nextScanLine(7, 5), 7);
    });

    test('an end equal to the start still advances one line', () {
      expect(nextScanLine(5, 5), 6);
    });

    test('an end BEFORE the start still advances one line', () {
      expect(nextScanLine(4, 5), 6);
    });
  });

  // The cursor guard `_findDeclarationEnd` runs at the top of every character.
  // Its throwing arm is unreachable from valid input — the branches all advance
  // the cursor — but a dropped increment (`j += 3` -> `j = 3` in the
  // triple-quote branch) lands on it, and without the guard that mutant spins
  // on the same delimiter and the sweep grades a hang instead of a failure. The
  // arms are reached here rather than through the scanner, for the reason the
  // `nextScanLine` group above records.
  group('forward progress inside a line (L246-L249)', () {
    test('a cursor past the previous index is the cursor', () {
      expect(requireForwardScan(3, 9), 9);
    });

    test('a repeated index is a state error, not a re-scan', () {
      expect(() => requireForwardScan(4, 4), throwsStateError);
    });

    test('a cursor BEHIND the previous index is a state error too', () {
      expect(() => requireForwardScan(9, 3), throwsStateError);
    });
  });

  group('a declaration end that never went negative (L350-L361)', () {
    test('a body line that closes the brace ends the declaration', () {
      final decls = extractDeclarationsFromSource('class A {\n  int x = 1;\n}');
      expect(decls.single.endLine, 3);
    });

    test('a typedef ends at its own semicolon, not at the file end', () {
      final decls = extractDeclarationsFromSource(
        'typedef T = void Function(int);\nclass A {}',
      );
      expect(decls.first.kind, 'typedef');
      expect(decls.first.endLine, 1);
    });

    test('an extra closing brace does not shift the next declaration', () {
      // A stray `}` would drive a signed depth below zero; the scan reports the
      // first line after the body regardless, so the second declaration still
      // starts where it really starts.
      final decls = extractDeclarationsFromSource(
        'class A {\n}\n}\nclass B {}',
      );
      expect(decls.map((d) => d.name), ['A', 'B']);
      expect(decls.last.startLine, 3);
    });
  });

  // The forward-progress guard both declaration sites use. It protects the scan
  // from an end finder that stops advancing (a regression, or the sweep's
  // `startLine + 1` -> `startLine - 1`), but a non-advancing end is unreachable
  // from real input — so an INLINED guard left both of its mutants alive and
  // the runtime sweep counts survivors as failures (CodeRabbit Major on #803).
  // Driving the guard directly is what kills them: the `>` arm is distinguished
  // by an end that equals the start, the fallback `+ 1` by one that precedes it.
  group('forward progress past a declaration (L136, L174)', () {
    test('an advancing end line is the next scan index', () {
      expect(nextScanLine(7, 5), 7);
    });

    test('an end equal to the start still advances one line', () {
      expect(nextScanLine(5, 5), 6);
    });

    test('an end BEFORE the start still advances one line', () {
      expect(nextScanLine(4, 5), 6);
    });
  });

  // The cursor guard `_findDeclarationEnd` runs at the top of every character.
  // Its throwing arm is unreachable from valid input — the branches all advance
  // the cursor — but a dropped increment (`j += 3` -> `j = 3` in the
  // triple-quote branch) lands on it, and without the guard that mutant spins
  // on the same delimiter and the sweep grades a hang instead of a failure. The
  // arms are reached here rather than through the scanner, for the reason the
  // `nextScanLine` group above records.
  group('forward progress inside a line (L246-L249)', () {
    test('a cursor past the previous index is the cursor', () {
      expect(requireForwardScan(3, 9), 9);
    });

    test('a repeated index is a state error, not a re-scan', () {
      expect(() => requireForwardScan(4, 4), throwsStateError);
    });

    test('a cursor BEHIND the previous index is a state error too', () {
      expect(() => requireForwardScan(9, 3), throwsStateError);
    });
  });

  group('a declaration end that never went negative (L350-L361)', () {
    test('a body line that closes the brace ends the declaration', () {
      final decls = extractDeclarationsFromSource('class A {\n  int x = 1;\n}');
      expect(decls.single.endLine, 3);
    });

    test('a typedef ends at its own semicolon, not at the file end', () {
      final decls = extractDeclarationsFromSource(
        'typedef T = void Function(int);\nclass A {}',
      );
      expect(decls.first.kind, 'typedef');
      expect(decls.first.endLine, 1);
    });

    test('an extra closing brace does not shift the next declaration', () {
      // A stray `}` would drive a signed depth below zero; the scan reports the
      // first line after the body regardless, so the second declaration still
      // starts where it really starts.
      final decls = extractDeclarationsFromSource(
        'class A {\n}\n}\nclass B {}',
      );
      expect(decls.map((d) => d.name), ['A', 'B']);
      expect(decls.last.startLine, 3);
    });
  });

  // The forward-progress guard both declaration sites use. It protects the scan
  // from an end finder that stops advancing (a regression, or the sweep's
  // `startLine + 1` -> `startLine - 1`), but a non-advancing end is unreachable
  // from real input — so an INLINED guard left both of its mutants alive and
  // the runtime sweep counts survivors as failures (CodeRabbit Major on #803).
  // Driving the guard directly is what kills them: the `>` arm is distinguished
  // by an end that equals the start, the fallback `+ 1` by one that precedes it.
  group('forward progress past a declaration (L136, L174)', () {
    test('an advancing end line is the next scan index', () {
      expect(nextScanLine(7, 5), 7);
    });

    test('an end equal to the start still advances one line', () {
      expect(nextScanLine(5, 5), 6);
    });

    test('an end BEFORE the start still advances one line', () {
      expect(nextScanLine(4, 5), 6);
    });
  });

  // The cursor guard `_findDeclarationEnd` runs at the top of every character.
  // Its throwing arm is unreachable from valid input — the branches all advance
  // the cursor — but a dropped increment (`j += 3` -> `j = 3` in the
  // triple-quote branch) lands on it, and without the guard that mutant spins
  // on the same delimiter and the sweep grades a hang instead of a failure. The
  // arms are reached here rather than through the scanner, for the reason the
  // `nextScanLine` group above records.
  group('forward progress inside a line (L246-L249)', () {
    test('a cursor past the previous index is the cursor', () {
      expect(requireForwardScan(3, 9), 9);
    });

    test('a repeated index is a state error, not a re-scan', () {
      expect(() => requireForwardScan(4, 4), throwsStateError);
    });

    test('a cursor BEHIND the previous index is a state error too', () {
      expect(() => requireForwardScan(9, 3), throwsStateError);
    });
  });

  group('a declaration end that never went negative (L350-L361)', () {
    test('a body line that closes the brace ends the declaration', () {
      final decls = extractDeclarationsFromSource('class A {\n  int x = 1;\n}');
      expect(decls.single.endLine, 3);
    });

    test('a typedef ends at its own semicolon, not at the file end', () {
      final decls = extractDeclarationsFromSource(
        'typedef T = void Function(int);\nclass A {}',
      );
      expect(decls.first.kind, 'typedef');
      expect(decls.first.endLine, 1);
    });

    test('an extra closing brace does not shift the next declaration', () {
      // A stray `}` would drive a signed depth below zero; the scan reports the
      // first line after the body regardless, so the second declaration still
      // starts where it really starts.
      final decls = extractDeclarationsFromSource(
        'class A {\n}\n}\nclass B {}',
      );
      expect(decls.map((d) => d.name), ['A', 'B']);
      expect(decls.last.startLine, 3);
    });
  });
}
