The `zorphy_migrator` package provides a **resolved-AST codemod engine** that converts legacy immutable and custom-codegen model classes into Zorphy 3.0 zero-preset archetypes while preserving untouched source byte-for-byte. Rather than relying on fragile regular expressions or whole-file template regeneration, the migration engine combines `package:analyzer` resolved element models, `package:code_builder` typed declaration specs, and a **reverse-offset span rewriter** that surgically replaces only the character ranges of converted class declarations. In addition to migrating standard `freezed` classes, the engine supports a second input dialect—`@ExchangeableObject` and `@ExchangeableEnum` classes from `flutter_inappwebview` forks—and enforces an **immutable-first, never-silently-drop** contract by separating blocking `ManualItem` diagnostics from non-blocking `informationalItems`.
Sources: [zorphy_migrator.dart](zorphy_migrator/lib/zorphy_migrator.dart#L1-L11), [README.md](zorphy_migrator/README.md#L1-L25), [model.dart](zorphy_migrator/lib/src/model.dart#L43-L76)

## Architectural Overview and Pipeline Topology

The migration engine operates as a five-stage linear pipeline orchestrated by `MigratorCli`. First, the CLI traverses the target directory to collect candidate `.dart` files while filtering out generated artifacts, hidden directories, `build` folders, and Zorphy shared-part files. Second, two specialized detectors (`FreezedDetector` and `ExchangeableDetector`) analyze the candidate files using `AnalysisContextCollection` to produce a unified list of `FreezedClassModel` intermediate representations. Third, models marked as `isMigratable` are passed to `ZorphyRenderer`, which constructs `package:code_builder` specifications and formats them via `DartFormatter` alongside a global set of `siblingClassNames` so cross-class type references are rewritten consistently. Fourth, `Rewriter` applies the rendered class declarations over the original file text via reverse-offset `SpanReplacement` splices, outputting either an in-place file overwrite (`--apply`) or a dynamic-programming **LCS unified diff** (`--dry-run`). Finally, `MigrationReport` compiles a Markdown summary of converted classes, manual items, informational items, and post-migration cleanup steps.

```mermaid
flowchart TD
    CLI[MigratorCli.run] -->|1. Walk & Filter| Files[Source .dart Files]
    Files -->|2a. Resolved AST| FD[FreezedDetector]
    Files -->|2b. Resolved AST| ED[ExchangeableDetector]
    FD -->|FreezedClassModel list| Merge[Unified Model Set + siblingClassNames]
    ED -->|FreezedClassModel list| Merge
    Merge -->|3. Filter isMigratable| Renderer[ZorphyRenderer]
    Renderer -->|code_builder Specs + DartFormatter| Spans[SpanReplacement List]
    Spans -->|4. Reverse-Offset Splice| Rewriter[Rewriter.applySpans]
    Rewriter -->|Dry Run| Diff[LCS Unified Diff]
    Rewriter -->|Apply Mode| Write[In-Place File Write]
    Merge -->|5. Converted + Manual + Info| Report[MigrationReport.toMarkdown]
```

The separation between **detection** (producing a dialect-agnostic `FreezedClassModel`), **emission** (converting a model into formatted Zorphy v3 Dart text via `code_builder`), and **span application** (splicing character ranges into the original source string) ensures that file headers, license blocks, `part` directives, imports, and non-model declarations remain completely untouched.
Sources: [cli.dart](zorphy_migrator/lib/src/cli.dart#L31-L174), [rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L3-L18), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L42-L80)

## Resolved-AST Detection and Dual-Dialect Resolution

Because Zorphy relies on compile-time constant evaluation and sealed class hierarchies, the migration engine requires the target package to have resolved dependencies (`dart pub get`). Both `FreezedDetector` and `ExchangeableDetector` instantiate an `AnalysisContextCollection` rooted at the parent directories of the input files and query `context.currentSession.getResolvedUnit(file)` to obtain a `ResolvedUnitResult` with full element resolution and `LineInfo` mappings.
Sources: [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L10-L48), [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L33-L65)

### Freezed Dialect Resolution and Constant Evaluation

`FreezedDetector` distinguishes `@freezed`, `@Freezed`, and `@unfreezed` by evaluating annotation metadata via `meta.elementAnnotation?.computeConstantValue()` and verifying that the annotation's library URI starts with `package:freezed_annotation`. This resolved-constant approach handles aliased imports and prefixed imports seamlessly, and specifically inspects the `equal` field (`obj.getField('equal')?.toBoolValue() == false`) to recognize `@unfreezed` declarations in `freezed_annotation` 3.x where `@unfreezed` is lowered to `const Freezed(equal: false)`.
Sources: [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L135-L153), [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L239-L263)

Inside a detected class body, `FreezedDetector` iterates over `ClassMember` declarations and applies strict partitioning rules: any custom `MethodDeclaration` or non-factory `ConstructorDeclaration` immediately records a blocking `ManualItem` with its exact `file:line`. Factory constructors named `fromJson` set `hasFromJson = true`, while redirecting factories whose target type is not `_$<ClassName>` are captured as `UnionVariant` entries. The primary generative factory (`= _<ClassName>;`) populates the class's `FreezedField` list by resolving each parameter's display type (`param.declaredFragment?.element.type.getDisplayString()`) and evaluating parameter annotations (`@Default(...)` from `package:freezed_annotation` and verbatim `@JsonKey(...)`).
Sources: [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L50-L133), [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L175-L237)

### Exchangeable Dialect Resolution and Static Factory Recovery

`ExchangeableDetector` targets custom `build_runner` codegen models (used in `flutter_inappwebview` forks) that do not depend on Freezed. Because internal fork annotations vary across packages, `ExchangeableDetector` matches `@ExchangeableObject` and `@ExchangeableEnum` by unprefixed simple annotation name (`PrefixedIdentifier.identifier.name` or `SimpleIdentifier.name`), eliminating any compile-time dependency on the fork's internal annotation package. Class names carrying a trailing underscore (`Foo_`) are normalized via `_stripSuffix` to `Foo`.
Sources: [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L10-L31), [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L67-L109), [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L471-L487)

For `@ExchangeableObject` classes, `_buildObjectModel` first indexes `FieldDeclaration` nodes by variable name so that shorthand initializing formal parameters (`this.x`) can recover both their declared type (`_paramType`) and their associated `///` doc comments (`_fieldDoc`). Constructor bodies are evaluated with surgical precision: an empty body (`;` or `{}`) or an `@ExchangeableObjectConstructor` with no initializers converts cleanly; an **assert-only** block body (`_isAssertOnlyBody`) converts while emitting a non-blocking `informationalItems` entry; and any body containing runtime assignments or mixed statements records a blocking `ManualItem`. Furthermore, `static` methods whose unqualified return type matches the class's own name (`_returnsOwnType`) are captured verbatim from the start of their line (including leading `///` doc comments and original indentation) into `model.staticMethods` and recorded as `informationalItems`.
Sources: [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L135-L307), [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L409-L469)

For `@ExchangeableEnum` classes, `_buildEnumModel` extracts `static const` field declarations in declaration order along with their doc comments. It inspects `_internal(...)` initializer arguments to verify wire compatibility: sequential integers (`0..n-1`) map directly onto standard Dart enum `.index`, while non-sequential integers or string literals that differ from the member name do not block enum conversion but generate `informationalItems` alerting the developer that manual wire-glue is required in `@JsonKey`.
Sources: [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L309-L400)

### Dialect and Safety Comparison Matrix

| Capability / Construct | Freezed Dialect (`FreezedDetector`) | Exchangeable Dialect (`ExchangeableDetector`) | Migration Outcome |
| --- | --- | --- | --- |
| **Annotation Matching** | Resolved constant URI `package:freezed_annotation` | Simple name `ExchangeableObject` / `ExchangeableEnum` | Unified `FreezedClassModel` |
| **Mutable / Unfreezed** | `@unfreezed` or `Freezed(equal: false)` | N/A (immutable value objects) | Blocking `ManualItem` (`isMigratable == false`) |
| **Custom Methods / Getters** | Any `MethodDeclaration` in class body | Any non-static-factory `MethodDeclaration` | Blocking `ManualItem` (`isMigratable == false`) |
| **Static Convenience Factories** | Not preserved (flagged as custom method) | `static` returning own type (`_returnsOwnType`) | Preserved on `$Class` + `informationalItems` |
| **Constructor Initializers / Body** | Non-factory constructor is blocking `ManualItem` | Empty / `;` body converts; assert-only converts (info); logic is blocking | Preserves parameter defaults as `@JsonKey(defaultValue: ...)` |
| **Field Defaults** | `@Default(expr)` (unless self-referential) | `this.x = expr` in constructor default clause | Mapped to `@JsonKey(defaultValue: expr)` on getter |
| **Self-Referential Defaults** | `@Default` referencing its own field name | N/A | Blocking `ManualItem` (`isMigratable == false`) |
| **Enums** | N/A (Freezed unions handled as `@ZorphyUnion`) | `@ExchangeableEnum` with `static const` members | Plain Dart `enum`; non-sequential wires emit `informationalItems` |

Sources: [model.dart](zorphy_migrator/lib/src/model.dart#L43-L157), [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L75-L153), [exchangeable_detector.dart](zorphy_migrator/lib/src/exchangeable_detector.dart#L160-L307)

## The Canonical Intermediate Representation (`FreezedClassModel`)

Every detected construct—regardless of whether it originated from Freezed or the Exchangeable dialect—is normalized into `FreezedClassModel`, which serves as the single contract between the detectors, the renderer, and the rewriter. The model captures the class name (with `_` stripped for Exchangeable classes), generic type parameters, `List<FreezedField>`, `List<UnionVariant>`, enum members (`enumMembers` / `enumMemberDocs`), preserved `staticMethods`, class and field doc comments, and the exact source character offsets `[spanStart, spanEnd)` (`node.offset` to `node.end`).
Sources: [model.dart](zorphy_migrator/lib/src/model.dart#L4-L41), [model.dart](zorphy_migrator/lib/src/model.dart#L77-L145), [freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L159-L172)

Two critical boolean getters govern downstream control flow:
- **`isMigratable`**: Defined as `!isUnfreezed && manualItems.isEmpty`. The span rewriter filters strictly on `models.where((m) => m.isMigratable)`, guaranteeing that any class with unresolved custom logic is left 100% untouched in the source file.
- **`hasStringId`**: Evaluates whether `fields` contains a field named `id` of type `String`. This serves as the **aggregate root signal** in Zorphy 3.0's zero-preset philosophy, instructing `ZorphyRenderer` to emit `@ZorphyEntity(principalKey: #id)` instead of `@ZorphyValue()`.
Sources: [model.dart](zorphy_migrator/lib/src/model.dart#L146-L157), [rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L152-L161)

In addition, `FreezedClassModel` distinguishes between two diagnostic collections:
- **`manualItems`**: Blocking issues that set `isMigratable = false` and prevent span replacement.
- **`informationalItems`**: Non-blocking notes attached to models that *do* migrate (such as preserved static factories, dropped assert-only constructor bodies, or non-sequential enum wire values). These are always included in the Markdown report and count toward `--fail-on-manual` in CI pipelines.
Sources: [model.dart](zorphy_migrator/lib/src/model.dart#L43-L56), [model.dart](zorphy_migrator/lib/src/model.dart#L104-L110), [cli.dart](zorphy_migrator/lib/src/cli.dart#L123-L140)

## Code Builder Emission and Zero-Preset Archetype Mapping (`ZorphyRenderer`)

`ZorphyRenderer` converts a `FreezedClassModel` into idiomatic, `dart format`-compliant Zorphy 3.0 source code. To comply with the monorepo's v3 architectural constraint (**zero `StringBuffer` in Dart source emitters**, enforced by `source_emitter_stringbuffer_audit_test.dart`), every class, enum, getter, field, constructor, and annotation is constructed as a typed `package:code_builder` `Spec` inside a `Library` builder, rendered via `DartEmitter(useNullSafetySyntax: true)`, and formatted once through `DartFormatter`.
Sources: [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L8-L80), [source_emitter_stringbuffer_audit_test.dart](zorphy_migrator/test/source_emitter_stringbuffer_audit_test.dart#L1-L70)

### Cross-Class Type Rewriting and Annotation Preservation

When multiple classes are migrated in the same run, `MigratorCli` passes the set of all detected class names as `siblingClassNames` to `ZorphyRenderer`. Field types are dynamically rewritten based on the active dialect:
- For **Freezed** and standard `$`-prefixed Zorphy classes, `convertType` uses the negative lookbehind/lookahead regular expression `(?<![\$\w])Name(?![\w])` to prefix sibling class references with `$` (e.g., `List<CartItem>?` becomes `List<$CartItem>?`) without double-prefixing or matching substrings.
- For **Exchangeable** classes, `_convertExchangeableType` uses `(?<!\w)Name_(?!\w)` to strip the trailing `_` codegen suffix from sibling types (e.g., `URLRequest_` becomes `URLRequest`).
Sources: [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L42-L51), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L82-L118)

Field annotations and doc comments are preserved through `_applyFieldAnnotations`: existing `@JsonKey(...)` annotations are carried over verbatim via `CodeExpression(Code(body))` (which safely preserves quotes, backslashes, and wire names), while Freezed `@Default(expr)` or Exchangeable constructor defaults are merged into `@JsonKey(defaultValue: expr)` (or emitted as a standalone `@JsonKey(defaultValue: expr)` if no `@JsonKey` existed). Class and field doc comments are passed through `_sanitizeDoc` (`///- ` and `/// ` normalized to `///`) to avoid a known doc-comment parsing edge case in the generator.
Sources: [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L134-L189), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L387-L399)

### Archetype Emission Patterns

`ZorphyRenderer.render` dispatches via a Dart 3 `switch` expression on `model.dialect` and `model.isUnion`:
1. **Simple Class (`_simpleClassSpec`)**: Emits `@ZorphyEntity(principalKey: #id) abstract class $Foo<T> { ... }` when `model.hasStringId` is true, or `@ZorphyValue() abstract class $Foo<T> { ... }` otherwise, with abstract getters for each field.
2. **Freezed Union (`_unionSpecs`)**: Emits a sealed root `@ZorphyUnion() abstract class $$Foo<T>` containing redirecting factory constructors (`factory $$Foo.ok(...) = $Ok;`) and one concrete `@ZorphyValue() class $Ok<T> implements $$Foo<T>` per variant with `final` fields, preserved `@JsonKey` / `@Default` annotations, and a `const` initializing constructor.
3. **Exchangeable Object (`_exchangeableObjectSpec`)**: Emits `@ZorphyValue() abstract class $Foo<T>` with abstract getters and re-emits captured static convenience factories via `_parseStaticFactory`.
4. **Exchangeable Enum (`_exchangeableEnumSpec`)**: Emits a plain Dart `enum Foo { A, B, C }` preserving member declaration order and doc comments.
Sources: [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L53-L69), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L111-L132), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L191-L209), [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L366-L483)

### Static Factory Reconstruction (`_parseStaticFactory`)

Preserving arbitrary static factory methods from `@ExchangeableObject` inside a `code_builder` `Class` spec requires careful handling of function-typed parameters, async/generator modifiers, and identifier re-pointing. `_parseStaticFactory` first uses a token-aware regular expression that matches string literals (`"..."` / `'...'`), line/block comments, and bare `\bName_\b` identifiers, replacing **only** bare `Name_` identifiers with `Name` so string literals and local variables like `myAndroidResource_` remain untouched. It then wraps the method in a temporary holder class (`class __ZorphyFactoryHolder { ... }`), parses it with `parseString`, extracts the `MethodDeclaration` AST node, and reconstructs a typed `code_builder` `Method`—rebuilding full function types from `FormalParameter.functionTypedSuffix`, preserving `FieldFormalParameter` (`this.x`) and `SuperFormalParameter` (`super.x`), and attaching the method body as a `Code` span.
Sources: [mapping.dart](zorphy_migrator/lib/src/mapping.dart#L232-L364), [exchangeable_object_static_factory/input.dart](zorphy_migrator/test/fixtures/exchangeable_object_static_factory/input.dart#L1-L27), [exchangeable_object_static_factory/expected.dart](zorphy_migrator/test/fixtures/exchangeable_object_static_factory/expected.dart#L1-L24)

## The Span Rewriter and LCS Unified Diff Engine (`Rewriter`)

The `Rewriter` module implements **surgical source splicing** and **zero-dependency unified diffing**. Because `FreezedDetector` and `ExchangeableDetector` record exact character offsets (`node.offset` and `node.end`) for each class declaration, `replacementsFor` constructs a `List<SpanReplacement>` only for models where `isMigratable == true`.
Sources: [rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L134-L161)

### Reverse-Offset Span Application

In `Rewriter.applySpans`, replacements are sorted in **descending order of `start` offset** (`(a, b) => b.start.compareTo(a.start)`) and applied via `String.replaceRange(r.start, r.end, r.replacement)`. Applying replacements from the end of the file toward the beginning ensures that earlier character offsets remain valid as later spans are modified, eliminating any offset-shifting errors when a single file contains multiple migrated classes.
Sources: [rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L8-L18)

### Dynamic-Programming LCS Diff Generation

When invoked in default `--dry-run` mode, `Rewriter.unifiedDiff` computes a standard unified diff (`--- a/<path>` / `+++ b/<path>`) with 3 lines of context. It splits both original and revised sources by `\n`, builds an $(m+1) \times (n+1)$ **Longest Common Subsequence (LCS) dynamic programming table** (`_lcsTable`), backtracks through the table to emit `DiffOp` entries (`' '` for context, `'-'` for deletions, `'+'` for insertions), and groups operations into `@@ -oldStart,oldCount +newStart,newCount @@` hunks.
Sources: [rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L20-L132)

## CLI Orchestration, File Filtering, and Reporting

`MigratorCli` coordinates the end-to-end execution and defines the process exit code contract used by CI automation:
- **`0` (`exitClean`)**: Migration completed cleanly with no blocking manual items.
- **`1` (`exitManualItems`)**: One or more constructs require manual attention (when `--fail-on-manual` is passed, or when no models were found under the target path to prevent false-positive clean exits on wrong-scope invocations).
- **`2` (`exitAnalysisError`)**: An unhandled analyzer or file I/O exception occurred during resolved AST analysis, **or** CLI usage/analysis arguments were invalid (including an omitted or invalid target).
Sources: [cli.dart](zorphy_migrator/lib/src/cli.dart#L13-L80), [cli.dart](zorphy_migrator/lib/src/cli.dart#L82-L100), [cli.dart](zorphy_migrator/lib/src/cli.dart#L166-L174)

During directory traversal (`_collectDartFiles`), `MigratorCli` filters out generated files matching `\.(freezed|g|zorphy|zorphy2)\.dart$`, hidden segments, `build` directories, `_br_` directories, and any file containing a `part of` directive (`_sharedPartPattern`). When a package root (`pubspec.yaml`) is targeted, `test/` and `integration_test/` directories are automatically included in the scan roots so test-only references are included in `siblingClassNames`.
Sources: [cli.dart](zorphy_migrator/lib/src/cli.dart#L19-L29), [cli.dart](zorphy_migrator/lib/src/cli.dart#L176-L228)

Finally, `MigrationReport.toMarkdown()` outputs a structured report listing all converted classes, every blocking and informational item formatted as `` `file:line` — `construct`: reason ``, and tailored post-migration instructions for both Freezed and Exchangeable sources.
Sources: [report.dart](zorphy_migrator/lib/src/report.dart#L3-L111)

### CLI Flags and Exit Code Reference

| Flag / Short Form | Default | Behavior | Effect on Exit Code |
| --- | --- | --- | --- |
| `migrate <path>` | Required | Target file or directory path to analyze and migrate | `2` if omitted or invalid |
| `--dry-run` / `-n` | `true` (default) | Prints LCS unified diff to `stdout`; writes no files | `0` (or `1` with `--fail-on-manual`, or `1` when the target has Dart files but no models) |
| `--apply` / `-a` | `false` | Rewrites migrated files in place on disk | `0` (or `1` with `--fail-on-manual`, or `1` when the target has Dart files but no models) |
| `--report <file>` / `-r` | `null` | Writes Markdown migration report to `<file>` | Does not alter exit code |
| `--fail-on-manual` | `false` | Exits with code `1` if any manual or informational items exist | `1` when items > 0 |
| `--help` / `-h` | `false` | Prints CLI usage instructions and exits | `0` |

Sources: [cli.dart](zorphy_migrator/lib/src/cli.dart#L31-L75), [README.md](zorphy_migrator/README.md#L27-L40)

## Verification, Golden Fixtures, and End-to-End Compilation

The migration engine is verified through three complementary test suites in `zorphy_migrator/test/`:
1. **Golden Fixture Matrix (`migration_test.dart`)**: Validates byte-for-byte equivalence between `input.dart` + `Rewriter.applySpans` and `expected.dart` across 8 Freezed fixtures (`simple_class`, `nullable_fields`, `generics`, `union`, `union_annotations`, `default_value`, `json_key`, `json_roundtrip`) and 8 Exchangeable fixtures (`exchangeable_object`, `exchangeable_enum`, `exchangeable_object_empty_ctor`, `exchangeable_object_assert_body`, and 4 `exchangeable_object_static_factory*` variants). It also verifies that report-only fixtures (`unfreezed`, `custom_method`, `exchangeable_object_ctor_initializers`) remain completely unmutated.
2. **StringBuffer Emission Audit (`source_emitter_stringbuffer_audit_test.dart`)**: Programmatically enforces that no file in `lib/src/` matching `*_renderer.dart` or `mapping.dart` contains `StringBuffer` outside of comments.
3. **End-to-End Smoke Test (`smoke_e2e_test.dart`)**: Stages an 11-class Freezed project (including a sealed union), runs `MigratorCli().run(['migrate', libDir, '--apply', '--report', ..., '--fail-on-manual'])`, swaps the annotation import to `package:zorphy_annotation/zorphy_annotation.dart`, executes `dart run build_runner build`, and runs `dart analyze` to prove that the migrated code compiles cleanly against Zorphy 3.0.
Sources: [migration_test.dart](zorphy_migrator/test/migration_test.dart#L15-L133), [source_emitter_stringbuffer_audit_test.dart](zorphy_migrator/test/source_emitter_stringbuffer_audit_test.dart#L40-L90), [smoke_e2e_test.dart](zorphy_migrator/test/smoke_e2e_test.dart#L7-L116)

## Reading Progression

Having examined the internals of the Freezed-to-Zorphy migration engine and span rewriter, continue through the **Tooling Internals & Migration Codemods** section of the Deep Dive catalog:
- **Previous in Section**: [AST-Based Smart Regeneration and Merge Orchestration](22-ast-based-smart-regeneration-and-merge-orchestration)
- **Current Page**: The Freezed-to-Zorphy Migration Engine and Span Rewriter
- **Next in Section**: [The V2-to-V3 AST Codemod and Part Directive Cleanup](24-the-v2-to-v3-ast-codemod-and-part-directive-cleanup)
- **Related Reading**:
  - [Migrating from Freezed and Upgrading from Zorphy v2 to v3](5-migrating-from-freezed-and-upgrading-from-zorphy-v2-to-v3)
  - [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent)
  - [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix)