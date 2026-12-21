# Issue #1257 — a union root declared in an imported library's generated part

Feature: a field whose type names a root declared in ANOTHER same-package
library's generated `<library>.zorphy.dart` part keeps its wire interface
delegation (the #1238 routing) and its cross-library mock seed (#1084) even
though build_runner cannot serve that part while the importing library
resolves.

Every command was run from the `/var/tmp/issue-1257-ec2bf10c-d731-407c-a02d-39ec05f781bb`
clone of `arrrrny/zorphy` on `fix/issue-1257`, in the package directory named
in its transcript.

---

## Cycle 1 — an imported generated root resolves to `InvalidType`

`_ZorphySharedPartBuilder.build` resolves the input library and its
same-package closure through `buildStep.resolver.libraryFor`. A generated part
is an output of the SAME build phase, and build_runner's `isReadableId`
refuses a same-phase output (`step.phaseNumber >= phase` → not readable), so
the imported library resolves without its part: the union root has no element
and `_wireInterfaceCodecs` records nothing. The entity then emits the root's
NATIVE kind decoder instead of the GraphQL `__typename` adapter, and the
decode fails on a `/price/kind` violation.

Measured end to end in a throwaway package (`/var/tmp/...-repro`) with path
dependencies on this clone, two libraries each carrying their own part
(`search_result_price.dart` declaring the union, `search_result.dart`
importing it and declaring `SearchResultPrice get price;`):

**RED evidence (commands run):**

```
$ cd /var/tmp/issue-1257-ec2bf10c-d731-407c-a02d-39ec05f781bb-repro && dart run build_runner build
[INFO] Generating build script completed, took 120ms
[INFO] Build definition completed, took 21ms
[INFO] Building package root dependencies completed, took 32ms
[INFO] zorphy on 2 inputs: 2 output
[INFO] Build completed, took 69s

$ grep -n "SearchResultPrice.*fromWire" lib/graphql/types/search_result.zorphy.dart
114:      SearchResultPrice.fromWire(
139:      SearchResultPrice.fromWire(

$ dart test test/graphql/vendure_compiles_clean_test.dart
→ 00:00 +0 -1: decodes a GraphQL __typename union payload [E]
  Bad state: Boundary decode failed for target type SearchResult with 2 violations: /price/kind expected String (one of: price_range, single_price) but got null; /priceWithTax/kind expected String (one of: price_range, single_price) but got null;
→ 00:00 +1 -1: Some tests failed.
```

The same tree at the unit level (the imported part deliberately absent, the
shape build_runner produces):

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart
→ 00:30 +5 -1: wire interface codecs of an imported generated root the root is recovered from the spec the source library declares [E]
  Expected: {'Price': 'PriceGraphqlWire'}
    Actual: {}
     Which: has different length and is missing map key 'Price'

→ 00:30 +5 -1: Some tests failed.

$ cd zorphy && dart test -j 2 test/shared_part_builder_test.dart -n 'an imported union root keeps its interface codec'
              '}\n'
              ''
     Which: does not contain 'PriceGraphqlWire.fromWire('

→ 00:15 +0 -1: Some tests failed.
```

**GREEN:**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart
00:31 +6: All tests passed!
```

The implementation reads the SPEC (`$Root`) the source library declares
through the library's own scope (`library.firstFragment.scope.lookup`), the
same name resolution the source uses (imports, exports, `show`/`hide` and
shadowing included), and applies the #1238 interface rule to it: the generated
root carries the spec's interfaces, so the delegation is recovered without the
missing part. `wireElementTypes` and `wireInterfaceCodecs` are filled together
so a collection element routes through the interface too. Only names the
written type mentions but no element in the type tree answered are considered;
a spec with no candidate or with two candidates records nothing (fail closed).

The same repro with the fix regenerates:

```
$ dart run build_runner build
[INFO] zorphy on 2 inputs: 2 output

$ grep -n "SearchResultPrice.*fromWire" lib/graphql/types/search_result.zorphy.dart
114:      SearchResultPriceGraphqlWire.fromWire(
139:      SearchResultPriceGraphqlWire.fromWire(
473:              : SearchResultPriceGraphqlWire.fromWire(
510:              : SearchResultPriceGraphqlWire.fromWire(map)

$ dart test test/graphql/vendure_compiles_clean_test.dart
00:00 +3: All tests passed!
```

(`+3`: the `__typename` decode, the mock seed and the patch envelope.)

---

## Remaining coverage (written after the fix, green on the final slice)

- `zorphy/test/shared_part_builder_test.dart` drives the REAL builder over a
  two-library fixture whose imported union part is absent, and asserts the
  emitted entity part calls `PriceGraphqlWire.fromWire(` and never
  `Price.fromWire(`.
- `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` pins the
  fail-closed cases (two candidate interfaces, a spec with none, a name with no
  spec) and the precedence rule (a resolved type keeps its own interface over a
  same-named spec), plus the export-chain reachability of the spec.

---

## Cycle 2 — the review findings: a prefixed root and a hidden interface

The #1258 review found two holes in the recovery above. A root written through
an import prefix (`p.Fee`) was looked up as a bare `$Fee`, and the codec was
keyed by the bare name the emitter never looks up (it looks up the written
field text). And the recovered wire interface was recorded without checking
that the consuming library can see it: `import 'hidden.dart' hide
HiddenGraphqlWire;` leaves the root and its spec visible while the emitted
interface name cannot compile.

**RED evidence (commands run):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart -n 'a (prefixed root resolves through its prefix|hidden interface keeps the native fallback)'
→ 00:08 +0 -1: wire interface codecs of an imported generated root a prefixed root resolves through its prefix [E]
  Expected: {'p.Fee': 'p.FeeGraphqlWire'}
    Actual: {}
     Which: has different length and is missing map key 'p.Fee'

→ 00:08 +0 -1: wire interface codecs of an imported generated root a hidden interface keeps the native fallback [E]
  Expected: empty
    Actual: {'Hidden': 'HiddenGraphqlWire'}

→ 00:08 +0 -2: Some tests failed.
```

**GREEN:**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart
00:16 +12: All tests passed!
```

The written type text is parsed into qualified references (`p.Fee` is ONE
reference with qualifier `p`, not `p` and `Fee`), the spec `$Fee` resolves
through `PrefixElement.scope`, the codec is keyed by the written text, and the
interface is recorded only when it is reachable from the consuming library
(bare, or through the same prefix). A hidden or shadowed interface keeps the
native fallback.
