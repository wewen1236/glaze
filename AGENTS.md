# Glaze Agent Guide

Glaze is an Apple Silicon macOS 26 (Tahoe) native SwiftUI Liquid Glass proxy client backed by a Rust C-ABI static library (`rust-core/`) managing a bundled Mihomo core.

Run the canonical check command locally before committing (the same static checks run in `.github/workflows/ci.yml`):

```bash
bash scripts/check.sh
```

## Rules & Enforcement

| Rule | Enforced by |
| :--- | :--- |
| Keep app version solely in `rust-core/Cargo.toml` (never hardcode in `build-app.sh` or let `Cargo.lock` drift) | Architecture (`scripts/build-app.sh` reads `Cargo.toml`) + `scripts/check.sh` (`single-version-source`) |
| Never expose private exit proxy names into UI chrome | Type system (`StatusSlice.exit_proxy_configured: bool` in `rust-core/src/worker.rs` & `swift-app/Sources/Bridge.swift`) |
| Keep repo free of personal strings and hardcoded `/Users/<name>/` paths | `scripts/check.sh` (`no-private-strings`) |
| Never enter Mihomo `GLOBAL` mode stuck on `DIRECT` | Architecture (`Core::start` & `Core::mode` in `rust-core/src/core.rs`) + behavior test `global_mode_auto_selects_active_proxy_group_instead_of_direct` in `rust-core/src/lib.rs` |
| Use `@ViewState` instead of `@State` in SwiftUI views (CommandLineTools lacks `SwiftUIMacros`) | `scripts/check.sh` (`no-raw-state-macro`) + `swiftc` build in `scripts/build-app.sh` |
| Never pass `value:` to `.contentTransition(.numericText(...))` (prevents `RB::Transition` cache bloat) | `scripts/check.sh` (`no-keyed-numeric-text`) |
| Every `TimelineView` must gate execution with `paused:` and cap cadence at `<= 30fps` (`minimumInterval: 1.0 / 30.0`) | `scripts/check.sh` (`bounded-timeline-cadence`) |
| Observe main window lifecycle via `MainWindowAccessor`, never `NSWindow.title == "Glaze"` | `scripts/check.sh` (`no-window-title-matching`) |
| Keep toolbar items single-layer Liquid Glass (`.sharedBackgroundVisibility(.hidden)` + `.glassEffect(.regular`) | `scripts/check.sh` (`toolbar-single-layer-glass`) |
| Use `GlazeType.*` tokens in `Theme.swift`, never `.font(.caption)` / `.font(.caption2)` | `scripts/check.sh` (`typography-floor`) |
| Keep Rust core active heap under 1 MiB and telemetry FFI delta `< 512 B` | Behavior tests `rust_core_heap_stays_under_one_megabyte_budget` & `engine_seam_start_stop_port_fallback_and_revisions` in `rust-core/src/lib.rs` |
| Keep traffic polyline monotone/zero-overshoot and rate display 1 Hz with zero unit flapping | `scripts/test-spline.sh` (invoked by `scripts/check.sh`) |

## Inline Lint Exceptions

Only add an exception on the exact offending line with a reason, expiry date, and human approver:

```swift
// glaze-lint:allow(<rule-id>) reason="why needed" expires=YYYY-MM-DD approved=<human>
```
