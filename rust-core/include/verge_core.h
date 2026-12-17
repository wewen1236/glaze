#ifndef VERGE_CORE_H
#define VERGE_CORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct VergeEngine VergeEngine;
typedef void (*VergeStateCallback)(void *ctx, const char *json_utf8);

/*
 * Create a new Verge Core engine bound to `data_dir` (or default ~/Library/Application Support/Verge Glass
 * / VERGE_GLASS_DATA_DIR if NULL) and `mihomo_path` (or bundled executable if NULL).
 * Acquires the shared `app.lock` exclusive advisory lock.
 * Returns NULL on error and writes a newly allocated UTF-8 error message to `*err_out`
 * (caller must free with `verge_string_free`).
 */
VergeEngine *verge_engine_create(
    const char *data_dir,
    const char *mihomo_path,
    VergeStateCallback on_state,
    void *callback_ctx,
    char **err_out
);

/*
 * Dispatch a JSON-encoded Action to the engine's MVU worker thread.
 * Returns true if queued, false on error (writing message to `*err_out`).
 */
bool verge_engine_dispatch(
    VergeEngine *engine,
    const char *action_json,
    char **err_out
);

/*
 * Pull the latest immutable StateSnapshot JSON string.
 * Caller must free the returned string with `verge_string_free`.
 */
char *verge_engine_snapshot(
    VergeEngine *engine,
    char **err_out
);

/*
 * Gracefully stop Mihomo, restore macOS system proxy, release `app.lock`, and free the engine.
 */
void verge_engine_destroy(VergeEngine *engine);

/*
 * Free any UTF-8 C string returned by verge_core. Safe to call with NULL.
 */
void verge_string_free(char *ptr);

/*
 * Run the packaged end-to-end loopback HTTP/SOCKS5 self-test against `mihomo_path`
 * (or bundled default if NULL). Returns 0 on success.
 */
int32_t verge_run_self_test(
    const char *mihomo_path,
    char **out_log,
    char **err_out
);

#ifdef __cplusplus
}
#endif

#endif /* VERGE_CORE_H */
