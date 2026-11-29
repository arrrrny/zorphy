import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/ast/type_ref.dart';
import 'package:zorphy/src/emission/emitter.dart';

String _reference(TypeReference reference) =>
    reference.accept(DartEmitter()).toString();

void main() {
  group('referType (issue #422)', () {
    test('creates a non-nullable simple reference', () {
      final reference = referType('String');

      expect(reference.symbol, 'String');
      expect(reference.types, isEmpty);
      expect(reference.isNullable, isNull);
      expect(_reference(reference), 'String');
    });

    test('stores a simple nullable type verbatim', () {
      final reference = referType('String?');

      expect(reference.symbol, 'String?');
      expect(reference.types, isEmpty);
      expect(reference.isNullable, isNull);
      expect(_reference(reference), 'String?');
    });

    test(
      'removes the outer nullable suffix only for structural inspection',
      () {
        final reference = referType('Map<String, int>?');

        expect(reference.symbol, 'Map<String, int>?');
        expect(reference.types, isEmpty);
        expect(_reference(reference), 'Map<String, int>?');
      },
    );

    test('retains one generic type argument structurally', () {
      final reference = referType('List<String>');

      expect(reference.symbol, 'List');
      expect(reference.types, hasLength(1));
      expect(reference.types.single.symbol, 'String');
      expect(_reference(reference), 'List<String>');
    });

    test('splits top-level generic arguments at commas', () {
      final reference = referType('Map<String, int>');

      expect(reference.symbol, 'Map');
      expect(reference.types.map((type) => type.symbol), ['String', 'int']);
      expect(_reference(reference), 'Map<String,int>');
    });

    test('does not split commas inside nested generic arguments', () {
      final reference = referType('Map<String, List<Map<int, bool>>>');

      expect(reference.symbol, 'Map');
      expect(reference.types, hasLength(2));
      expect(reference.types[0].symbol, 'String');
      final list = reference.types[1] as TypeReference;
      expect(list.symbol, 'List');
      final map = list.types.single as TypeReference;
      expect(map.symbol, 'Map');
      expect(map.types.map((type) => type.symbol), ['int', 'bool']);
      expect(_reference(reference), 'Map<String,List<Map<int,bool>>>');
    });

    test('parses empty and whitespace-sensitive argument boundaries', () {
      final empty = referType('List<>');
      final spaced = referType('Map< String , int >');

      expect(empty.symbol, 'List');
      expect(empty.types, isEmpty);
      expect(spaced.symbol, 'Map');
      expect(spaced.types.map((type) => type.symbol), ['String', 'int']);
      expect(_reference(spaced), 'Map<String,int>');
    });

    test('recursively preserves nullable inner type arguments', () {
      final reference = referType('Map<String?, List<int?>>');

      expect(reference.symbol, 'Map');
      expect(reference.types[0].symbol, 'String?');
      expect((reference.types[0] as TypeReference).types, isEmpty);
      final list = reference.types[1] as TypeReference;
      expect(list.symbol, 'List');
      expect(list.types.single.symbol, 'int?');
      expect(_reference(reference), 'Map<String?,List<int?>>');
    });

    test('helper references route through the same type parser', () {
      expect(_reference(referZorphyClass(r'$Name')), r'$Name');
      expect(_reference(referZorphySealedBase('Name')), r'$Name');
      expect(
        _reference(referSibling('Map<String, int>?')),
        'Map<String, int>?',
      );
    });

    test('withLibrary copies every reference property', () {
      final source = referType('Map<String, int>');
      final linked = withLibrary(source, 'package:types/types.dart');

      expect(linked.symbol, 'Map');
      expect(linked.isNullable, source.isNullable);
      expect(linked.types, orderedEquals(source.types));
      expect(linked.url, 'package:types/types.dart');
      expect(source.url, isNull);
    });

    test('withLibrary preserves a nullable symbol verbatim', () {
      final source = referType('String?');
      final linked = withLibrary(
        TypeReference(
          (builder) => builder
            ..symbol = source.symbol
            ..isNullable = true,
        ),
        'package:types/types.dart',
      );

      expect(linked.symbol, 'String?');
      expect(linked.types, isEmpty);
      expect(linked.isNullable, isTrue);
      expect(linked.url, 'package:types/types.dart');
    });

    test('referConcreteType removes every dollar marker recursively', () {
      final reference = referConcreteType(r'Map<$Outer, List<$Inner?>>$');

      expect(reference.symbol, 'Map');
      expect(reference.types[0].symbol, 'Outer');
      final list = reference.types[1] as TypeReference;
      expect(list.symbol, 'List');
      expect(list.types.single.symbol, 'Inner?');
      expect(_reference(reference), 'Map<Outer,List<Inner?>>');
    });
  });

  group('ZorphyEmitter (issue #422)', () {
    final validLibrary = Library(
      (builder) => builder
        ..directives.add(Directive.import('dart:async'))
        ..body.add(Class((classBuilder) => classBuilder.name = 'Example')),
    );
    final invalidLibrary = Library(
      (builder) => builder.body.add(Code('invalid Dart ???')),
    );

    test('default and shared emitters use the style-guide page width', () {
      expect(ZorphyEmitter.defaultPageWidth, 80);
      expect(ZorphyEmitter().pageWidth, 80);
      expect(ZorphyEmitter.shared.pageWidth, 80);
    });

    test('custom page width drives both the field and formatter', () {
      final library = Library(
        (builder) => builder.body.add(
          Method(
            (method) => method
              ..name = 'longMethod'
              ..returns = refer('void')
              ..lambda = true
              ..body = Code('print("abcdefghijklmnopqrstuvwxyz")'),
          ),
        ),
      );
      final narrow = ZorphyEmitter.withPageWidth(36).emit(library);
      final wide = ZorphyEmitter.withPageWidth(120).emit(library);

      expect(ZorphyEmitter.withPageWidth(36).pageWidth, 36);
      expect(narrow, isNot(equals(wide)));
      expect(narrow, contains('\n'));
    });

    test('emitStrict formats a valid Library exactly once', () {
      final raw = validLibrary.accept(DartEmitter()).toString();
      final expected = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
        pageWidth: 80,
      ).format(raw);

      expect(ZorphyEmitter().emitStrict(validLibrary), expected);
    });

    test('emit returns raw output when non-strict formatting fails', () {
      final raw = invalidLibrary.accept(DartEmitter()).toString();

      expect(ZorphyEmitter().emit(invalidLibrary), raw);
    });

    test('emit rethrows FormatterException in strict mode', () {
      expect(
        () => ZorphyEmitter().emit(invalidLibrary, strict: true),
        throwsA(isA<FormatterException>()),
      );
      expect(
        () => ZorphyEmitter().emitStrict(invalidLibrary),
        throwsA(isA<FormatterException>()),
      );
    });

    test('emitSpecs returns empty output for an empty list', () {
      expect(ZorphyEmitter().emitSpecs(const []), '');
    });

    test('emitSpecs uses a sole Library directly', () {
      final emitter = ZorphyEmitter();

      expect(emitter.emitSpecs([validLibrary]), emitter.emit(validLibrary));
    });

    test('emitSpecs wraps ordinary Specs in one Library', () {
      final output = ZorphyEmitter().emitSpecs([
        Class((builder) => builder.name = 'First'),
        Class((builder) => builder.name = 'Second'),
      ]);

      expect(output, 'class First {}\n\nclass Second {}\n');
    });

    test('emitSpecs wraps a sole ordinary Spec in one Library', () {
      final output = ZorphyEmitter().emitSpecs([
        Class((builder) => builder.name = 'Only'),
      ]);

      expect(output, 'class Only {}\n');
    });

    test(
      'emitSpecs merges Library directives and body with ordinary Specs',
      () {
        final output = ZorphyEmitter().emitSpecs([
          validLibrary,
          Class((builder) => builder.name = 'Extra'),
        ]);

        expect(output, contains("import 'dart:async';"));
        expect(output, contains('class Example {}'));
        expect(output, contains('class Extra {}'));
      },
    );

    test('emitSpecs merges multiple Libraries in list order', () {
      final first = Library(
        (builder) => builder
          ..directives.add(Directive.import('dart:math'))
          ..body.add(Class((classBuilder) => classBuilder.name = 'First')),
      );
      final second = Library(
        (builder) => builder
          ..directives.add(Directive.import('dart:convert'))
          ..body.add(Class((classBuilder) => classBuilder.name = 'Second')),
      );

      final output = ZorphyEmitter().emitSpecs([first, second]);

      expect(
        output.indexOf("import 'dart:math';"),
        lessThan(output.indexOf("import 'dart:convert';")),
      );
      expect(
        output.indexOf('class First {}'),
        lessThan(output.indexOf('class Second {}')),
      );
    });

    test('emitSpecs forwards strict mode for one and many Specs', () {
      expect(
        () => ZorphyEmitter().emitSpecs([invalidLibrary], strict: true),
        throwsA(isA<FormatterException>()),
      );
      expect(
        () => ZorphyEmitter().emitSpecs([
          validLibrary,
          invalidLibrary,
        ], strict: true),
        throwsA(isA<FormatterException>()),
      );
    });
  });
}
