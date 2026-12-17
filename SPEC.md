# Verge Glass — Specification

## Problem Statement

The current desktop proxy client built on an immediate-mode cross-platform GUI (`egui`) has a reliable Rust/Mihomo core, but its user experience and visual quality fall short of a daily-driver macOS application:

- Hand-drawn visual effects cannot replicate native macOS 26 Liquid Glass materials, vibrancy, typography, or accessibility behavior, making the interface feel artificial and rough.
- The interface lacks core daily workflows expected from mature open-source Clash clients (such as Clash Verge Rev): there is no rule inspector, no dedicated settings surface, no YAML viewing/editing or profile renaming, and kernel logs are effectively blank because log level is hardcoded to `error`.
- Closing the main window terminates the proxy and exits the app instead of remaining resident in the macOS menu bar for quick mode and node switching.
- High-frequency telemetry updates currently clone and redraw the entire application state, creating visual instability and unnecessary UI invalidation.

## Solution

Build **Verge Glass** in an isolated workspace directory (removing the discarded `liquid-clash` prototype) using a **Core–Shell Architecture**:

- Compile the Rust backend into a panic-safe **C-ABI `staticlib`** that owns configuration persistence, Mihomo data-plane lifecycle, system proxy mutation with crash-safe rollback, residential exit switching, and shared advisory process locking with the legacy client.
- Build a thin, native **macOS 26 SwiftUI retained-mode shell** as the control plane, communicating with the Rust core via a **unidirectional Model–Update–View (MVU) state-action loop** with revision-sliced state snapshots.
- Strictly enforce Apple macOS 26 **Navigation Layer vs. Content Layer** separation: real `.glassEffect()` Liquid Glass and **Concentric Geometry** live exclusively on the floating sidebar, toolbar capsules, and popover/overlay surfaces, while the high-density Clash Verge Rev 7-view content workspace stays crisp, opaque, and driven by **Semantic Color Tokens** and **Tabular Figures**.
- Provide full **Menu Bar residency** (`MenuBarExtra`) with configurable activation policy so closing the main window keeps proxying uninterrupted, while surfacing core crashes or OS proxy state drift immediately in the menu bar.

## User Stories

### Workspace Isolation, Data Compatibility & Process Safety
1. As a user migrating from the existing Codex Rust Clash client, I want the new application to live in its own clean directory and remove the discarded prototype folder, so that the new codebase never mixes with or corrupts the original client files.
2. As an existing user, I want Verge Glass to read my existing application data directory automatically, so that all my saved Lightsail profiles, SSH tunnel configurations, subscriptions, and residential exit settings work immediately without re-importing.
3. As a macOS user, I want Verge Glass to share the same advisory exclusive process lock as the original Rust Clash app, so that accidentally launching both clients simultaneously is blocked with a clear notice rather than corrupting settings or fighting over macOS system proxy settings.
4. As a user, I want the application to persist a system-proxy rollback snapshot before modifying macOS network settings and restore it automatically on startup after an unexpected crash, so that a crash never leaves my Mac unable to connect to the internet.
5. As a user, I want quitting the application (`⌘Q` or Menu Bar Quit) to gracefully restore macOS system proxy settings and terminate the Mihomo core, so that no orphaned proxy process or stale proxy configuration remains behind.
6. As a user, I want any unexpected Rust error across the native bridge to be safely contained and surfaced as a UI error message, so that backend faults never abort or crash the SwiftUI application.

### macOS 26 Native Liquid Glass & Visual Design
7. As a macOS 26 user, I want the navigation sidebar, floating toolbar controls, and popover surfaces to use genuine system `.glassEffect()` Liquid Glass and concentric corner geometry, so that the app looks and behaves like a first-party macOS 26 application.
8. As a reader scanning dense proxy telemetry, I want all main content surfaces (dashboard cards, node grids, rule lists, connection tables, and log console) to remain opaque and high-contrast rather than translucent glass-on-glass, so that text and metrics are effortlessly legible at all times.
9. As a macOS user, I want the interface to follow system Light/Dark appearance automatically by default via semantic color tokens, so that it adapts seamlessly to my Mac's theme and accessibility settings (including Reduce Transparency and Increase Contrast).
10. As a user who prefers visual personalization, I want to override appearance (Follow System / Light / Dark) and choose from curated system accent colors in Settings, so that the app matches my personal aesthetic without losing readability.
11. As a user monitoring live network metrics, I want all download/upload rates, cumulative traffic totals, latency values, ports, and connection counts rendered with tabular figures (`monospacedDigit()`), so that rapidly updating numbers never jitter horizontally.
12. As a user switching pages or editing forms while traffic is active, I want high-frequency telemetry ticks to update only telemetry views without invalidating unrelated pages or text fields, so that typing and scrolling stay rock-solid.

