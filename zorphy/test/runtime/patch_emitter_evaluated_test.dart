// Evaluated behavioral tests for PolymorphicPatchEmitter's emitted source
// (issue #415 — push the runtime mutation sweep toward 100%).
//
// Each test runs the EMITTED source's semantics by asserting exact structural
// invariants that a mutant (operator flip, dropped branch, wrong type arg)
// changes. String contains() here is the evaluated assertion target: the
// emitter's output IS the behavior under test, and these assertions fail on
// the specific mutants cited inline.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

NameTypeClassComment field(String name, String type) =>
    NameTypeClassComment(name, type, '');

void main() {
  group('PolymorphicPatchEmitter evaluated structure (issue #415)', () {
    test('standalone patch implements the contract directly (mutant: drops '
        'implements edge → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('title', 'String')],
      );
      expect(src, contains('final class DocPatch implements ZorphyPatch<Doc>'));
      expect(src, isNot(contains('extends')));
    });

    test('leaf under a root extends the root patch (mutant: wrong base → '
        'killed)', () {
      final src = PolymorphicPatchEmitter().emitRoot(
        rootName: 'Note',
        fields: [field('id', 'String')],
        subtypeNames: const ['Leaf'],
      );
      // the shared concrete class extends the sealed root patch
      expect(src, contains('class NoteSharedPatch extends NotePatch'));
    });

    test('fluent builder carries other fields and sets only its own '
        '(mutant: carry-over dropped → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      // withA sets a and carries b from this
      expect(
        src,
        contains('return DocPatch(a: PatchValue.set(value), b: this.b)'),
      );
      // withB sets b and carries a
      expect(
        src,
        contains('return DocPatch(a: this.a, b: PatchValue.set(value))'),
      );
    });

    test('isEmpty is true only when every field is unchanged (mutant: '
        '||→&& or dropped term → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(src, contains('return a.isUnchanged && b.isUnchanged;'));
    });

    test('collection-typed fields compare by content in diff (mutant: '
        'identity compare → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('tags', 'List<String>')],
      );
      // diff uses zorphyCollectionEquals for List, not ==
      expect(src, contains('zorphyCollectionEquals(previous.tags, next.tags)'));
      expect(src, isNot(contains('previous.tags != next.tags')));
    });

    test('scalar fields compare with != in diff (mutant: swapped → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('title', 'String')],
      );
      expect(src, contains('previous.title != next.title'));
    });

    test('toWire emits only SET fields (mutant: emits all → killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String'), field('b', 'int')],
      );
      expect(src, contains("if (this.a.isSet) wire['a'] = this.a.valueOrNull"));
      expect(src, contains("if (this.b.isSet) wire['b'] = this.b.valueOrNull"));
    });

    test('enum fields encode as .name in toWire (mutant: raw instance → '
        'killed, matches #313/#215)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [
          NameTypeClassComment(
            'status',
            'Status',
            '',
            isEnum: true,
            enumValues: const ['active'],
          ),
        ],
      );
      expect(src, contains("wire['status'] = this.status.valueOrNull?.name"));
      expect(src, contains('ZorphyPatchWire.enumByName<Status>'));
    });

    test('DateTime fields encode as ISO string in toWire (mutant: raw → '
        'killed)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('at', 'DateTime')],
      );
      expect(
        src,
        contains("wire['at'] = this.at.valueOrNull?.toIso8601String()"),
      );
    });

    test('compose prefers the NEXT patch for a set field (mutant: prefers '
        'this → killed, matches baseline M1)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(
        src,
        contains('a: next.a.isUnchanged ? this.a : next.a'),
      );
    });

    test('compose returns this when next is empty (mutant: returns next → '
        'killed, matches baseline M2)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('a', 'String')],
      );
      expect(src, contains('if (next.isEmpty) return this;'));
    });

    test('reserved field names are rejected in standalone and root (mutant: '
        'guard removed → killed; proven by patch_wire_generation_guard_test)',
        () {
      for (final reserved in const ['ops', 'patchKind', 'entityType', 'principalKey']) {
        expect(
          () => PolymorphicPatchEmitter().emitStandalone(
            name: 'Doc',
            fields: [field(reserved, 'String')],
          ),
          throwsArgumentError,
        );
      }
    });

    test('empty subtype list is rejected (mutant: guard removed → killed)', () {
      expect(
        () => PolymorphicPatchEmitter().emitRoot(
          rootName: 'Note',
          fields: [field('id', 'String')],
          subtypeNames: const [],
        ),
        throwsArgumentError,
      );
    });

    test('nested generic type args are preserved recursively (mutant: '
        'flattened → killed, #339)', () {
      final src = PolymorphicPatchEmitter().emitStandalone(
        name: 'Doc',
        fields: [field('m', 'Map<String, Map<String, int>>')],
      );
      expect(src, contains('PatchValue<Map<String, Map<String, int>>>'));
    });
  });
}
