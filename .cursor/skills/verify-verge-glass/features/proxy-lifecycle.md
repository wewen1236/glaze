# Proxy lifecycle & loopback forwarding

Proxy lifecycle lets a user start and stop the bundled Mihomo core cleanly, automatically fall back to a free local port when the configured port is occupied, query active routing rules, switch modes and proxy selections, and forward real HTTP and SOCKS5 traffic over loopback.

## Sub-features

- `proxy-port-fallback` switches cleanly to an ephemeral free port when the preferred port is already bound.
- `proxy-mode-and-select` updates Mihomo routing mode (`direct` / `rule`) and strategy group selection via REST API.
- `proxy-rules-query` retrieves active routing rules from the running Mihomo core.
- `proxy-loopback-forward` forwards end-to-end HTTP and SOCKS5 requests through the local mixed port and records download traffic.

## How to get to it (user POV)

- Click `启动代理` / `停止代理` (`proxy-toggle-button`) on the `概览` page in `Verge Glass.app`.
- Switch `规则` / `全局` / `直连` (`mode-rule` / `mode-global` / `mode-direct`) in the floating Liquid Glass toolbar capsule.
- Run `"dist/Verge Glass.app/Contents/MacOS/VergeGlass" --self-test` in a terminal to exercise the full packaged core end-to-end.

## Driving it with control-verge

Preconditions:

- `dist/Verge Glass.app` is built and code-signed.
- `control-verge doctor --run-id "$RUN_ID"` passes.

- **Run packaged self-test.** Execute the bundled binary self-test path through the Swift → Rust C-ABI bridge. Run `.cursor/skills/verify-verge-glass/scripts/control-verge self-test --artifact ".verify-artifacts/$RUN_ID/proxy-lifecycle/self-test.txt"`. Exit code is `0`; output confirms busy-port fallback (`端口占用自动切换 … OK`), non-empty rules query (`规则查询：OK`), `http: OK`, `socks5h: OK`, and nonzero counted download bytes.
- **Verify proof persistence.** After running `control-verge cleanup --run-id "$RUN_ID"`, confirm `.verify-artifacts/$RUN_ID/proxy-lifecycle/self-test.txt` still exists and contains `exit_code: 0`.

## Gotchas

- `--self-test` binds local `127.0.0.1` ports and runs `/usr/bin/curl --noproxy ""` against them; running inside a strict network sandbox that blocks loopback bind will fail with startup timeout rather than a product bug.
- Never assume a passing `codesign` proves the bundled `mihomo` binary works; always run `self-test`.