### Menu Bar Residency & Window Lifecycle
13. As a daily proxy user, I want Verge Glass to stay resident in the macOS menu bar with a clear status indicator icon, so that I can see proxy health at a glance even when the main window is closed.
14. As a user, I want closing the main window to hide the window without stopping the Mihomo proxy, so that my network routing stays active cleanly in the background.
15. As a user, I want to click the menu bar icon to open a compact Liquid Glass control popover showing proxy start/stop toggle, routing mode selector (Rule / Global / Direct), live upload/download speeds, system proxy and residential exit toggles, quick node switching for the primary selector group, and buttons to open the main window or quit completely, so that routine tasks require no full window switch.
16. As a user, I want an optional setting to display real-time transfer speed next to the menu bar icon (off by default), so that I can opt into live top-bar telemetry without forcing layout churn on users who prefer a minimal icon.
17. As a user, I want to choose whether the Dock icon stays visible (`.regular` activation policy, default) or hides when the main window is closed (`.accessory`), so that I can tailor window-switching behavior to my macOS workflow.
18. As a user, I want the menu bar icon to visibly reflect an error/warning state if the Mihomo core exits unexpectedly or OS system proxy settings drift out of sync while the window is closed, so that silent background failures are noticed immediately.

### Overview Dashboard (概览)
19. As a user opening the app, I want a top status control bar showing running state, Mihomo version, active profile or residential exit name, local listening address with one-click copy, and a prominent Start/Stop button with loading feedback, so that I can control the core in one click.
20. As a user, I want a 4-column KPI metric strip displaying real-time download rate, real-time upload rate, cumulative traffic, and active connection count / active node, so that I get Clash Verge Rev-level situational awareness at a glance.
21. As a user, I want a native Swift Charts dual-series real-time traffic chart (last 60 seconds) with peak scale labeling and interactive hover crosshair readout, so that I can inspect throughput spikes cleanly.
22. As a user, I want quick-access dashboard cards for toggling macOS System Proxy (with network service selector) and toggling the Residential IP Exit, so that common switching actions are immediately reachable from Overview.
23. As a user, I want a floating Liquid Glass segmented control in the toolbar to switch routing modes (Rule / Global / Direct) from any page, with clear indication when Residential Exit overrides standard routing modes, so that I never lose track of how traffic is routed.

### Nodes Matrix (节点)
24. As a user with many proxy nodes, I want proxy groups displayed as collapsible sections containing an adaptive 3-column grid of node cards, so that I can scan and pick nodes efficiently without excessive scrolling.
25. As a user, I want to trigger concurrent delay testing for an entire proxy group with one button, so that I can benchmark all candidate servers simultaneously.
26. As a user, I want clicking a node card's body to select that node and clicking its latency badge independently to re-test that single node, so that selecting and pinging never conflict.
27. As a user, I want latencies color-coded using low-saturation semantic badges (`<150 ms` green, `150–400 ms` amber, `>400 ms` or timeout red, untested muted), so that fast and broken nodes stand out immediately.
28. As a user, I want toolbar controls to search nodes by name, sort nodes (Default / Latency / Name), hide timed-out nodes, and jump to the currently selected node, so that managing large subscriptions stays effortless.

### Profiles Vault (配置)
29. As a user, I want to import local Mihomo YAML files, add HTTPS subscriptions, add Shadowsocks 2022 nodes, and configure or replace a Residential IP Exit, so that all existing onboarding workflows remain intact.
30. As a user, I want show/hide toggles on sensitive fields (subscription URL and passwords) when adding configurations, so that I can verify pasted credentials without shoulder-surfing exposure.
31. As a user, I want to rename existing profiles and view or edit their YAML source in a modal editor with syntax and structure validation before saving, so that I can inspect or tweak rules and proxies without external editors.
32. As a user, I want to refresh HTTPS subscriptions, switch the active profile (when stopped), delete profiles with inline confirmation, and reveal the configuration directory in Finder, so that profile maintenance is complete and safe.

### Rules Inspector (规则)
33. As a user debugging routing behavior, I want a dedicated Rules page listing all active Mihomo routing rules in a compact, high-density native list showing rule type, match payload, and target policy badge, so that I can verify how domains and IPs are routed.
34. As a user with thousands of routing rules, I want real-time search filtering by rule payload, type, or target policy along with a total match counter, so that I can locate specific routing entries instantly.

