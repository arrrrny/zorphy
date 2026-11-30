import 'package:test/test.dart';
import 'package:zorphy/src/archetype.dart';

void main() {
  test('archetypes preserve their public vocabulary and order', () {
    expect(ZorphyArchetype.values, [
      ZorphyArchetype.entity,
      ZorphyArchetype.value,
      ZorphyArchetype.union,
      ZorphyArchetype.state,
      ZorphyArchetype.intent,
    ]);
    expect(ZorphyArchetype.entity.name, 'entity');
    expect(ZorphyArchetype.value.name, 'value');
    expect(ZorphyArchetype.union.name, 'union');
    expect(ZorphyArchetype.state.name, 'state');
    expect(ZorphyArchetype.intent.name, 'intent');
    expect(ZorphyArchetype.entity.index, 0);
    expect(ZorphyArchetype.value.index, 1);
    expect(ZorphyArchetype.union.index, 2);
    expect(ZorphyArchetype.state.index, 3);
    expect(ZorphyArchetype.intent.index, 4);
  });
}
