# Single-instance advisory lock

Single-instance advisory lock prevents two instances of Glaze from sharing the same application data directory simultaneously and corrupting settings or macOS system proxy state.

## Sub-features

- `lock-acquire` acquires an exclusive non-blocking `flock` on `app.lock` during engine startup.
- `lock-contention` rejects a second instance targeting the same data directory with a clear `app.lock` conflict error.
- `lock-release` releases `app.lock` cleanly when the running instance exits.

## How to get to it (user POV)

- Launch `Glaze.app` once (holds `app.lock` in the active data directory).
- Launch a second `Glaze.app` against the same data directory; the second instance displays the lock conflict screen instead of starting a second Mihomo worker.

## Driving it with control-glaze

Preconditions:

- An isolated instance has been seeded and launched via `control-glaze launch --run-id "$RUN_ID"`.
- `control-glaze doctor --run-id "$RUN_ID"` reports `process: ALIVE` and `app_lock: HELD`.

- **Prove active lock contention.** Probe `app.lock` from an independent process while our launched `Glaze` instance is running. Run `.cursor/skills/verify-glaze/scripts/control-glaze lock-proof --run-id "$RUN_ID" --artifact ".verify-artifacts/$RUN_ID/single-instance-lock/lock-proof.txt"`. Exit code is `0` and output records `EXPECTED: EWOULDBLOCK on app.lock while Glaze instance is running`.
- **Prove clean engine conflict message.** Run `.cursor/skills/verify-glaze/scripts/control-glaze seam-test --artifact ".verify-artifacts/$RUN_ID/single-instance-lock/seam-lock.txt"`. The `advisory_lock_blocks_second_instance` test passes, confirming the Rust core rejects a second engine with an `app.lock` error message.
- **Prove lock release on teardown.** Run `control-glaze cleanup --run-id "$RUN_ID"` and confirm the spawned PID terminates cleanly and `/tmp/glaze-verify-$RUN_ID` is removed while `.verify-artifacts/$RUN_ID/` remains intact.

## Gotchas

- Never test lock contention against the user's real `~/Library/Application Support/Glaze/app.lock`. Always isolate with `GLAZE_DATA_DIR`.
- `flock` locks are advisory; checking only for file existence (`test -f app.lock`) is a false positive because the file persists on disk after shutdown. Always test with `LOCK_EX | LOCK_NB`.
