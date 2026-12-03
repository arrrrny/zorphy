// Mutation-scope row 29 (specs/440): pins the closed reserved preset set in
// `zorphy_annotation/lib/src/archetypes.dart` so the `builtin.list.clear`
// mutant of `ZorphyMockPresets.all` is killed by `test/runtime` alone.
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyMockPresets', () {
    test(
      'all is exactly the four reserved preset names in declaration order',
      () {
        expect(ZorphyMockPresets.all, ['email', 'uuid', 'price', 'url']);
      },
    );

    test('every reserved name round-trips through the list', () {
      expect({
        ZorphyMockPresets.email,
        ZorphyMockPresets.uuid,
        ZorphyMockPresets.price,
        ZorphyMockPresets.url,
      }, ZorphyMockPresets.all.toSet());
      expect(ZorphyMockPresets.all.toSet(), hasLength(4));
    });
  });
}
