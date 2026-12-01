import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/declared_type_text.dart';

Future<void> _withLibrary(
  String source,
  Future<void> Function(LibraryElement library) body,
) async {
  final root = Directory('test/.declared_type_text_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  final path = '${fixture.path}/types.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  try {
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    await body(resolved.element);
  } finally {
    await collection.dispose();
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  }
}

void main() {
  test('valid types use the analyzer display string', () async {
    await _withLibrary(
      '''
class Valid {
  final List<int> values;
  int get count => values.length;
  Valid(this.values);
}
''',
      (library) async {
        final type = library.classes.singleWhere((c) => c.name == 'Valid');
        final field = type.fields
            .singleWhere((f) => f.name == 'values')
            .firstFragment;
        final getter = type.getters
            .singleWhere((g) => g.name == 'count')
            .firstFragment;
        final constructor = type.constructors.first.firstFragment;
        final parameter = constructor.formalParameters.single;

        expect(declaredTypeText(field.element.type, field), 'List<int>');
        expect(declaredTypeText(getter.element.returnType, getter), 'int');
        expect(
          declaredTypeText(parameter.element.type, parameter),
          'List<int>',
        );
      },
    );
  });

  test(
    'nested invalid type arguments recover the declared source text',
    () async {
      await _withLibrary(
        '''
class NestedInvalid {
  final List<Missing> values;
}
''',
        (library) async {
          final type = library.classes.singleWhere(
            (c) => c.name == 'NestedInvalid',
          );
          final field = type.fields
              .singleWhere((f) => f.name == 'values')
              .firstFragment;

          expect(field.element.type, isA<InterfaceType>());
          expect(declaredTypeText(field.element.type, field), 'List<Missing>');
        },
      );
    },
  );

  test('source recovery covers class and constructor declarations', () async {
    await _withLibrary(
      '''
class ClassInvalid {
  final Missing field = throw UnimplementedError();
  Missing get getter => throw UnimplementedError();
  ClassInvalid(Missing parameter);
}
''',
      (library) async {
        final type = library.classes.singleWhere(
          (c) => c.name == 'ClassInvalid',
        );
        final field = type.fields
            .singleWhere((f) => f.name == 'field')
            .firstFragment;
        final getter = type.getters
            .singleWhere((g) => g.name == 'getter')
            .firstFragment;
        final constructor = type.constructors.first.firstFragment;
        final parameter = constructor.formalParameters.single;

        expect(declaredTypeText(field.element.type, field), 'Missing');
        expect(declaredTypeText(getter.element.returnType, getter), 'Missing');
        expect(declaredTypeText(parameter.element.type, parameter), 'Missing');
      },
    );
  });

  test(
    'source recovery covers mixin, extension, and enum declarations',
    () async {
      await _withLibrary(
        '''
mixin MixinInvalid {
  final Missing mixField = throw UnimplementedError();
  Missing get mixGetter => throw UnimplementedError();
}
extension ExtensionInvalid on Object {
  Missing get extensionGetter => throw UnimplementedError();
}
enum EnumInvalid {
  red;
  final Missing enumField = throw UnimplementedError();
  Missing get enumGetter => throw UnimplementedError();
}
''',
        (library) async {
          final mixin = library.mixins.singleWhere(
            (m) => m.name == 'MixinInvalid',
          );
          final mixField = mixin.fields
              .singleWhere((f) => f.name == 'mixField')
              .firstFragment;
          final mixGetter = mixin.getters
              .singleWhere((g) => g.name == 'mixGetter')
              .firstFragment;
          final extension = library.extensions.singleWhere(
            (e) => e.name == 'ExtensionInvalid',
          );
          final extensionGetter = extension.getters
              .singleWhere((g) => g.name == 'extensionGetter')
              .firstFragment;
          final enumeration = library.enums.singleWhere(
            (e) => e.name == 'EnumInvalid',
          );
          final enumField = enumeration.fields
              .singleWhere((f) => f.name == 'enumField')
              .firstFragment;
          final enumGetter = enumeration.getters
              .singleWhere((g) => g.name == 'enumGetter')
              .firstFragment;

          expect(declaredTypeText(mixField.element.type, mixField), 'Missing');
          expect(
            declaredTypeText(mixGetter.element.returnType, mixGetter),
            'Missing',
          );
          expect(
            declaredTypeText(
              extensionGetter.element.returnType,
              extensionGetter,
            ),
            'Missing',
          );
          expect(
            declaredTypeText(enumField.element.type, enumField),
            'Missing',
          );
          expect(
            declaredTypeText(enumGetter.element.returnType, enumGetter),
            'Missing',
          );
        },
      );
    },
  );

  test('abstract getter declarations recover their return type', () async {
    await _withLibrary(
      '''
abstract class AbstractGetterInvalid {
  Missing get value;
}
''',
      (library) async {
        final type = library.classes.singleWhere(
          (c) => c.name == 'AbstractGetterInvalid',
        );
        final getter = type.getters
            .singleWhere((g) => g.name == 'value')
            .firstFragment;

        expect(declaredTypeText(getter.element.returnType, getter), 'Missing');
      },
    );
  });

  test(
    'a fragment without a library falls back to the analyzer display string',
    () async {
      await _withLibrary(
        '''
class InvalidWithoutLibrary {
  final Missing field;
}
''',
        (library) async {
          final type = library.classes.singleWhere(
            (c) => c.name == 'InvalidWithoutLibrary',
          );
          final field = type.fields
              .singleWhere((f) => f.name == 'field')
              .firstFragment;

          expect(
            declaredTypeText(field.element.type, _FragmentWithoutLibrary()),
            field.element.type.getDisplayString(),
          );
        },
      );
    },
  );
}

class _FragmentWithoutLibrary implements Fragment {
  @override
  LibraryFragment? get libraryFragment => null;

  @override
  int get offset => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
