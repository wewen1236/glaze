# Overview dashboard & Liquid Glass shell

Overview dashboard presents the primary macOS 26 native SwiftUI workspace: a native Liquid Glass `NavigationSplitView` sidebar with 7 destinations, a single-layer native segmented routing-mode control in the toolbar (`.sharedBackgroundVisibility(.hidden)`), a frameless high-contrast page header title, 4-column tabular KPIs, a 60fps monotone Hermite traffic canvas, and pixel-equal-height System Proxy and Terminal Proxy quick cards.

## Sub-features

- `shell-boot` launches `Verge Glass.app` cleanly with zero startup errors and loads the seeded profile.
- `shell-navigation` exposes all 7 sidebar destinations (`概览`, `节点`, `配置`, `规则`, `连接`, `日志`, `设置`) with stable accessibility identifiers.
- `overview-telemetry` displays tabular-digit rates, cumulative download, connection count, local proxy endpoint with one-click copy, and terminal `export` copy button (`copy-shell-proxy-button`).
- `toolbar-mode-picker` renders the single-layer native segmented mode switcher (`规则` / `全局` / `直连`) with zero nested double capsules.

## How to get to it (user POV)

- Open `dist/Verge Glass.app` from Finder or terminal.
- Select `概览` (`nav-overview`) in the left sidebar (selected by default on launch).
- Interact with `启动代理` (`proxy-toggle-button`), `复制命令` (`copy-shell-proxy-button`), and `规则` / `全局` / `直连` (`mode-picker`).

## Driving it with control-verge

Preconditions:

- Isolated instance launched with `control-verge launch --run-id "$RUN_ID"`.
- `control-verge doctor --run-id "$RUN_ID"` passes.

- **Inspect live GUI process.** Run `.cursor/skills/verify-verge-glass/scripts/control-verge ui-proof --run-id "$RUN_ID" --artifact ".verify-artifacts/$RUN_ID/overview-dashboard/ui-proof.txt"`. Exit code is `0`; artifact records live `VergeGlass` process metrics, zero crash stderr, and active `app.lock` ownership.
- **Interactive UI driving (when macOS Accessibility is granted).** Drive controls strictly by accessibility identifiers (`nav-overview`, `page-header-title`, `proxy-toggle-button`, `mode-picker`, `copy-shell-proxy-button`, `proxy-status-title`) and capture a window screenshot to `.verify-artifacts/$RUN_ID/overview-dashboard/window.png`.

## Gotchas

- Headless or non-privileged terminal sessions on macOS without Screen Recording / Accessibility permission cannot click SwiftUI buttons via System Events or capture non-blank window screenshots. When those OS permissions are unavailable, report the interactive GUI click step as skipped due to OS permission rather than claiming it passed.
- Closing the main window hides it to the macOS menu bar (`MenuBarExtra`) while keeping Mihomo running; use `彻底退出` or `⌘Q` (or `control-verge cleanup`) to terminate cleanly.
