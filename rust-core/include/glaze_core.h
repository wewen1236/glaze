#ifndef GLAZE_CORE_H
#define GLAZE_CORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GlazeEngine GlazeEngine;
typedef void (*GlazeStateCallback)(void *ctx, const char *json_utf8);

/*
 * Create a new Glaze Core engine bound to `data_dir` (or default ~/Library/Application Support/Glaze
 * / GLAZE_DATA_DIR if NULL) and `mihomo_path` (or bundled executable if NULL).
 * Acquires the `app.lock` exclusive advisory lock.
 * Returns NULL on error and writes a newly allocated UTF-8 error message to `*err_out`
 * (caller must free with `glaze_string_free`).
 */
GlazeEngine *glaze_engine_create(
    const char *data_dir,
    const char *mihomo_path,
    GlazeStateCallback on_state,
    void *callback_ctx,
    char **err_out
);

/*
 * Dispatch a JSON-encoded Action to the engine's MVU worker thread.
 * Returns true if queued, false on error (writing message to `*err_out`).
 */
bool glaze_engine_dispatch(
    GlazeEngine *engine,
    const char *action_json,
    char **err_out
);

/*
 * Pull the latest full immutable StateSnapshot JSON string.
 * Caller must free the returned string with `glaze_string_free`.
 */
char *glaze_engine_snapshot(
    GlazeEngine *engine,
    char **err_out
);

/*
 * Gracefully stop Mihomo, restore macOS system proxy, release `app.lock`, and free the engine.
 */
void glaze_engine_destroy(GlazeEngine *engine);

/*
 * Free any UTF-8 C string returned by glaze_core. Safe to call with NULL.
 */
void glaze_string_free(char *ptr);

/*
 * Run the packaged end-to-end loopback HTTP/SOCKS5 self-test against `mihomo_path`
 * (or bundled default if NULL). Returns 0 on success.
 */
int32_t glaze_run_self_test(
    const char *mihomo_path,
    char **out_log,
    char **err_out
);

#ifdef __cplusplus
}
#endif

#endif /* GLAZE_CORE_H */
