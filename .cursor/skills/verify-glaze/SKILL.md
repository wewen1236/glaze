---
name: verify-glaze
description: "Verify Glaze (dist/Glaze.app) in an isolated GLAZE_DATA_DIR without touching live user state or macOS system proxy settings."
---

# Verify Glaze

Operational guardrails (not enforceable by static lint):
- Never drive an instance against `~/Library/Application Support/Glaze`, never mutate real macOS `networksetup`, and never `pkill`/`killall` `Glaze` or `mihomo` (may kill the operator's active proxy).
- Always finish with `cleanup` (even on failure); it kills only the recorded PID and preserves `.verify-artifacts/$RUN_ID/`.
- If macOS Accessibility or Screen Recording permission blocks interactive GUI clicks/screenshots, report that step as skipped with the unmet OS precondition rather than claiming it passed.

Run `.cursor/skills/verify-glaze/scripts/control-glaze` (run with no args for subcommand help):

```bash
export RUN_ID="verify-$(date +%s)-$$"
export ARTIFACTS=".verify-artifacts/$RUN_ID"
CONTROL=".cursor/skills/verify-glaze/scripts/control-glaze"

"$CONTROL" seed --run-id "$RUN_ID"
"$CONTROL" launch --run-id "$RUN_ID"
"$CONTROL" doctor --run-id "$RUN_ID"
"$CONTROL" oss-hygiene --artifact "$ARTIFACTS/oss-hygiene/hygiene.txt"
"$CONTROL" self-test   --artifact "$ARTIFACTS/proxy-lifecycle/self-test.txt"
"$CONTROL" seam-test   --artifact "$ARTIFACTS/seam-verification/cargo-test.txt"
"$CONTROL" lock-proof  --run-id "$RUN_ID" --artifact "$ARTIFACTS/single-instance-lock/lock-proof.txt"
"$CONTROL" ui-proof    --run-id "$RUN_ID" --artifact "$ARTIFACTS/overview-dashboard/ui-proof.txt"
"$CONTROL" cleanup     --run-id "$RUN_ID"
```
