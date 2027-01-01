// Paired test for
// lib/src/emission/boundary_codec_emitter/decode_collections.dart
// (AGENTS.md rule 9) — the element-wise decode helpers for nested collections,
// incl. `_nestedSetDecode`.
//
// Covers #1451: a nested set decodes a NULLABLE enum element by name (not a
// reified `as`), and the set add threads the wire mode into strict dedup.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node() => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'record',
  principalKeyFields: const [],
);

String _emit(List<BoundaryField> fields) => ZorphyEmitter().emitSpecs([
  const BoundaryCodecEmitter().fromWire(_node(), {r'$Record': fields}),
]);

/// Collapses formatting whitespace so assertions pin TOKENS, not line wrapping.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  group('_nestedSetDecode decodes a nullable enum element by name (#1451)', () {
    test('List<Set<ProbeTier?>> decodes the element without a reified as', () {
      final code = _emit(const [
        BoundaryField(
          name: 'sets',
          type: 'List<Set<ProbeTier?>>',
          isEnum: true,
          enumElementTypes: {'ProbeTier'},
          unknownEnumValue: 'ProbeTier.unknown',
        ),
      ]);
      final tokens = _tokens(code);

      // Collection classification uses `enumElementTypes`, so the nested-set
      // path decodes the nullable enum by name, never a reified `as` that
      // would violation on a JSON string, with the null short-circuit, the
      // fallback and the mode threaded in.
      expect(tokens, contains('enumByName<ProbeTier>'));
      expect(tokens, isNot(contains('_boundaryAs<ProbeTier')));
      expect(
        tokens,
        contains('== null ? null : ZorphyPatchWire.enumByName<ProbeTier>('),
      );
      expect(tokens, contains('unknownValue: ProbeTier.unknown'));
      expect(tokens, contains('_boundarySetAdd'));
      expect(tokens, contains('mode == ZorphyWireMode.strict'));
      // The recursion policy guard is present on the generated fromWire.
      expect(tokens, contains('maxDepth = 64'));
    });

    test('List<Set<p.ProbeTier?>> matches its qualified enum fallback', () {
      final code = _emit(const [
        BoundaryField(
          name: 'tiers',
          type: 'List<Set<p.ProbeTier?>>',
          enumElementTypes: {'p.ProbeTier'},
          unknownEnumValue: 'p.ProbeTier.unknown',
        ),
      ]);
      final tokens = _tokens(code);

      expect(tokens, contains('enumByName<p.ProbeTier>'));
      expect(tokens, contains('unknownValue: p.ProbeTier.unknown'));
    });
  });

  group(
    'plain collection element decode routes through the element helper',
    () {
      test('List<ProbeTier> decodes each element via enumByName', () {
        final code = _emit(const [
          BoundaryField(
            name: 'tiers',
            type: 'List<ProbeTier>',
            isEnum: true,
            enumElementTypes: {'ProbeTier'},
          ),
        ]);
        final tokens = _tokens(code);
        expect(tokens, contains('_boundaryList'));
        expect(tokens, contains('enumByName<ProbeTier>'));
        expect(tokens, isNot(contains('_boundaryAs<ProbeTier')));
      });
    },
  );

  group(
    '_elementDecode strips the nullable suffix for enum elements (#1555)',
    () {
      test('List<ProbeTier?> decodes each element by bare enum name', () {
        final code = _emit(const [
          BoundaryField(
            name: 'tiers',
            type: 'List<ProbeTier?>',
            isEnum: true,
            enumElementTypes: {'ProbeTier'},
          ),
        ]);
        final tokens = _tokens(code);

        // The list element decode must use the BARE enum type for the generic
        // argument and the `.values` receiver. `ProbeTier?` is not a valid
        // `enumByName<T extends Enum>` type argument and `ProbeTier?.values`
        // is not a valid receiver, so the emitted code would not compile
        // (issue #1555).
        expect(tokens, contains('enumByName<ProbeTier>(ProbeTier.values'));
        expect(tokens, isNot(contains('ProbeTier?.values')));
        // The null short-circuit is retained: a null element still decodes to
        // null instead of taking the enum path.
        expect(tokens, contains('== null)'));
      });

      test('Map<String, ProbeTier?> decodes values by bare enum name', () {
        final code = _emit(const [
          BoundaryField(
            name: 'labels',
            type: 'Map<String, ProbeTier?>',
            isEnum: true,
            enumElementTypes: {'ProbeTier'},
          ),
        ]);
        final tokens = _tokens(code);

        // Same fix on the map-value element path: bare type, no nullable
        // receiver (issue #1555).
        expect(tokens, contains('enumByName<ProbeTier>(ProbeTier.values'));
        expect(tokens, isNot(contains('ProbeTier?.values')));
        expect(tokens, contains('== null)'));
      });

      test('List<Set<ProbeTier?>> keeps the #1451 set path unaffected', () {
        // Guard: the nested-set element decode must still use its own
        // `enumBare` stripping and not regress into the list/map path.
        final code = _emit(const [
          BoundaryField(
            name: 'sets',
            type: 'List<Set<ProbeTier?>>',
            isEnum: true,
            enumElementTypes: {'ProbeTier'},
            unknownEnumValue: 'ProbeTier.unknown',
          ),
        ]);
        final tokens = _tokens(code);
        expect(tokens, contains('enumByName<ProbeTier>('));
        expect(tokens, isNot(contains('ProbeTier?.values')));
      });
    },
  );

  group(
    'enum elements with a wire codec route through _boundaryEnumFromWire',
    () {
      test('List<ProbeTier> with enumWireTypes decodes via fromWire', () {
        final code = _tokens(
          _emit(const [
            BoundaryField(
              name: 'tiers',
              type: 'List<ProbeTier>',
              isEnum: true,
              enumElementTypes: {'ProbeTier'},
              enumWireTypes: {'ProbeTier'},
              unknownEnumValue: 'ProbeTier.unknown',
            ),
          ]),
        );
        // #1719: an element enum that declares its own wire codec (fromWire +
        // toWire) decodes through `_boundaryEnumFromWire` with the enum's
        // `fromWire` callback, not the name-based `enumByName` path.
        expect(
          code,
          contains('_boundaryEnumFromWire<ProbeTier>(ProbeTier.values'),
        );
        expect(code, contains('(v) => ProbeTier.fromWire(v)'));
        expect(code, contains('unknownValue: ProbeTier.unknown'));
        expect(code, contains('mode: mode'));
        expect(code, isNot(contains('enumByName<ProbeTier>')));
      });

      test('Map<String, ProbeTier> with enumWireTypes decodes values via '
          'fromWire', () {
        final code = _tokens(
          _emit(const [
            BoundaryField(
              name: 'labels',
              type: 'Map<String, ProbeTier>',
              isEnum: true,
              enumElementTypes: {'ProbeTier'},
              enumWireTypes: {'ProbeTier'},
            ),
          ]),
        );
        expect(
          code,
          contains('_boundaryEnumFromWire<ProbeTier>(ProbeTier.values'),
        );
        expect(code, contains('(v) => ProbeTier.fromWire(v)'));
        expect(code, isNot(contains('enumByName<ProbeTier>')));
      });

      test('a plain enum element without enumWireTypes keeps enumByName', () {
        final code = _tokens(
          _emit(const [
            BoundaryField(
              name: 'tiers',
              type: 'List<ProbeTier>',
              isEnum: true,
              enumElementTypes: {'ProbeTier'},
            ),
          ]),
        );
        expect(code, contains('ZorphyPatchWire.enumByName<ProbeTier>('));
        expect(code, isNot(contains('_boundaryEnumFromWire<ProbeTier>')));
      });
    },
  );
}
