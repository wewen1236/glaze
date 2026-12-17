# Open-source hygiene & single-layer toolbar

Open-source hygiene ensures Verge Glass contains zero private infrastructure references, zero personal hardcoded filesystem paths, and maintains the single-layer macOS 26 toolbar invariant (no double-layered capsules or rectangular title bars).

## Sub-features

- `zero-private-strings` verifies the repository contains zero personal proxy labels, legacy client references, or hardcoded home directory paths.
- `portable-build-resolution` confirms `scripts/build-app.sh` and `control-verge` resolve Rust, Mihomo, and app icon assets dynamically without machine-specific paths.
- `single-layer-toolbar` confirms `MainView.swift` applies `.sharedBackgroundVisibility(.hidden)` on the principal `ToolbarItem` and never nests `.glassEffect(...)` inside `.toolbar { ... }`.

## How to get to it (user POV)

- Clone the repository on any Apple Silicon macOS 26 machine, inspect the top toolbar (single native segmented control + frameless bold header title), and run `bash scripts/check-oss-hygiene.sh`.

## Driving it with control-verge

Preconditions:

- None beyond a checked-out `verge-glass/` workspace.

- **Run the OSS hygiene gate.** Run `.cursor/skills/verify-verge-glass/scripts/control-verge oss-hygiene --artifact ".verify-artifacts/$RUN_ID/oss-hygiene/hygiene.txt"`. Exit code is `0`; output confirms zero prohibited strings/paths and passes the single-layer toolbar invariant.

## Gotchas

- Never add machine-specific `/Users/<name>/...` paths into scripts, Rust fallbacks, docs, or verification skill files; prefer `PATH`, environment variables (`MIHOMO_BIN`, `CARGO_HOME`), or repo-relative paths.
- Never place `.glassEffect(...)` inside a macOS 26 `ToolbarItem` without hiding its shared platter; prefer native segmented `Picker` with `.sharedBackgroundVisibility(.hidden)`.