### Live Connections (连接)
35. As a user monitoring network activity, I want a high-density native list of active connections displaying protocol badge (`TCP`/`UDP`), destination host or IP, matched rule, proxy chain, and per-connection download/upload volume, so that I can audit live traffic clearly.
36. As a user, I want to search connections by host/IP/rule/chain, sort by traffic volume, see aggregate active connection totals, close individual connections, or close all connections at once, so that I can terminate stuck or unwanted sessions immediately.

### Core Logs Console (日志)
37. As a user troubleshooting proxy issues, I want kernel logs to default to `warning` level instead of `error` and be configurable across `silent / error / warning / info / debug` in Settings, so that actionable warnings are visible while routine destination privacy is preserved by default.
38. As a user, I want the Logs page to provide keyword search, log-level filter pills (`All / ERROR / WARN / INFO`), level-based semantic coloring, an auto-scroll-to-bottom toggle, clear-view action, and one-click copy to clipboard, so that diagnosing core behavior is fast and comfortable.

### Settings (设置)
39. As a user, I want a dedicated Settings page organized into clear macOS preference sections covering Appearance (theme mode, accent color, menu bar speed, Dock visibility), Core & Proxy (listening port with automatic busy-port fallback notice, auto-start proxy on launch, system proxy network interface, residential exit management), Diagnostics (delay test URL, timeout, kernel log level), and About/Core (Mihomo version, open data directory), so that all configuration lives in one predictable place.

## Implementation Decisions

### Architecture & Module Decomposition
- **Core–Shell Separation**: Decompose the project into two strictly separated layers built inside an isolated workspace folder (after removing the superseded `liquid-clash` prototype):
  1. **Rust Core Static Library**: Compiles as a C-ABI `staticlib` owning configuration models, YAML validation and runtime generation, Mihomo & SSH tunnel subprocess supervision, Mihomo REST API client (including `/proxies`, `/group/{group}/delay`, `/rules`, `/connections`, `/configs`, `/version`), macOS `networksetup` system proxy adapter with crash rollback, advisory file locking (`app.lock`), and the background worker state machine.
  2. **Native macOS 26 SwiftUI Shell**: A thin, retained-mode Swift 6.4 application linking directly against the Rust static library and bundled Mihomo binary (single process, no helper daemon), owning the SwiftUI `NavigationSplitView`, floating Liquid Glass controls, `MenuBarExtra`, Swift Charts telemetry view, and `@Observable` presentation store.

### FFI Contract & Revision-Sliced MVU State Loop
- **Unidirectional MVU over FFI**: Swift never mutates Rust structures directly. All user intent flows from Swift to Rust as serialized `Action` commands; Rust processes commands on its background worker thread and emits immutable snapshots via a C callback (or pull-by-revision API) back to Swift's `@MainActor` store.
- **Panic Containment & Memory Ownership**: Every exported `extern "C"` entrypoint wraps execution in `std::panic::catch_unwind`, converting panics into structured error responses rather than unwinding across the FFI boundary. Every heap-allocated string/buffer returned by Rust has an explicit paired deallocation entrypoint, and Swift copies values into native Swift types immediately upon receipt.
- **Revision-Sliced Snapshots (Trimmed Contract Shape)**: To prevent 1 Hz traffic updates from re-rendering unrelated views or disrupting text input, state snapshots carry monotonic slice revisions so Swift only mutates the corresponding `@Observable` sub-properties when a slice revision advances:
  ```rust
  struct Revisions {
      telemetry: u64,   // rates, totals, connection count, traffic sample
      proxies: u64,     // proxy groups, active selections, delay histories
      connections: u64, // active connection rows
      rules: u64,       // Mihomo routing rules list
      settings: u64,    // profiles, active id, port, mode, preferences
      logs: u64,        // tailed kernel log buffer
      status: u64,      // running version, system_proxy, residential, drift/error alerts
  }
  ```

### Schema & Settings Extensions
- **Backward-Compatible Settings Persistence**: Extend the persisted settings schema using serde defaults so legacy settings files load cleanly without migration loss and remain readable by the original client:
  - Optional UI/core preferences with safe defaults: `log_level` (default `warning`), `delay_url` (default `https://www.gstatic.com/generate_204`), `delay_timeout_ms` (default `5000`), `auto_start` (default `false`), `appearance` (`system` / `light` / `dark`), `accent` (default `blue`), `show_menubar_speed` (default `false`), `dock_policy` (`regular` / `accessory`).
