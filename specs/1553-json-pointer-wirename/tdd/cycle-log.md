# Cycle Log — 1553: nested delegation matches the wireName, not the field name

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Issue: arrrrny/zorphy#1553 (oracle audit G06).

---

## Cycle 1 — `JsonPointerEmitter` nested delegation must match the RFC 6901-escaped wireName

**Root cause.** `_body` emitted the nested-delegation guard as
`pointer.startsWith('/<field.name>/')` while the pointer constants
(`pointerConstFields`) and the switch arms use the field's WIRE name. For a
nested field `addr` annotated `@ZorphyField(wireName: 'shipping_address')`,
`resolvePath('/shipping_address/street')` returned `null`: the guard looked for
`/addr/`, the pointer carried `/shipping_address/`, so the delegation was
skipped and the switch fell through to `_ => null`. The same guard did not
RFC 6901-escape a wire name containing `/` or `~`, and the pointer constants
were emitted unescaped (so `/a/b~c` instead of `/a~1b~0c`).

**Test-first step.** Wrote three cases in the paired emitter test
`zorphy/test/emission/json_pointer_emitter_test.dart` BEFORE any production
change, on the unfixed tree:

- `nested delegation matches the aliased wireName, not the field name (#1553)`
- `nested delegation escapes a wireName with / and ~ per RFC 6901 (#1553)`
- `executed: resolvePath resolves an aliased nested wireName end to end (#1553)`
  (renders the emitter's own constants + methods into a standalone library and
  executes it via a cached AOT exe, so the fix is proven behaviourally, not just
  by text)

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/json_pointer_emitter_test.dart -n "1553"`
  → `00:03 +0 -3: Some tests failed.`
  - `Expected: contains 'pointer.startsWith('/shipping_address/')'`
  - `Actual: ... if (pointer.startsWith('/addr/')) ...`   (the bug: field name, not wire name)
  - `Expected: contains 'pointer.startsWith('/a~1b~0c/')'`
  - `Actual: ... pointer.startsWith('/a/b~c/') ...`   (unescaped wire name in the guard)
  - `Expected: <0>` / generated resolver printed `RESULT_NULL` for
    `/shipping_address/street`   (the behavioural reproduction)

Real-package reproduction (built from the emitted resolver): the generated
`Doc.resolvePath` guarded on `/addr/` while `addrPointer` was `/shipping_address`,
so the nested pointer returned `null`.

**GREEN step.** `zorphy/lib/src/emission/json_pointer_emitter.dart`:
- added `_escapePointerToken` (RFC 6901: `~`→`~0`, `/`→`~1`, `~` first);
- the nested-delegation guard now tests
  `pointer.startsWith('/<_escapePointerToken(field.wireName)>/')`;
- `pointerConstFields` emits the constant with the same escaped wire name, so
  the guard, the lens `path:` and the switch arm all agree.

**GREEN evidence (same command):**

- `cd zorphy && dart test test/emission/json_pointer_emitter_test.dart -n "1553"`
  → `00:03 +3: All tests passed!`
- full mirror file: `00:03 +9: All tests passed!` (6 pre-existing + 3 new)
- caller slices: runtime pair `13/13`, emission pair (intent+patch) `29/29`,
  e2e generation `test/generation/issue_230_v3_lenses_e2e_test.dart` green.
- `dart analyze --fatal-warnings` on the two touched files: `No issues found!`
  (the repo-wide infos/errors are pre-existing `example/` ungenerated-fixture
  errors, untouched by this change).
