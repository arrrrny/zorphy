// Mirrored asserting test for
// lib/src/emission/polymorphic_patch_emitter/member_stage.dart (AGENTS.md
// §3.9): the `PatchValue` carrier cast `apply` writes into `copyWith`.
//
// `valueOrNull` is already `V?`, and a nullable field's `copyWith` parameter
// is the `Object?` sentinel that distinguishes an omitted argument from an
// explicit `null`. A cast to a NULLABLE subtype type therefore cannot narrow
// and only trips `unnecessary_cast` under `--fatal-infos` (arrrrny/zorphy#1236);
// a non-nullable target still narrows `V?` -> `T`.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

const _emitter = PolymorphicPatchEmitter();

NameTypeClassComment _field(String name, String type) =>
    NameTypeClassComment(name, type, '');

/// Collapses formatting whitespace (line wrapping) so the assertion pins the
/// tokens the emitter chooses rather than the shape `dart_style` produces.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  group('copyWith carrier cast (#1236)', () {
    test('a nullable subtype type drops the cast', () {
      final src = _emitter.emitRoot(
        rootName: 'UrlTemplate',
        fields: [_field('createdAt', 'DateTime?')],
        subtypeNames: const ['BarcodeUrlTemplate'],
        subtypeFieldTypes: const {
          'BarcodeUrlTemplate': {'createdAt': 'DateTime?'},
        },
      );

      expect(
        _tokens(src),
        contains(
          'createdAt: this.createdAt.isUnchanged ? target.createdAt '
          ': this.createdAt.valueOrNull,',
        ),
      );
      expect(src, isNot(contains('as DateTime?')));
    });

    test('a non-nullable subtype type keeps the narrowing cast', () {
      final src = _emitter.emitRoot(
        rootName: 'UrlTemplate',
        fields: [_field('id', 'String')],
        subtypeNames: const ['BarcodeUrlTemplate'],
        subtypeFieldTypes: const {
          'BarcodeUrlTemplate': {'id': 'String'},
        },
      );

      expect(
        _tokens(src),
        contains(
          'id: this.id.isUnchanged ? target.id : this.id.valueOrNull as String,',
        ),
      );
    });

    test('a nullable subtype type narrowed by the leaf keeps the cast', () {
      final src = _emitter.emitRoot(
        rootName: 'Animal',
        fields: [_field('pet', 'Animal?')],
        subtypeNames: const ['Dog'],
        subtypeFieldTypes: const {
          'Dog': {'pet': 'Dog?'},
        },
      );

      expect(
        _tokens(src),
        contains(
          'pet: this.pet.isUnchanged ? target.pet '
          ': this.pet.valueOrNull as Dog?,',
        ),
      );
    });
  });
}