- **YAML Validation & Runtime Generation**: Runtime config generation honors the user-selected `log_level` instead of hardcoding `error`, while preserving all security hardening (loopback-only bind, random API bearer secret, restricted permissions `0o600`/`0o700`, safe SSH tunnel parameter validation).

### macOS 26 Visual & Interaction Decisions
- **Strict HIG Material Layering**: Apply native SwiftUI `.glassEffect()` and `ConcentricRectangle` / concentric shapes exclusively to navigation chrome (`NavigationSplitView` sidebar, floating toolbar mode/action capsules, toast overlays, and `MenuBarExtra` popover). Keep all data cards, grids, tables, and log consoles on opaque semantic system backgrounds.
- **Semantic Colors & Tabular Numerics**: Use SwiftUI semantic colors throughout with zero hardcoded dark/light RGB themes; apply `.monospacedDigit()` to all dynamic numeric telemetry and latency indicators.
- **Drift & Crash Detection**: The background worker periodically verifies Mihomo liveness and checks whether macOS system proxy state still matches the intended enabled port; unexpected core exit or external proxy drift emits a high-visibility status update reflected in both the main window toast and the menu bar icon state.
- **Packaging & Signing**: Build the Rust static library and SwiftUI executable into a single unsigned-sandbox-free macOS `.app` bundle containing the bundled `mihomo` binary, validated `Info.plist`, app icon, and ad-hoc deep code signature (`codesign --verify --deep --strict`).

## Testing Decisions

### Testing Philosophy & Seams
- Tests must verify **external observable behavior** rather than internal widget structure or private helper details.
- **Primary Seam (Highest Unified Seam — C-ABI Engine Boundary)**: Test the Rust core through its public FFI / Engine boundary using an isolated temporary data directory, a real or mock Mihomo binary, and a stubbed system-proxy backend. Because all business logic passes through the MVU `Action` → `State` contract, this single high-level seam validates:
  - Advisory lock contention against an existing `app.lock` holder
  - Profile CRUD (import, rename, YAML edit validation rejection & acceptance, activation, removal)
  - Core lifecycle (startup, automatic busy-port fallback, routing mode switching, proxy selection, group delay testing, rules retrieval, connection listing & closing, configurable log level)
  - Residential IP exit hot-switching and rollback on failure
  - Revision-slice monotonicity (telemetry ticks do not bump `settings` or `rules` revisions)
  - FFI panic containment and clean memory lifecycle
- **Secondary Seam (End-to-End Packaged Binary Self-Test & Build Verification)**: Retain and extend the existing `--self-test` pattern (prior art in the current repository's self-test and residential exit switch test) against the packaged `.app` bundle's bundled Mihomo executable with local loopback HTTP/SOCKS5 listeners, plus verify Swift compilation against macOS 26 SDK and `codesign --verify --deep --strict`.

## Out of Scope

- **TUN Virtual Network Interface Mode**: Explicitly excluded to keep the application strictly user-space with zero root/sudo privilege escalation or privileged helper daemons.
- **JavaScript / YAML Script Override Engines (Mihomo Mixins/Parsers)**: Raw YAML viewing/editing is supported, but programmable JS/script preprocessing pipelines are out of scope.
- **Cross-Platform (Windows / Linux) UI Support**: The SwiftUI shell targets Apple Silicon macOS 26+ exclusively; cross-platform UI parity is not a goal.
- **Mac App Store Sandboxing**: Because the app invokes `/usr/sbin/networksetup` and spawns bundled `mihomo`/`ssh` child processes, App Sandbox distribution via the Mac App Store is out of scope.
- **Cloud Sync or Account Management**: All profiles, credentials, and preferences remain strictly local in the user's private application support directory.

## Further Notes

- **Verified Toolchain Environment**: The target machine runs macOS 26.7.3 (Apple Silicon) with Apple Swift 6.4 (`CommandLineTools`, SDK 27.0) and a local Rust stable toolchain. `SwiftUI`, `Charts`, and macOS 26 `.glassEffect(_:in:)` / `ConcentricRectangle` compile directly via CLI without requiring a full Xcode installation.
- **Offline Build Constraint**: The Rust static library should reuse the locked dependency set already cached in the workspace's local Cargo registry so builds succeed deterministically without requiring network fetches.
- **Issue Tracker Notice**: No project issue tracker or triage label vocabulary is configured in this workspace (the workspace is not connected to a git remote or tracker). If you want specs published automatically to an issue tracker with `ready-for-agent` triage labels, run `/setup-matt-pocock-skills` to configure your tracker.
