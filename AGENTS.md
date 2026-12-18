# Glaze Agent Guide

## Verification Commands
- `bash scripts/check.sh` — static lints, Rust behavior/invariant tests, and SwiftUI chart/rate invariants (run before committing).
- `bash scripts/build-app.sh` — builds and ad-hoc signs `dist/Glaze.app`.

## Operational & Scope Guardrails (Not Mechanically Enforced)
- **Live session safety:** Never drive `~/Library/Application Support/Glaze`, mutate live macOS `networksetup`, or `pkill` `Glaze`/`mihomo`; isolate runs via `GLAZE_DATA_DIR=/tmp/...` or `.cursor/skills/verify-glaze/SKILL.md`.
- **Product boundaries:** Apple Silicon macOS 26+ only; strictly user-space (no TUN/sudo/helper daemon, no Mac App Store sandbox, no JS mixin engine, no cloud sync).
- **Inline lint exceptions:** Only on the offending line:
  `// glaze-lint:allow(<rule>) reason="..." expires=YYYY-MM-DD approved=<human>`
