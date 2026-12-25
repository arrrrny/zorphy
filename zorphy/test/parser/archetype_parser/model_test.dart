// Paired test for lib/src/parser/archetype_parser/model.dart: the parser's
// static data model — the archetype table and the declaration IR — moved out
// of the root library into a colocated part. These assertions pin the model's
// own logic (archetype order/kinds and the principalKey lowering) so the part
// stays covered after the split.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';

void main() {
  group('ZorphyArchetype', () {
    test('all lists the five archetypes in detection order', () {
      expect(ZorphyArchetype.all, hasLength(5));
      expect(identical(ZorphyArchetype.all[0], ZorphyArchetype.entity), isTrue);
      expect(identical(ZorphyArchetype.all[1], ZorphyArchetype.state), isTrue);
      expect(identical(ZorphyArchetype.all[2], ZorphyArchetype.intent), isTrue);
      expect(identical(ZorphyArchetype.all[3], ZorphyArchetype.value), isTrue);
      expect(identical(ZorphyArchetype.all[4], ZorphyArchetype.union), isTrue);
    });

    test('union and value share the value kind; the other three differ', () {
      expect(ZorphyArchetype.union.kind, ZorphyArchetype.value.kind);
      expect(ZorphyArchetype.all.map((a) => a.kind).toSet(), hasLength(4));
      expect({
        ZorphyArchetype.entity.kind,
        ZorphyArchetype.state.kind,
        ZorphyArchetype.intent.kind,
      }, hasLength(3));
    });
  });

  group('ArchetypeDeclaration.principalKey', () {
    ArchetypeDeclaration declaration(List<String> fields) =>
        ArchetypeDeclaration(
          archetype: ZorphyArchetype.entity,
          principalKeyFields: fields,
          isUnion: false,
          discriminator: 'kind',
          replaySafe: null,
          explicitSubTypes: const [],
        );

    test('a single key lowers to its scalar form', () {
      expect(declaration(['id']).principalKey, 'id');
    });

    test('a composite key stays in the list and has no scalar form', () {
      final decl = declaration(['sellerId', 'sku']);
      expect(decl.principalKey, isNull);
      expect(decl.principalKeyFields, ['sellerId', 'sku']);
    });

    test('no key has no scalar form', () {
      expect(declaration(const []).principalKey, isNull);
    });
  });

  group('ZorphyMemberBody', () {
    test('carries the source and whether it was an expression body', () {
      const body = ZorphyMemberBody('return x;', false);
      expect(body.source, 'return x;');
      expect(body.isLambda, isFalse);
      const lambda = ZorphyMemberBody('x => x', true);
      expect(lambda.source, 'x => x');
      expect(lambda.isLambda, isTrue);
    });
  });
}
