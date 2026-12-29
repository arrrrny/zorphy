// Paired tests for lib/src/json_to_entity/from_json_pipeline.dart (#1457).
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/json_to_entity/from_json_pipeline.dart';

void main() {
  late Directory tmp;

  setUp(
    () async => tmp = await Directory.systemTemp.createTemp('zorphy_pipe_'),
  );
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test(
    'generates the root and its nested entities and returns the root path',
    () async {
      final result = await FromJsonPipeline.generate(
        sample: {
          'id': 1,
          'address': {'city': 'Izmir'},
          'items': [
            {'sku': 'A1'},
          ],
          'note': null,
        },
        name: 'Order',
        outputDir: tmp.path,
        prefixNested: true,
        generateFilter: false,
        dryRun: false,
      );
      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.className, 'Order');
      expect(File('${tmp.path}/order/order.dart').existsSync(), isTrue);
      // Nested entities are generated before the root and on disk.
      expect(
        File('${tmp.path}/order_address/order_address.dart').existsSync(),
        isTrue,
      );
      expect(
        File('${tmp.path}/order_item/order_item.dart').existsSync(),
        isTrue,
      );
      final root = File('${tmp.path}/order/order.dart').readAsStringSync();
      expect(root, contains('Object? get note;'));
      expect(root, contains('@ZorphyEntity(principalKey: #id)'));
      // #1455: nested objects are values without a phantom principal key.
      final address = File('${tmp.path}/order_address/order_address.dart')
          .readAsStringSync();
      expect(address, contains('@ZorphyValue()'));
      expect(address, isNot(contains('principalKey')));
      expect(address, isNot(contains('String get id')));
      final item = File('${tmp.path}/order_item/order_item.dart')
          .readAsStringSync();
      expect(item, contains('@ZorphyValue()'));
      expect(item, isNot(contains('String get id')));
    },
  );

  test('a non-object root is a typed failure, not a throw', () async {
    final result = await FromJsonPipeline.generate(
      sample: [1, 2, 3],
      name: 'Bad',
      outputDir: tmp.path,
      prefixNested: true,
      generateFilter: false,
      dryRun: false,
    );
    expect(result.isSuccess, isFalse);
    expect(result.error, contains('object'));
  });

  test('a nested scaffold failure aborts before the root is written', () async {
    // Block the nested directory so its creation fails; the root must not
    // be emitted (the #1389 no-dangling-root rule).
    File('${tmp.path}/order_address').writeAsStringSync('');
    final result = await FromJsonPipeline.generate(
      sample: {
        'id': 1,
        'address': {'city': 'Izmir'},
      },
      name: 'Order',
      outputDir: tmp.path,
      prefixNested: true,
      generateFilter: false,
      dryRun: false,
    );
    expect(result.isSuccess, isFalse);
    expect(File('${tmp.path}/order/order.dart').existsSync(), isFalse);
  });
}
