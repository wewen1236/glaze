# C-ABI engine seam contract

C-ABI engine seam contract ensures the Rust static library boundary safely contains panics and malformed inputs, loads legacy Rust Clash settings without data loss, and advances per-slice snapshot revisions monotonically so telemetry ticks never jitter unrelated UI pages.

## Sub-features

- `ffi-null-safety` rejects null pointers and malformed Action JSON without panicking or aborting across FFI.
- `legacy-settings-compat` loads legacy `settings.json` files lacking newer Verge Glass fields with safe defaults (`log_level: "warning"`, `appearance: "system"`, `accent: "blue"`, `dock_policy: "regular"`).
- `revision-slicing` advances `revisions.telemetry` on 1 Hz polls while leaving `revisions.settings` untouched.

## How to get to it (user POV)

- Transparent to end users on every launch, configuration read, and 1 Hz telemetry poll in `Verge Glass.app`.
- Directly exercisable at the highest Rust boundary via `control-verge seam-test`.

## Driving it with control-verge

Preconditions:

- Local Rust toolchain is available under `/Users/mac/Rust_Clash/.local/cargo` and `.local/rustup`.
- Bundled Mihomo binary exists for integration seam assertions.

- **Execute C-ABI engine seam suite.** Run `.cursor/skills/verify-verge-glass/scripts/control-verge seam-test --artifact ".verify-artifacts/$RUN_ID/seam-verification/cargo-test.txt"`. Exit code is `0`; all 4 seam tests (`ffi_handles_null_and_bad_json_safely`, `legacy_settings_load_with_new_defaults`, `advisory_lock_blocks_second_instance`, `engine_seam_start_stop_port_fallback_and_revisions`) report `ok`.

## Gotchas

- `cargo test` must run with `--offline` using the workspace's local `CARGO_HOME` and `RUSTUP_HOME` so verification never depends on outbound crates.io access.
- `engine_seam_start_stop_port_fallback_and_revisions` spawns a real Mihomo subprocess on an isolated temporary directory and binds loopback ports.
