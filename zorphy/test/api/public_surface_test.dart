// Public-surface regressions for arrrrny/zorphy#1113.
//
// `package:zorphy/json_to_entity.dart` used to declare its own `EntityResult`,
// the same name the CLI barrel exports from `entity_config.dart`. A consumer
// importing both libraries got an ambiguous name for two unrelated types. The
// JSON converter's type is now `JsonEntityResult`, so both are nameable at
// once.
import 'package:test/test.dart';
import 'package:zorphy/json_to_entity.dart' as json;
import 'package:zorphy/zorphy.dart';

void main() {
  test('the JSON converter result no longer collides with the CLI result', () {
    final parsed = json.JsonEntityResult('Product', const [], const []);
    expect(parsed.name, 'Product');
    expect(parsed.nested, isEmpty);

    // The unprefixed `EntityResult` is the CLI's, from the zorphy barrel.
    const created = EntityResult(
      className: 'Product',
      filePath: 'product.dart',
      content: 'class Product {}',
    );
    expect(created.isSuccess, isTrue);
  });
}
