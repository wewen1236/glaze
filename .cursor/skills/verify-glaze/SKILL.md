---
name: verify-glaze
description: "Verify Glaze (macOS 26 native SwiftUI Liquid Glass desktop proxy client + Rust C-ABI Mihomo core) by launching an isolated instance with a disposable data directory, driving core proxy/lock/UI/hygiene journeys, and capturing durable proof artifacts. Reach for this skill after changing rust-core, FFI contracts, SwiftUI views, or packaging scripts."
---

# Verify Glaze

Use this skill to prove user-facing behavior of **Glaze** (`dist/Glaze.app`) without touching the user's real `~/Library/Application Support/Glaze` profiles, active proxy session, or macOS system proxy settings.

Read [`features/README.md`](./features/README.md) before driving a feature, then follow the matching feature recipe.

## Isolation Contract

- Never drive an instance running against `~/Library/Application Support/Glaze`.
- Always pass a unique `--run-id <id>` (for example `RUN_ID=$(date +%s)-$$`) to `control-glaze`.
- Disposable state lives exclusively under `/tmp/glaze-verify-$RUN_ID` via `GLAZE_DATA_DIR`.
- Proof artifacts live under `.verify-artifacts/$RUN_ID/` inside `glaze/` and **must survive cleanup**.

## Launch

Ensure the helper is on `PATH` or invoke it by relative path from `glaze/`:

```bash
export RUN_ID="verify-$(date +%s)-$$"
export ARTIFACTS=".verify-artifacts/$RUN_ID"
CONTROL=".cursor/skills/verify-glaze/scripts/control-glaze"

"$CONTROL" seed --run-id "$RUN_ID"
"$CONTROL" launch --run-id "$RUN_ID"
```

What Launch does:
1. Creates an isolated `0700` data directory `/tmp/glaze-verify-$RUN_ID` seeded with a valid local Mihomo profile (`Verify Seed`, preferred port `27890`, `auto_start: false`).
2. Builds `dist/Glaze.app` via `scripts/build-app.sh` if the bundle binary is absent.
3. Starts `dist/Glaze.app/Contents/MacOS/Glaze` with `GLAZE_DATA_DIR` and `GLAZE_MIHOMO` pointed at the disposable dir and bundled Mihomo binary, recording the exact spawned PID in `/tmp/glaze-verify-$RUN_ID/pid`.
4. Waits until the process stays alive and acquires an exclusive `flock` on `/tmp/glaze-verify-$RUN_ID/app.lock` (proving SwiftUI launched, Rust FFI initialized, settings loaded, and the worker thread started).

## Doctor

Run this read-only check before driving any feature or whenever anything looks wrong:

```bash
"$CONTROL" doctor --run-id "$RUN_ID"
```

Doctor passes only when ALL four checks succeed:
- `codesign --verify --deep --strict "dist/Glaze.app"` is `OK`.
- The recorded PID from `/tmp/glaze-verify-$RUN_ID/pid` is alive.
- `/tmp/glaze-verify-$RUN_ID/app.lock` is actively held (non-blocking exclusive `flock` fails with `EWOULDBLOCK`).
- `/tmp/glaze-verify-$RUN_ID/settings.json` is present.

## Drive

Drive mapped journeys through `control-glaze`:

- **Open-source hygiene & single-layer toolbar invariant gate:**
  ```bash
  "$CONTROL" oss-hygiene --artifact "$ARTIFACTS/oss-hygiene/hygiene.txt"
  ```
- **Packaged end-to-end proxy & Mihomo API verification (`--self-test`):**
  ```bash
  "$CONTROL" self-test --artifact "$ARTIFACTS/proxy-lifecycle/self-test.txt"
  ```
- **Rust C-ABI engine seam verification (lock contention, null/bad JSON FFI safety, schema defaults, busy-port fallback, revision-slice monotonicity, background clamping & WCAG contrast):**
  ```bash
  "$CONTROL" seam-test --artifact "$ARTIFACTS/seam-verification/cargo-test.txt"
  ```
- **Single-instance `app.lock` contention proof against the live running app:**
  ```bash
  "$CONTROL" lock-proof --run-id "$RUN_ID" --artifact "$ARTIFACTS/single-instance-lock/lock-proof.txt"
  ```
- **Live macOS GUI process & runtime diagnostics proof:**
  ```bash
  "$CONTROL" ui-proof --run-id "$RUN_ID" --artifact "$ARTIFACTS/overview-dashboard/ui-proof.txt"
  ```

For interactive GUI clicking/screenshots on macOS when Accessibility & Screen Recording permissions are granted, inspect `Glaze` accessibility identifiers (`nav-overview`, `nav-nodes`, `nav-profiles`, `nav-rules`, `nav-connections`, `nav-logs`, `nav-settings`, `page-header-title`, `mode-picker`, `mode-rule`, `mode-global`, `mode-direct`, `proxy-status-title`, `proxy-endpoint-label`, `proxy-toggle-button`, `copy-shell-proxy-button`) rather than pixel coordinates.

## Evidence

Store all evidence under `.verify-artifacts/$RUN_ID/<feature-id>/`.

Proof standards:
- Exercise the real packaged binary and real C-ABI seam, never test-only backdoors.
- Capture both the action invoked (exact command, `run_id`, timestamp) and the observable result (stdout, stderr, exit code, side effects such as `app.lock` contention or forwarded bytes).
- Never mutate real user macOS system proxy (`networksetup`) during automated verification; use the stubbed `SystemProxyBackend` seam in `seam-test` and loopback-only `--self-test`.
- After `cleanup`, verify the proof files under `.verify-artifacts/$RUN_ID/` still exist and are non-empty.

## Cleanup

Always run cleanup at the end of every run — including failed iterations:

```bash
"$CONTROL" cleanup --run-id "$RUN_ID"
```

Cleanup rules:
- Sends `SIGTERM` (then `SIGKILL` only if still alive after 3s) **strictly to the exact PID recorded in `/tmp/glaze-verify-$RUN_ID/pid`** — never kills by process name (`pkill`/`killall`), so the user's own running proxy session is never harmed.
- Deletes `/tmp/glaze-verify-$RUN_ID`.
- **Never deletes `.verify-artifacts/$RUN_ID/`**.

## Helpers

- [`.cursor/skills/verify-glaze/scripts/control-glaze`](./scripts/control-glaze) — executable harness supporting `seed`, `launch`, `doctor`, `oss-hygiene`, `self-test`, `seam-test`, `lock-proof`, `ui-proof`, and `cleanup`.
