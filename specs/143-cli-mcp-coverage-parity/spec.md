# Feature Specification: CLI/MCP Tool Coverage Parity

**Feature Branch**: `feat/cli-mcp-coverage-parity`

**Created**: 2026-11-29

**Status**: Draft

**Input**: User description: "Close the CLI/MCP coverage gap in zorphy: every CLI command must have an equivalent MCP tool and every tool (CLI and MCP) must have tests."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Every tool is proven by a test (Priority: P1)

An agent or developer wiring zorphy into an editor or an agent runtime can trust that
each advertised tool actually does what its description says, because each one is
exercised by an automated test that drives the real server the way a client does.

**Why this priority**: Two of the four MCP tools (`create_enum`, `list_entities`) have
never been executed by a test. They are the cheapest gap to close and the one that
makes every later claim about the surface verifiable.

**Independent Test**: Run the MCP test suite; each tool name in the server's `tools/list`
maps to at least one passing test that spawns the server and asserts the observable
result.

**Acceptance Scenarios**:

1. **Given** the MCP server, **When** a client calls `create_enum`, **Then** the enum
   file and its `index.dart` barrel are written and the call reports the created name.
2. **Given** a project with entities and enums, **When** a client calls
   `list_entities`, **Then** both are listed.
3. **Given** an unknown tool name, **When** a client calls it, **Then** the server
   answers with an error instead of silently succeeding.

---

### User Story 2 - Every CLI capability has an MCP equivalent (Priority: P2)

An agent that can only speak MCP is no longer second-class: the actions a developer
performs from the shell (quick-create, generate, validate, diagnose, scaffold from JSON)
are reachable through tools with the same effect and the same vocabulary.

**Why this priority**: This is the actual parity gap. Without it, an agent cannot
finish a task that a human can, which is the reason the MCP surface exists.

**Independent Test**: For each in-scope CLI command, call the mapped MCP tool in a
scratch project and assert the same observable outcome the CLI produces.

**Acceptance Scenarios**:

1. **Given** a scratch project, **When** the agent asks for a quick entity, **Then** the
   same minimal entity the CLI's quick-create writes appears.
2. **Given** a scratch project, **When** the agent asks for generation, **Then** the
   generated part is produced and the call reports success or the analyzer's complaint.
3. **Given** a project with an invalid entity, **When** the agent validates, **Then** the
   problems are reported in the tool result.
4. **Given** a JSON description of an entity, **When** the agent scaffolds from it,
   **Then** the entity is created with the described fields.

---

### User Story 3 - Long-running and machine-mutating commands stay out (Priority: P3)

A reviewer can see, in the tool catalog itself, which capabilities are deliberately not
exposed and why, so the absence of a "watch" or "self-update" tool reads as a decision
rather than an oversight.

**Why this priority**: Parity must not mean "expose everything". A blocking watch loop
or a self-update that replaces the running binary are poor MCP citizens; naming them as
out of scope keeps the surface honest.

**Independent Test**: The tool catalog and its documentation list the excluded commands
with a one-line reason, and no test expects them.

**Acceptance Scenarios**:

1. **Given** the tool catalog, **When** it is listed, **Then** the excluded commands are
   absent and their reason is documented.

---

### Edge Cases

- A tool called with a missing required argument (no name, no fields) fails with a
  message naming the argument, not an unhandled exception.
- A tool called outside a project root (no `pubspec.yaml`) reports the missing project
  instead of writing into an arbitrary directory.
- `build` invoked while generated parts are already current is idempotent and reports
  success without rewriting unrelated files.
- `validate` on a clean project reports no problems and exits successfully.
- Two calls in the same session (create then add-field then list) observe each other's
  writes — the server keeps no stale cache.
- An entity name that snake-cases onto an existing directory is reported, not silently
  merged.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The MCP server MUST expose a tool for every in-scope CLI capability:
  quick-create, generate, validate, diagnose, and scaffold-from-JSON, alongside the
  existing create-entity, create-enum, add-field and list tools.
- **FR-002**: Every tool the server advertises MUST be exercised by at least one
  automated test that drives the real server the way a client does.
- **FR-003**: Each new tool MUST produce the same observable outcome as its CLI
  counterpart for the same inputs.
- **FR-004**: Tool failures MUST be reported in the tool result (a message naming the
  problem), never as a dropped connection or a silent success.
- **FR-005**: The existing tool names and their accepted arguments MUST keep working;
  the change is additive.
- **FR-006**: Tests MUST be written red-first: a failing test for each behavior exists
  and is recorded before the behavior is implemented.
- **FR-007**: Commands that block (watch) or replace the running tool (self-update) MUST
  remain out of the MCP surface, with the reason recorded in the catalog.
- **FR-008**: The work MUST land as one pull request carrying the tools, their tests and
  the catalog documentation.

### Key Entities *(include if feature involves data)*

- **Tool catalog**: the server's advertised tool list — name, description, accepted
  arguments, and the CLI command each tool mirrors.
- **Scratch project**: the throwaway directory a test scaffolds into, standing in for a
  real consumer project.
- **Tool result**: the structured answer a client receives — either the created/updated
  artifact description or a message naming the failure.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Every in-scope CLI command (quick-create, create, enum, add-field, list,
  generate, from-JSON, validate, doctor) has exactly one MCP tool that mirrors it.
- **SC-002**: 100% of the tools the server advertises are covered by a passing test —
  zero untested tools.
- **SC-003**: A client that only speaks MCP can complete the same end-to-end journey as a
  shell user: create an entity, add a field, generate, validate.
- **SC-004**: No tool call leaves the project in a state where the analyzer reports an
  error caused by the tool's own output.
- **SC-005**: The whole test suite stays green with the new tests included, in one pull
  request.

## Assumptions

- The in-scope set is the CLI's project-facing commands; `watch` (blocking) and
  `self-update` (replaces the running binary) are deliberately excluded.
- The MCP server remains a scaffolding/authoring surface; it does not replace the
  generator or the build system.
- Tool names follow the existing snake_case convention (`create_entity`, `add_field`).
- Tests drive the real server process over its stdio protocol rather than calling
  internal functions, so a client-visible regression cannot hide behind a unit test.
- One pull request is the deliverable; the repository's review pipeline owns the merge.