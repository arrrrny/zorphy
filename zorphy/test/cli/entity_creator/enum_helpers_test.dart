import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/zorphy.dart';

void main() {
  group('enum barrel generation (enum_helpers.dart)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('zorphy_enum_helpers_');
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test(
      'the generated enum barrel carries no named library declaration',
      () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
          EnumConfig(name: 'Zebra', values: ['Z'], outputDir: tmp.path),
        );
        expect(result.isSuccess, isTrue, reason: result.error);

        final barrel = await File(p.join(tmp.path, 'enums', 'index.dart'))
            .readAsString();
        // #1767: a re-export barrel must not carry a named library directive;
        // a current analyzer flags it unnecessary_library_name.
        expect(barrel, isNot(contains('library enums;')));
        expect(barrel, isNot(contains(RegExp(r'^library ', multiLine: true))));
        expect(barrel, contains("export 'zebra.dart';"));
        expect(parseString(content: barrel).errors, isEmpty);
      },
    );
  });
}
