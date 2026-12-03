# Feature Specification: Kill-Set Non-Regression Guard

**Feature Branch**: `562-kill-set-non-regression`

**Created**: 2026-12-03

**Status**: Draft

**Input**: User description: "Add a rule that blocks reducing the kill set — a PR that deletes or weakens the tests covering a scoped production file must fail, so mutation coverage can never be silently lowered to make the gate pass."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A PR that weakens coverage is blocked (Priority: P1)

A maintainer opens a pull request that removes or weakens the tests covering a
production file whose mutation coverage is already enforced. Before this feature,
such a change could pass if the remaining tests happened to keep the survivor count
at zero, or could fail with an opaque message that does not say what was lost. With
this feature, the merge gate stops the pull request and names the exact file whose
coverage was reduced, together with how much coverage was removed.

**Why this priority**: This is the whole point of the feature — preventing a silent
reduction of mutation coverage. Without it, the gate can be satisfied by deleting the
very tests that make it meaningful.

**Independent Test**: Open a pull request that deletes assertions from one scoped
file's kill set while leaving the production file unchanged; the gate must fail and
identify that file and the lost coverage. Reverting the deletion must make the gate
pass.

**Acceptance Scenarios**:

1. **Given** a scoped production file with an enforced kill set, **When** a pull
   request reduces that file's kill-set assertions, **Then** the gate fails and names
   the file and the before/after coverage.
2. **Given** the same pull request with the kill-set reduction reverted, **When** the
   gate runs again, **Then** it passes.
3. **Given** a pull request that only ADDS tests or strengthens a kill set, **When**
   the gate runs, **Then** it passes without a coverage-reduction finding.

---

### User Story 2 - A legitimate equivalent-mutant simplification still passes (Priority: P2)

Sometimes a surviving mutant is provably equivalent and is removed by a
behavior-preserving simplification of the production file, which also lowers that
file's total mutant count. A maintainer must be able to land such a change without
the guard blocking it, because no real coverage was lost — the file simply has fewer
mutants to kill.

**Why this priority**: Without this escape, the guard would block the established
equivalent-mutant workflow and force allowlists, which the project forbids.

**Independent Test**: Submit a change that simplifies a scoped production file so its
mutant total drops and its kill set shrinks proportionally; the gate must pass and
report the file as a documented simplification rather than a regression.

**Acceptance Scenarios**:

1. **Given** a behavior-preserving production simplification that lowers a scoped
   file's mutant total, **When** the gate runs, **Then** it passes and records the
   file as a simplification, not a regression.
2. **Given** a change where the mutant total is unchanged but the kill set shrinks,
   **When** the gate runs, **Then** it fails as a regression (no simplification
   credit).

---

### User Story 3 - Zero-mutant and accounting files are handled (Priority: P3)

Some scoped files legitimately produce zero mutants (barrels, enums, accounting
rows). The guard must not invent a regression for these files, and must still detect
if a file that previously had killed mutants drops to zero killed.

**Why this priority**: These files are part of the inventory and would otherwise
create false positives that erode trust in the guard.

**Independent Test**: Run the gate on a change touching only a zero-mutant scoped
file; it must pass. Run it on a change that drops a previously-covered file to zero
killed mutants; it must fail.

**Acceptance Scenarios**:

1. **Given** a scoped file that generates zero mutants, **When** the gate runs,
   **Then** it passes with no finding.
2. **Given** a scoped file that previously had killed mutants, **When** a change
   drops its killed count to zero, **Then** the gate fails and names the file.

---

### Edge Cases

- A pull request that renames or moves a scoped production file: the guard compares
  coverage by file identity and does not treat a rename-plus-unchanged-coverage as a
  regression.
- A pull request that adds a brand-new scoped file with its own kill set: there is no
  baseline, so the guard records the new file's coverage without a regression finding.
- A pull request that reduces coverage in one file while increasing it in another:
  the guard fails on the regressed file; gains elsewhere do not offset a loss.
- A missing or unreadable coverage report for a touched scoped file: the guard fails
  closed (treats it as a gap), never assumes coverage.
- A change that only touches non-scoped files (documentation, tooling): the guard has
  nothing to compare and passes.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST determine, for every scoped production file a pull
  request touches, the mutation coverage on the base revision and on the pull request
  revision.
- **FR-002**: The system MUST fail the merge gate when a touched scoped file's killed
  mutant count decreases from base to pull request, unless the file qualifies as a
  documented behavior-preserving simplification under FR-005.
- **FR-003**: The system MUST fail the merge gate when a touched scoped file's
  kill-set assertion count decreases from base to pull request without a corresponding
  drop in that file's mutant total.
- **FR-004**: The failure MUST name each offending file and state the before and after
  coverage counts, so a reviewer can see exactly what was lost.
- **FR-005**: The system MUST treat a change as a permitted simplification when the
  touched scoped file's mutant total decreases and its kill set shrinks proportionally,
  and MUST report it as a simplification rather than a regression.
- **FR-006**: The system MUST NOT report a regression for a scoped file that generates
  zero mutants on both base and pull request.
- **FR-007**: The system MUST fail closed when a required coverage report for a
  touched scoped file is missing, stale, or unreadable.
- **FR-008**: The system MUST base its verdict only on deterministic structural
  evidence (per-file counts and file identity), never on wall-clock timing or
  host load.
- **FR-009**: The system MUST NOT use an allowlist or per-file exemption to suppress a
  genuine coverage reduction; the only permitted non-regression path is the
  simplification case in FR-005.
- **FR-010**: The system MUST pass a pull request that only adds or strengthens
  coverage, or that touches only non-scoped files.

### Key Entities *(include if feature involves data)*

- **Scoped production file**: A handwritten production source file whose mutation
  coverage is enforced; identified by its repository path.
- **Kill set**: The tests that exercise a scoped production file and are expected to
  kill its mutants; measured by assertion/test count and by killed-mutant count.
- **Coverage report**: The per-file mutation result (killed, undetected, timeout,
  not-covered, total) produced for a revision.
- **Baseline comparison**: The pairing of a scoped file's base-revision coverage with
  its pull-request-revision coverage.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of pull requests that reduce a scoped file's kill-set assertions
  are blocked, with the offending file named.
- **SC-002**: A reviewer can identify the regressed file and the amount of lost
  coverage from the gate message alone, without opening the diff.
- **SC-003**: 0 false-positive regressions on pull requests that only add or
  strengthen coverage, or that touch only zero-mutant scoped files.
- **SC-004**: A documented equivalent-mutant simplification lands without being
  flagged as a regression in 100% of cases.
- **SC-005**: The guard reaches the same verdict on repeated runs over the same
  revisions (deterministic), with no dependence on timing.

## Assumptions

- The project already produces a per-file mutation coverage report for the base and
  pull-request revisions; the guard consumes that report rather than re-deriving it.
- "Scoped production file" is defined by the existing mutation scope manifest; the
  guard reuses that definition rather than introducing a new one.
- The guard runs as part of the existing merge-gate checks, so a failure blocks merge
  the same way the current mutation gate does.
- The equivalent-mutant simplification path is the only accepted reason for a
  proportional kill-set reduction; all other reductions are regressions.
- The guard is deterministic and host-independent, matching the project's rule that
  CI asserts structural invariants only.
