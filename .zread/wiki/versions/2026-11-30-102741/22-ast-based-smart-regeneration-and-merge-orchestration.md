Zorphy's smart regeneration engine solves a problem that every code generator eventually faces: **how to regenerate boilerplate without destroying the hand-written code that has accumulated around it.** Rather than blindly overwriting a file on each build, the engine treats an existing `.dart` file as a structured document — a sequence of *generated*, *preserved*, and *user* regions — diffs it against freshly generated content at the declaration level, and produces a non-destructive merge that carries user edits forward verbatim. This page documents the architecture, the region algebra, the declaration scanner and AST diff that drive it, the two merge strategies (region-guided and structural), and the fail-closed hardening that makes ambiguity a reported conflict rather than a silent overwrite. The entire surface is a **stable public API** exported through `package:zorphy/zorphy.dart`, and is consumed by downstream tooling (e.g. zuraffa's smart-merge writer) that imports it directly.

Sources: [merge.dart](zorphy/lib/src/merge/merge.dart#L1-L23), [zorphy.dart](zorphy/lib/zorphy.dart#L8-L15), [CHANGELOG.md](zorphy/CHANGELOG.md#L581-L588)

## Architectural Overview

The engine is a pure, synchronous, side-effect-free pipeline: it takes two strings (`existingContent`, `generatedContent`) and a `MergeMode`, and returns a `MergeResult` carrying the merged content, a change flag, a human-readable diff summary, and a list of conflicts. There is no analyzer dependency in the hot path — the design deliberately favors a lightweight, regex-and-brace-depth scanner over a full `package:analyzer` parse, because zorphy's generated files have a predictable structure (a single generated class plus extensions) and the merge must run fast and deterministically on every regeneration.

```mermaid
flowchart TD
    A["MergeOrchestrator.merge()"] --> B{"mode == force?"}
    B -->|yes| F["safeFormat(generated) → MergeResult"]
    B -->|no| C{"existingContent empty?"}
    C -->|yes| F
    C -->|no| D["RegionParser.parse(existing)"]
    D --> E{"hasMalformedMarkers?"}
    E -->|yes| X["Return unchanged + conflict (#367)"]
    E -->|no| G["AstDiff.diff(existing, generated)"]
    G --> H{"regions found?"}
    H -->|yes| I["MergeStrategy.merge() region-guided"]
    H -->|no| J{"diff entries empty?"}
    J -->|yes| U["MergeResult.unchanged()"]
    J -->|no| K["structuralMerge() declaration walk"]
    I --> R["MergeResult"]
    K --> R
```

The diagram above traces the decision tree inside the single public entry point. The orchestrator short-circuits for `force` mode and empty files, then performs a malformed-marker safety check *before* any mutation, then branches on whether the existing file carries region markers. The two terminal strategies — `MergeStrategy` for marker-bearing files and `structuralMerge` for marker-free files — share the same `MergeResult` contract and the same `DartFormatter` normalization.

Sources: [merge_orchestrator.dart](zorphy/lib/src/merge/merge_orchestrator.dart#L18-L106), [merge_types.dart](zorphy/lib/src/merge/merge_types.dart#L61-L92)

## The Three-Region Model

The conceptual foundation is the **region classification** performed by `RegionParser`. Every existing file is decomposed into three kinds of spans, identified purely by line comments that are *genuine* line comments (the `//` is the first token on the line, not inside a string literal or block comment):

| Region type | Delimiters | Merge behavior |
|---|---|---|
| **Generated** | `// GENERATED - DO NOT EDIT` … `// END GENERATED` | Replaced with corresponding generated content (after splicing preserved blocks back in) |
| **Preserved** | `// @preserve` … `// @end-preserve` | Carried over verbatim; survives even when nested inside a generated region |
| **User** | everything else (the gaps) | Never touched — imports, top-level variables, comments, user declarations |

Regions may nest, and a `@preserve` block inside a `GENERATED` block takes priority: the preserved lines are extracted *before* the generated block is replaced, then spliced back into the replacement. The parser uses two stacks (`genStack`, `preserveStack`) to track nesting, and crucially computes the set of genuine comment lines via a hand-rolled rune scanner (`_lineCommentLines`) that understands single/double/triple-quoted strings and block comments — so a `// GENERATED` marker that appears inside a `"""..."""` doc string is correctly ignored.

Sources: [region_parser.dart](zorphy/lib/src/merge/region_parser.dart#L1-L106), [region_parser.dart](zorphy/lib/src/merge/region_parser.dart#L192-L270)

## The Declaration Scanner and AST Diff

Two cooperating components provide the "AST" in AST-based regeneration without a full parse. The **declaration scanner** (`extractDeclarationsFromSource`) walks the source line by line, matching top-level `class`/`extension`/`enum`/`mixin`/`typedef` declarations (with optional `abstract`/`sealed`/`final`/`base`/`interface` modifiers) and top-level functions, then uses **brace-depth tracking** to find each declaration's end line. The scanner is lexically aware: it ignores braces inside string literals and comments, distinguishes a named-parameter `{` (inside a non-zero paren depth) from a body brace, and detects arrow (`=>`) expression bodies so that `String helper({required String v}) => v.trim();` ends at its `;` rather than at the parameter brace.

The **AST diff** (`AstDiff.diff`) extracts declarations from both the existing and generated sources, keys them by `kind:name`, and classifies each into `added`, `removed`, `modified`, or unchanged. Beyond declaration-to-declaration comparison it performs two additional checks that close subtle gaps: a **header diff** (the span before the first declaration — imports and comments), and an **unclassified-span diff** that compares everything *outside* every declaration. The latter catches a change to top-level code the scanner skips — for example a `const schemaVersion = 1;` becoming `2` — which would otherwise produce no declaration diff and cause the merge to treat the file as unchanged. Each unclassified line is normalized by stripping only *trailing* whitespace, so a trailing-space-only formatting change is not a diff, while an indentation change inside a triple-quoted string payload still registers.

Sources: [declaration_scanner.dart](zorphy/lib/src/merge/declaration_scanner.dart#L82-L174), [declaration_scanner.dart](zorphy/lib/src/merge/declaration_scanner.dart#L190-L313), [ast_diff.dart](zorphy/lib/src/merge/ast_diff.dart#L13-L164)

## Region-Guided Merge Strategy

When the existing file carries region markers, `MergeStrategy.merge` performs a **line-level** merge guided by the parsed regions. It sorts regions by start line, emits user code in the gaps verbatim, keeps preserved regions as-is, and replaces each generated region with its matching generated counterpart. Matching is done by `_findGeneratedReplacement`, which first tries to match the generated content's own `GENERATED` blocks by intersecting declaration names, and falls back to declaration-level matching (wrapping the fallback in fresh boundary markers so preserved methods keep their markers on the next pass).

The most intricate part is **preserved-block splicing**. Before a generated region is replaced, `extractPreservedBlocks` pulls out the outermost `@preserve` blocks and records the name of the top-level declaration that encloses each one. On replacement, `_splicePreservedBlocks` restores each block to *its own* enclosing declaration — locating the matching declaration's closing brace via `_closingBraceFor` — rather than blindly appending to the last brace in the replacement. A top-level preserved block (null enclosing declaration) is inserted at a top-level boundary just before the `END GENERATED` marker, never inside the last class's body. A `usedGenerated` index set guarantees each generated block is emitted at most once, and any generated region never assigned to an existing region is appended rather than silently dropped.

Sources: [merge_strategy.dart](zorphy/lib/src/merge/merge_strategy.dart#L29-L170), [merge_strategy.dart](zorphy/lib/src/merge/merge_strategy.dart#L185-L329)

## Structural Merge for Marker-Free Files

Files that predate the marker convention (or were generated by an older zorphy) have no regions at all. For these, `structuralMerge` walks the **existing** file's declarations and replaces each generated declaration *in place*, preserving every other line — imports, top-level variables, comments, and user declarations — so user-owned source is never dropped when a generated declaration changes. Generated declarations absent from the existing file are appended at the end.

A dedicated **directive merge** step handles the import/export/part section: it computes which generated directives the existing file lacks and injects them contiguously after the last existing directive (or at the top). When a generated directive shares a URI with an existing one but spells it differently (e.g. `import 'support.dart' show Support;` vs `import 'support.dart';`), that is reported as a conflict rather than producing a duplicate directive. The whole merged buffer is then normalized through `safeFormat`, which **re-throws** on a formatter failure instead of returning unformatted source — a deliberate choice so the caller can leave the existing file untouched rather than write a file that does not parse.

Sources: [merge_orchestrator.dart](zorphy/lib/src/merge/merge_orchestrator.dart#L116-L222), [merge_orchestrator.dart](zorphy/lib/src/merge/merge_orchestrator.dart#L227-L322)

## Fail-Closed Hardening

The guiding principle, codified in issue #367, is that **data preservation outranks successful generation**: ambiguity is a conflict, never a silent overwrite. The table below enumerates the hardening guarantees and where each is enforced.

| Hazard | Detection point | Outcome |
|---|---|---|
| Interleaved / unclosed `@preserve` / `GENERATED` markers | `RegionParser.hasMalformedMarkers` (run before any mutation) | File returned unchanged with a conflict; preserved content never dropped |
| Marker text inside a string literal or block comment | `_lineCommentLines` rune scanner | Ignored — not treated as a marker |
| Declaration sharing its physical line with a neighbour (`class A {} class User {}`) | `Declaration.unsafeLineReplace` via `_lineHasAnotherDeclaration` | Existing line kept verbatim + conflict, neighbour survives |
| Conflicting directive forms for the same URI | `_mergeDirectives` | Conflict reported, no duplicate injected |
| Unparseable merged output | `safeFormat` re-throw | Exception propagates; writer leaves file untouched |
| Generated block with no matching generated content | `_findGeneratedReplacement` returns null | Conflict + existing block retained |

These guarantees are exercised directly by the ported regression suite, which asserts, for example, that an unclosed `@preserve` yields `hasChanges == false` with the preserved getter still present, and that a preserved block for `$A` lands between `class $A` and `class $B` rather than inside `$B`.

Sources: [merge_orchestrator.dart](zorphy/lib/src/merge/merge_orchestrator.dart#L56-L80), [region_parser.dart](zorphy/lib/src/merge/region_parser.dart#L148-L185), [merge_orchestrator_test.dart](zorphy/test/merge_orchestrator_test.dart#L8-L53), [merge_orchestrator_test.dart](zorphy/test/merge_orchestrator_test.dart#L456-L492)

## Public API Surface and Merge Modes

The merge surface is exported through `package:zorphy/zorphy.dart` (barrel `src/merge/merge.dart`), making `MergeOrchestrator`, `MergeStrategy`, `MergeResult`, `MergeConflict`, `RegionParser`, `AstDiff`, and the `Declaration` scanner reachable without `implementation_imports`. This public-API contract (issue #355) is pinned by a dedicated test that imports *only* `package:zorphy/zorphy.dart`. `MergeMode` itself is defined canonically in `zorphy_annotation` and re-exported by the merge module to guarantee type identity between annotation consumers and the engine.

| `MergeMode` | Behavior |
|---|---|
| `smart` (default) | Parse existing file, merge intelligently, preserve user edits outside generated regions |
| `force` | Overwrite the entire file (legacy build_runner behavior) |

A historical note worth internalizing: the `lib/src/merge/` module was once accidentally deleted in a `3.0.0-dev.6` release, breaking `implementation_imports` consumers at compile time; it was restored at its original path and a release guard (`scripts/check_lib_src_tree.sh`) now makes any internal-module deletion a release-blocking, visible event. Treat this module's import path as stable within the major line.

Sources: [zorphy.dart](zorphy/lib/zorphy.dart#L8-L15), [merge.dart](zorphy/lib/src/merge/merge.dart#L18-L22), [merge_mode.dart](zorphy_annotation/lib/src/merge_mode.dart#L1-L15), [merge_public_api_test.dart](zorphy/test/merge_public_api_test.dart#L1-L33), [CHANGELOG.md](zorphy/CHANGELOG.md#L38-L38)

## Where to Go Next

The merge engine is the *tooling-internal* counterpart to the compilation pipeline. To understand how the generated content it merges is produced in the first place, read [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts) and [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition). For the sibling codemod that rewrites source spans (rather than merging generated output), see [The Freezed-to-Zorphy Migration Engine and Span Rewriter](23-the-freezed-to-zorphy-migration-engine-and-span-rewriter) and [The V2-to-V3 AST Codemod and Part Directive Cleanup](24-the-v2-to-v3-ast-codemod-and-part-directive-cleanup). The quality gates that keep this engine honest — golden tests and mutation coverage — are covered in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).