import 'package:build/build.dart';

import 'contract_test_ast_emitter.dart';
import 'zorphy_contract_extractor.dart';

/// Creates the opt-in builder emitting `*_zorphy_contract_test.dart`.
///
/// The suite pins, for every generated archetype in a library, structural
/// equality, `hashCode`, `copyWith` isolation (nullable clearing included),
/// `toWire`/`fromWire` round-trips, `BoundaryErr` paths and every `resolvePath`
/// JSON pointer — the exact surface the mutation gate's surviving mutants live
/// on the wrong side of.
///
/// `auto_apply: none` and `build_to: source`: a consumer opts in explicitly and
/// receives the generated test beside its own `test/` tree. A library with no
/// `@Zorphy*` archetypes produces no output at all, so a consumer never
/// acquires an empty test file.
Builder zorphyContractTestBuilder(BuilderOptions options) {
  if (options.config.isNotEmpty) {
    final names = options.config.keys.join(', ');
    throw ArgumentError.value(
      options.config,
      'options',
      'Unsupported zorphy_contract_test builder options: $names',
    );
  }
  return ZorphyContractTestBuilder();
}

/// Emits one contract test per `lib/**` library that declares archetypes.
final class ZorphyContractTestBuilder extends Builder {
  ZorphyContractTestBuilder({
    ZorphyContractExtractor extractor = const ZorphyContractExtractor(),
    ContractTestAstEmitter? emitter,
  }) : _extractor = extractor,
       _emitter = emitter ?? ContractTestAstEmitter();

  final ZorphyContractExtractor _extractor;
  final ContractTestAstEmitter _emitter;

  @override
  Map<String, List<String>> get buildExtensions => const <String, List<String>>{
    r'^lib/{{}}.dart': <String>[
      'test/contracts/{{}}_zorphy_contract_test.dart',
    ],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    final inputId = buildStep.inputId;
    // Never describe the generator's own output, and never a part.
    final path = inputId.path;
    if (path.endsWith('.g.dart') || path.endsWith('.zorphy.dart')) return;

    final resolver = buildStep.resolver;
    if (!await resolver.isLibrary(inputId)) return;

    final library = await resolver.libraryFor(inputId, allowSyntaxErrors: true);
    final specs = _extractor.extractFromLibrary(library);
    if (specs.isEmpty) return;

    await buildStep.writeAsString(
      buildStep.allowedOutputs.single,
      _emitter.emitAll(specs),
    );
  }
}
