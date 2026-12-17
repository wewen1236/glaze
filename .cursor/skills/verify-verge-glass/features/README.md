# Verge Glass verification map

This directory is the maintained source for verifying the user-facing behavior of Verge Glass. Read this index before driving the app, then follow the matching feature file as the recipe.

## Baseline preconditions

- Build `dist/Verge Glass.app` with `bash scripts/build-app.sh` whenever Rust or Swift sources changed.
- Choose a unique `RUN_ID` and keep all disposable state in `/tmp/verge-glass-verify-$RUN_ID` via `VERGE_GLASS_DATA_DIR`.
- Seed the disposable directory with `control-verge seed --run-id "$RUN_ID"`.
- Launch the isolated app with `control-verge launch --run-id "$RUN_ID"`.
- Run `control-verge doctor --run-id "$RUN_ID"` and require `codesign: OK`, `process: ALIVE`, `app_lock: HELD`, and `settings: PRESENT`.
- Never drive an instance running against `~/Library/Application Support/Verge Glass`.

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Prefer stable SwiftUI accessibility identifiers (`proxy-toggle-button`, `mode-picker`, `mode-rule`, `nav-overview`, `page-header-title`, `copy-shell-proxy-button`) and exact CLI/harness commands over screen coordinates.
- Treat every command as literal; keep quoted names and flags unchanged.
- Never toggle real macOS `networksetup` system proxy in automated runs; verify proxy control through the stubbed `SystemProxyBackend` engine seam.
- Always run `control-verge cleanup --run-id "$RUN_ID"` after each run (even failed runs). Do not remove `.verify-artifacts/$RUN_ID/`.

## Proof and skip reporting

- Capture the action and resulting observable state, not just a bare exit code.
- CLI and seam proofs must record timestamp, exact command, stdout/stderr, and exit code.
- Confirm `.verify-artifacts/$RUN_ID/` files remain intact after cleanup.
- Report any unreachable GUI/OS step (for example missing macOS Accessibility or Screen Recording permission) with the exact attempted command and unmet precondition; never claim a skipped path as verified.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, followed by exactly four H2 sections in order:

1. `Sub-features`
2. `How to get to it (user POV)`
3. `Driving it with control-verge`
4. `Gotchas`

## Features

- [Open-source hygiene & single-layer toolbar](./oss-hygiene.md) covers zero personal/private leftovers, zero hardcoded home paths, and single-layer macOS 26 toolbar enforcement.
- [Proxy lifecycle & loopback forwarding](./proxy-lifecycle.md) covers packaged Mihomo startup, busy-port auto-fallback, mode switching, rules query, and HTTP/SOCKS5 forwarding.
- [Single-instance advisory lock](./single-instance-lock.md) covers `app.lock` enforcement preventing dual-launch conflicts across Verge Glass instances.
- [Overview dashboard & Liquid Glass shell](./overview-dashboard.md) covers macOS 26 native `NavigationSplitView`, frameless content header, single-layer segmented mode control, 60fps traffic canvas, and equal-height System Proxy / Terminal Proxy cards.
- [C-ABI engine seam contract](./seam-verification.md) covers panic/null FFI safety, settings defaults compatibility, background image/contrast invariants, and monotonic revision-sliced MVU updates.
