# C-ABI engine seam contract

C-ABI engine seam contract ensures the Rust static library boundary safely contains panics and malformed inputs, loads minimal `settings.json` files with safe defaults, enforces background parameter clamping and contrast invariants, and advances per-slice snapshot revisions monotonically so high-frequency telemetry ticks never jitter unrelated UI pages.

## Sub-features

- `ffi-null-safety` rejects null pointers and malformed Action JSON without panicking or aborting across FFI.
- `settings-defaults-compat` loads minimal `settings.json` files lacking newer Glaze fields with safe defaults (`log_level: "warning"`, `appearance: "system"`, `accent: "blue"`, `dock_policy: "regular"`).
- `revision-slicing` advances `revisions.telemetry` on 250ms polls while leaving `revisions.settings` untouched.
- `background-and-contrast` copies custom wallpapers into private storage, clamps blur/scrim/opacity bounds, and asserts WCAG contrast floors.

## How to get to it (user POV)

- Transparent to end users on every launch, configuration read, background change, and live telemetry poll in `Glaze.app`.
- Directly exercisable at the highest Rust boundary via `control-glaze seam-test`.

## Driving it with control-glaze

Preconditions:

- Rust toolchain (`cargo`) is available on `PATH` or under a repo-relative `.local/cargo` directory.
- Bundled Mihomo binary exists for integration seam assertions.

- **Execute C-ABI engine seam suite.** Run `.cursor/skills/verify-glaze/scripts/control-glaze seam-test --artifact ".verify-artifacts/$RUN_ID/seam-verification/cargo-test.txt"`. Exit code is `0`; all 7 seam tests report `ok`.

## Gotchas

- `control-glaze seam-test` automatically uses `--offline` when falling back to a repo-relative `.local/cargo` toolchain, and passes `GLAZE_MIHOMO` pointed at the bundled binary inside `dist/Glaze.app`.
- `engine_seam_start_stop_port_fallback_and_revisions` spawns a real Mihomo subprocess on an isolated temporary directory and binds loopback ports.
