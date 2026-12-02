import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';
import 'package:zorphy/src/cli/services/field_normalizer.dart';

void main() {
  late Directory tmp;
  late FieldNormalizer normalizer;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_fn_');
    normalizer = FieldNormalizer(baseOutputDir: tmp.path);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  void writeEntity(String name, String content) {
    final snake = name.toLowerCase();
    final dir = Directory(p.join(tmp.path, snake));
    dir.createSync(recursive: true);
    File(p.join(dir.path, '$snake.dart')).writeAsStringSync(content);
  }

  group('normalize', () {
    test('external !Type is stripped of ! and kept as-is', () {
      expect(normalizer.normalize('!WebUri'), 'WebUri');
    });

    test('already-\$-prefixed type is returned unchanged', () {
      expect(normalizer.normalize(r'$User'), r'$User');
    });

    test('primitive type is returned unchanged', () {
      expect(normalizer.normalize('String'), 'String');
      expect(normalizer.normalize('int?'), 'int?');
    });

    test('primitive container with generics normalises the inner', () {
<<<<<<< HEAD
      expect(normalizer.normalize('List<User>'), r'List<$User>');
=======
      expect(
        normalizer.normalize('List<User>'),
        r'List<$User>',
      );
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
    });

    test('primitive container without generics is unchanged', () {
      expect(normalizer.normalize('List'), 'List');
    });

    test('enum type is returned unchanged', () {
      final enumsDir = Directory(p.join(tmp.path, 'enums'));
      enumsDir.createSync(recursive: true);
      File(p.join(enumsDir.path, 'role.dart')).writeAsStringSync('');
      expect(normalizer.normalize('Role'), 'Role');
    });

    test('unknown entity gets \$ prefix (forward reference)', () {
      expect(normalizer.normalize('User'), r'$User');
    });

    test('nullable unknown entity preserves the ?', () {
      expect(normalizer.normalize('User?'), r'$User?');
    });

    test('\$\$-prefixed abstract entity gets \$\$ prefix', () {
      writeEntity('base', 'abstract class \$\$Base {}');
      expect(normalizer.normalize('Base'), r'$$Base');
    });

    test('\$-prefixed abstract entity gets \$ prefix', () {
      writeEntity('base', 'abstract class \$Base {}');
      expect(normalizer.normalize('Base'), r'$Base');
    });

    test('plain hand-written class gets no prefix', () {
      writeEntity('plain', 'class Plain {}');
      expect(normalizer.normalize('Plain'), 'Plain');
    });

    test('comment mentioning abstract class does not false-match', () {
<<<<<<< HEAD
      writeEntity(
        'plain',
        '/// NO abstract class \$Plain here.\nclass Plain {}',
      );
=======
      writeEntity('plain', '/// NO abstract class \$Plain here.\nclass Plain {}');
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
      expect(normalizer.normalize('Plain'), 'Plain');
    });

    test('block comment mentioning abstract class does not false-match', () {
<<<<<<< HEAD
      writeEntity('plain', '/* abstract class \$\$Plain */\nclass Plain {}');
=======
      writeEntity(
        'plain',
        '/* abstract class \$\$Plain */\nclass Plain {}',
      );
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
      expect(normalizer.normalize('Plain'), 'Plain');
    });

    test('generic with multiple parts normalises each', () {
<<<<<<< HEAD
      expect(normalizer.normalize('Map<String, User>'), r'Map<String, $User>');
=======
      expect(
        normalizer.normalize('Map<String, User>'),
        r'Map<String, $User>',
      );
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
    });
  });

  group('normalizeField', () {
    test('external field is returned unchanged', () {
<<<<<<< HEAD
      final f = FieldDefinition(name: 'uri', type: 'WebUri', isExternal: true);
=======
      final f = FieldDefinition(
        name: 'uri',
        type: 'WebUri',
        isExternal: true,
      );
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
      expect(normalizer.normalizeField(f), same(f));
    });

    test('non-external field is normalised and ? stripped', () {
      final f = FieldDefinition(name: 'owner', type: 'User?');
      final r = normalizer.normalizeField(f);
      expect(r.type, r'$User');
    });
  });
<<<<<<< HEAD
}
=======
}
>>>>>>> 49f3baa (test(mutation): row 65 — gate cli/services/field_normalizer.dart at 0 survivors (specs/440))
