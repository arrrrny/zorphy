import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';

import '../utils/string_utils.dart';
import 'sample_value_ast_builder.dart';
import 'zorphy_contract_spec.dart';

part 'contract_test_ast_emitter/library_builder.dart';
part 'contract_test_ast_emitter/union_group.dart';
part 'contract_test_ast_emitter/variant_group.dart';
part 'contract_test_ast_emitter/descriptor_rows.dart';
part 'contract_test_ast_emitter/boundary_rows.dart';
part 'contract_test_ast_emitter/ast_helpers.dart';

/// Emits a `*_zorphy_contract_test.dart` as pure `code_builder` AST.
///
/// The emitted test is what makes a generated part's mutants observable without
/// hand-writing an assertion per record in every consumer:
///
///  * `BoundaryOk` round-trip, `==`, `hashCode`, `toString`, `fromTrusted`;
///  * per-field `BoundaryErr` with the exact `FieldViolation.path`, because the
///    generated boundary is a result — it never throws;
///  * per-field `==` / `hashCode` sensitivity through `copyWith`, and
///    `copyWith(field: null)` clearing only where the part proves it;
///  * every declared `resolvePath` pointer, because `builtin.arith.div`
///    rewrites the `/` in a pointer key to `\*` and the field silently stops
///    resolving.
final class ContractTestAstEmitter {
  final SampleValueAstBuilder _samples;
  final DartFormatter _formatter;

  ContractTestAstEmitter({
    SampleValueAstBuilder samples = const SampleValueAstBuilder(),
    DartFormatter? formatter,
  }) : _samples = samples,
       _formatter =
           formatter ??
           DartFormatter(languageVersion: DartFormatter.latestLanguageVersion);

  String emit(ZorphyContractSpec spec) => emitAll(<ZorphyContractSpec>[spec]);

  /// One `*_zorphy_contract_test.dart` for every archetype declared in a single
  /// library: a shared `void main()` with one `group` per archetype and one
  /// deduplicated import per referenced library.
  String emitAll(List<ZorphyContractSpec> specs) {
    final raw = buildMergedLibrary(specs)
        .accept(
          DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
        )
        .toString();
    return _formatter.format(raw);
  }

  /// A suite for a library that declares archetypes this emitter cannot
  /// describe (generic archetypes), so the emitted file still compiles and the
  /// consumer's inventory check keeps its 1:1 pairing.
  String emitUnsupported(String libraryUri, List<String> archetypeNames) {
    final raw =
        Library(
              (b) => b
                ..comments.addAll(const <String>[
                  'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
                  'No suite is emitted for a generic archetype: its generated members '
                      'require type arguments.',
                ])
                ..directives.add(Directive.import('package:test/test.dart'))
                ..body.add(
                  Method(
                    (m) => m
                      ..name = 'main'
                      ..returns = refer('void')
                      ..body = Block(
                        (blk) => blk
                          ..statements.add(
                            _test(
                              'declares only generic archetypes: '
                              '${archetypeNames.join(', ')}',
                              <Code>[
                                _expect(
                                  refer('1'),
                                  refer('equals')
                                      .call(<Expression>[refer('1')]),
                                ),
                              ],
                            ),
                          ),
                      ),
                  ),
                ),
            )
            .accept(
              DartEmitter.scoped(
                orderDirectives: true,
                useNullSafetySyntax: true,
              ),
            )
            .toString();
    return _formatter.format(raw);
  }

  Library buildLibrary(ZorphyContractSpec spec) {
    final imports = <String>{
      'package:test/test.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
      spec.sourceLibraryUri,
      ...spec.extraImports,
    }.toList(growable: false)..sort();

    final statements = <Code>[
      if (spec.kind == ZorphyArchetypeKind.union) _unionGroup(spec),
      for (final variant in spec.variants) _variantGroup(spec, variant),
    ];

    return Library(
      (b) => b
        ..comments.addAll(const <String>[
          'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
          'Kills ==, hashCode, copyWith, toWire/fromWire BoundaryErr and '
              'resolvePath mutants in the generated part.',
        ])
        ..directives.addAll(imports.map(Directive.import))
        ..body.add(
          Method(
            (m) => m
              ..name = 'main'
              ..returns = refer('void')
              ..body = Block((blk) => blk..statements.addAll(statements)),
          ),
        ),
    );
  }
}
