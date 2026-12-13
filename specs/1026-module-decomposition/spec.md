# 1026 — decompose the nine monoliths to <= 350 LOC modules

Issue: https://github.com/arrrrny/zorphy/issues/1026 (ZRP-38-02)

Every named > 1,000-LOC source is split into `part` files of one library, so
private names stay shared while each file stays small. The split keeps the
public API in place: class statics stay on their class, public instance methods
move to public extensions (a private extension is not applicable outside its
library), and private statics become top-level functions in parts.

The ceiling is enforced by `zorphy/test/release/module_size_test.dart`: every
module of the nine is asserted at most 350 lines. Its RED on `origin/master`
(13 oversized files) and GREEN here are recorded in `tdd/cycle-log.md`.

The mutation-backlog half of the issue is tracked in the same log as it lands.
