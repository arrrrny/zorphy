# Cycle Log — 1400: pre-existing boundT unused warning in regenerated example output

Issue: arrrrny/zorphy#1400. Externalized remediation for the blocked merge task
951167ab-e238-44dd-ba02-df463d8eb066 (PR #1391 blocked by a pre-existing
`unused_element` on `boundT` in the regenerated example output once the
`.zorphy.dart` exclusion was removed). Root cause fixed at the source: the intent
emitter declared a `boundT` boundary helper on the `descriptorFor` dispatch path
and never referenced it.

**Changed source:** the `boundT` fix lives in
`zorphy/lib/src/emission/intent_emitter/decode.dart`
(`_dispatchDecodeBody` — a descriptor-bearing generic leaf binds the plain
decoder inline and emits only the presence check, not the unused `boundT`
helper; the helper is still emitted, and used, by the static-fromWire branch for
a leaf with no descriptor). It was merged through PR #1398 (commit f77f6925
under #1397); this PR (#1391) does not change `decode.dart`.

**Paired test:** `zorphy/test/emission/intent_emitter/decode_test.dart` is
already present (added under #1397, merged via #1398); this PR (#1391) only
updates its issue label from #1397 to #1400. Behavior: the descriptorFor
dispatch path analyzes clean under `--fatal-infos` with the exclusion removed,
and still round-trips.

---

## RED evidence (before the fix, committed pre-fix `decode.dart`)

Command (on the pre-fix source, PR #1391 branch):

    $ cd zorphy && dart test -j 2 test/emission/intent_emitter/decode_test.dart

Output (failing test — the generated dispatch part does not analyze clean):

    00:09 +1 -1: #1400 — the descriptorFor dispatch path declares no dead helper
        the generated dispatch part analyzes clean under --fatal-infos with the
        exclusion removed [E]
      Expected: <0>
        Actual: <2>
      the generated dispatch part must analyze clean under --fatal-infos
      --- stdout ---
      Analyzing ....

      warning - intents.zorphy.dart:652:31 - The declaration 'boundT' isn't
          referenced. Try removing the declaration of 'boundT'. - unused_element

      1 issue found.
    ...
    Some tests failed.

→ Some tests failed (exit 2) — the descriptorFor path emitted an unreferenced
`boundT`, exactly the example `v3_archetypes.zorphy.dart:13190` warning that
blocked PR #1391's analyze once the exclusion was removed.

## GREEN evidence (with the fix)

Same command, with the `_dispatchDecodeBody` descriptor path fixed:

    $ cd zorphy && dart test -j 2 test/emission/intent_emitter/decode_test.dart
    00:11 +3: All tests passed!

Regression slice (existing intent-emitter tests, no behavior change):

    $ cd zorphy && dart test -j 2 test/emission/intent_emitter/ \
        test/emitters/intent_emitter_test.dart
    01:18 +26: All tests passed!

Example regeneration + analyze with the exclusion removed (PR #1391 merge-result
state) — the generated `v3_archetypes.zorphy.dart` has no dead `boundT`:

    $ cd zorphy/example && dart run build_runner build
    $ cd zorphy/example && dart analyze --fatal-infos
    Analyzing example...
    No issues found!

`dart analyze` on the changed source and format clean
(`dart format --set-exit-if-changed` on the touched files). The generated
`*.zorphy.dart` is a build output (gitignored) and was never hand-edited — the
fix is in the generator, and regeneration produces analyze-clean output.