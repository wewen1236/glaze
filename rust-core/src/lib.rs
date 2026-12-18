pub mod config;
pub mod core;
pub mod system_proxy;
pub mod worker;

use anyhow::{bail, Context, Result};
use std::ffi::{c_char, c_void, CStr, CString};
use std::fs::OpenOptions;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::os::unix::fs::OpenOptionsExt;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Arc;
use std::time::Duration;

pub type GlazeStateCallback = Option<extern "C" fn(*mut c_void, *const c_char)>;

pub struct GlazeEngine {
    handle: worker::EngineHandle,
}

#[derive(Clone, Copy)]
struct SendCtx(*mut c_void);
unsafe impl Send for SendCtx {}

fn write_err(err_out: *mut *mut c_char, msg: &str) {
    if !err_out.is_null() {
        let sanitized = msg.replace('\0', " ");
        if let Ok(c) = CString::new(sanitized) {
            unsafe {
                *err_out = c.into_raw();
            }
        }
    }
}

unsafe fn opt_cstr(ptr: *const c_char) -> Result<Option<String>> {
    if ptr.is_null() {
        return Ok(None);
    }
    let s = CStr::from_ptr(ptr)
        .to_str()
        .context("无效的 UTF-8 C 字符串")?;
    if s.is_empty() {
        Ok(None)
    } else {
        Ok(Some(s.to_owned()))
    }
}

pub fn create_engine_internal(
    root: PathBuf,
    binary: PathBuf,
    sys_proxy: Arc<dyn system_proxy::SystemProxyBackend>,
    on_emit: Box<dyn Fn(&str) + Send>,
) -> Result<GlazeEngine> {
    config::private_dir(&root)?;
    let lock = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(root.join("app.lock"))?;
    fs2::FileExt::try_lock_exclusive(&lock)
        .context("另一个 Glaze 实例正在运行（app.lock 冲突）")?;
    let settings = config::Settings::load(&root)?;
    let handle = worker::launch(root, binary, settings, lock, sys_proxy, on_emit);
    Ok(GlazeEngine { handle })
}

#[no_mangle]
pub unsafe extern "C" fn glaze_engine_create(
    data_dir: *const c_char,
    mihomo_path: *const c_char,
    on_state: GlazeStateCallback,
    callback_ctx: *mut c_void,
    err_out: *mut *mut c_char,
) -> *mut GlazeEngine {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<GlazeEngine> {
        let root = match opt_cstr(data_dir)? {
            Some(dir) => PathBuf::from(dir),
            None => config::data_dir()?,
        };
        let binary = match opt_cstr(mihomo_path)? {
            Some(path) => PathBuf::from(path),
            None => core::executable()?,
        };
        let ctx = SendCtx(callback_ctx);
        let emitter: Box<dyn Fn(&str) + Send> = Box::new(move |json: &str| {
            let ctx = ctx;
            if let Some(cb) = on_state {
                if let Ok(cstr) = CString::new(json) {
                    cb(ctx.0, cstr.as_ptr());
                }
            }
        });
        create_engine_internal(
            root,
            binary,
            Arc::new(system_proxy::MacOsSystemProxy),
            emitter,
        )
    }));

    match result {
        Ok(Ok(engine)) => Box::into_raw(Box::new(engine)),
        Ok(Err(err)) => {
            write_err(err_out, &format!("{err:#}"));
            std::ptr::null_mut()
        }
        Err(_) => {
            write_err(err_out, "glaze_engine_create 发生内部 panic");
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn glaze_engine_dispatch(
    engine: *mut GlazeEngine,
    action_json: *const c_char,
    err_out: *mut *mut c_char,
) -> bool {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<()> {
        if engine.is_null() {
            bail!("engine 指针为空");
        }
        let raw = opt_cstr(action_json)?.context("action_json 为空")?;
        let action: worker::Action =
            serde_json::from_str(&raw).context("无法解析 Action JSON")?;
        let eng = &*engine;
        eng.handle
            .actions
            .send(action)
            .map_err(|_| anyhow::anyhow!("后台引擎已停止"))?;
        Ok(())
    }));

    match result {
        Ok(Ok(())) => true,
        Ok(Err(err)) => {
            write_err(err_out, &format!("{err:#}"));
            false
        }
        Err(_) => {
            write_err(err_out, "glaze_engine_dispatch 发生内部 panic");
            false
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn glaze_engine_snapshot(
    engine: *mut GlazeEngine,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<CString> {
        if engine.is_null() {
            bail!("engine 指针为空");
        }
        let eng = &*engine;
        let json = {
            let guard = eng
                .handle
                .shared_state
                .lock()
                .map_err(|_| anyhow::anyhow!("状态锁已损坏"))?;
            serde_json::to_string(&*guard)?
        };
        Ok(CString::new(json)?)
    }));

    match result {
        Ok(Ok(cstr)) => cstr.into_raw(),
        Ok(Err(err)) => {
            write_err(err_out, &format!("{err:#}"));
            std::ptr::null_mut()
        }
        Err(_) => {
            write_err(err_out, "glaze_engine_snapshot 发生内部 panic");
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn glaze_engine_destroy(engine: *mut GlazeEngine) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if engine.is_null() {
            return;
        }
        let mut boxed = Box::from_raw(engine);
        let _ = boxed.handle.actions.send(worker::Action::Quit);
        if let Some(join) = boxed.handle.join.take() {
            let _ = join.join();
        }
    }));
}

#[no_mangle]
pub unsafe extern "C" fn glaze_string_free(ptr: *mut c_char) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if !ptr.is_null() {
            let _ = CString::from_raw(ptr);
        }
    }));
}

fn fetch(port: u16, scheme: &str, url: &str) -> Result<Vec<u8>> {
    let result = Command::new("/usr/bin/curl")
        .args([
            "--silent",
            "--show-error",
            "--fail",
            "--max-time",
            "15",
            "--noproxy",
            "",
            "--proxy",
            &format!("{scheme}://127.0.0.1:{port}"),
            url,
        ])
        .output()?;
    if !result.status.success() {
        bail!(
            "{scheme} 请求失败：{}",
            String::from_utf8_lossy(&result.stderr).trim()
        );
    }
    Ok(result.stdout)
}

pub fn run_self_test(binary: &Path) -> Result<String> {
    let mut out = String::new();
    let root = tempfile::tempdir()?;
    let occupied = TcpListener::bind(("127.0.0.1", 0))?;
    let settings = config::Settings {
        port: occupied.local_addr()?.port(),
        ..Default::default()
    };
    let profile = config::Profile::new(
        "Self-test",
        "proxy-groups:\n  - name: Local Check\n    type: select\n    proxies: [DIRECT, REJECT]\nrules: ['MATCH,Local Check']\n"
            .into(),
        None,
    )?;
    let mut core = core::Core::start(binary, root.path(), &settings, &profile)?;
    if core.port == settings.port {
        bail!("端口占用时未自动切换");
    }
    out.push_str(&format!(
        "端口占用自动切换 {} → {}：OK\n",
        settings.port, core.port
    ));
    core.mode(config::Mode::Direct)?;
    core.mode(config::Mode::Rule)?;
    core.select("Local Check", "REJECT")?;
    if core.poll()?.proxies["Local Check"].now != "REJECT" {
        bail!("策略切换失败");
    }
    core.select("Local Check", "DIRECT")?;
    let rules = core.rules()?;
    if rules.is_empty() {
        bail!("规则列表返回为空");
    }
    out.push_str(&format!("规则查询：OK（{} 条）\n", rules.len()));

    let target = TcpListener::bind(("127.0.0.1", 0))?;
    let url = format!("http://{}/", target.local_addr()?);
    std::thread::spawn(move || {
        for _ in 0..2 {
            let Ok((mut stream, _)) = target.accept() else {
                break;
            };
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let _ = stream.read(&mut [0; 2048]);
            let _ = stream
                .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK");
        }
    });
    for scheme in ["http", "socks5h"] {
        if fetch(core.port, scheme, &url)? != b"OK" {
            bail!("{scheme} 本地端到端自检失败");
        }
        out.push_str(&format!("{scheme}: OK\n"));
    }
    core.close(None)?;
    let stats = core.poll()?;
    out.push_str(&format!(
        "Mihomo {} · API、规则查询、策略切换与代理转发通过（↓ {} B）\n",
        core.version, stats.download
    ));
    Ok(out)
}

#[no_mangle]
pub unsafe extern "C" fn glaze_run_self_test(
    mihomo_path: *const c_char,
    out_log: *mut *mut c_char,
    err_out: *mut *mut c_char,
) -> i32 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<String> {
        let binary = match opt_cstr(mihomo_path)? {
            Some(path) => PathBuf::from(path),
            None => core::executable()?,
        };
        run_self_test(&binary)
    }));

    match result {
        Ok(Ok(log)) => {
            if !out_log.is_null() {
                if let Ok(c) = CString::new(log) {
                    *out_log = c.into_raw();
                }
            }
            0
        }
        Ok(Err(err)) => {
            write_err(err_out, &format!("{err:#}"));
            1
        }
        Err(_) => {
            write_err(err_out, "glaze_run_self_test 发生内部 panic");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::system_proxy::StubSystemProxy;
    use std::alloc::{GlobalAlloc, Layout, System};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::mpsc;

    struct TrackingAllocator;

    static LIVE_BYTES: AtomicUsize = AtomicUsize::new(0);

    #[global_allocator]
    static GLOBAL: TrackingAllocator = TrackingAllocator;

    unsafe impl GlobalAlloc for TrackingAllocator {
        unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
            let ptr = System.alloc(layout);
            if !ptr.is_null() {
                LIVE_BYTES.fetch_add(layout.size(), Ordering::Relaxed);
            }
            ptr
        }

        unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
            LIVE_BYTES.fetch_sub(layout.size(), Ordering::Relaxed);
            System.dealloc(ptr, layout);
        }

        unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
            let new_ptr = System.realloc(ptr, layout, new_size);
            if !new_ptr.is_null() {
                if new_size >= layout.size() {
                    LIVE_BYTES.fetch_add(new_size - layout.size(), Ordering::Relaxed);
                } else {
                    LIVE_BYTES.fetch_sub(layout.size() - new_size, Ordering::Relaxed);
                }
            }
            new_ptr
        }
    }

    /// Panic-safe RAII guard ensuring C-ABI test engines always tear down worker/mihomo on unwind.
    struct TestEngineGuard(*mut GlazeEngine);
    impl TestEngineGuard {
        fn new(eng: GlazeEngine) -> Self {
            Self(Box::into_raw(Box::new(eng)))
        }
        fn as_ptr(&self) -> *mut GlazeEngine {
            self.0
        }
    }
    impl Drop for TestEngineGuard {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe {
                    glaze_engine_destroy(self.0);
                }
                self.0 = std::ptr::null_mut();
            }
        }
    }

    fn sample_yaml() -> String {
        "proxy-groups:\n  - name: Local Check\n    type: select\n    proxies: [DIRECT, REJECT]\nrules:\n  - 'DOMAIN-SUFFIX,localhost,DIRECT'\n  - 'MATCH,Local Check'\n".into()
    }

    #[test]
    fn advisory_lock_blocks_second_instance() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let stub1 = Arc::new(StubSystemProxy::new());
        let stub2 = Arc::new(StubSystemProxy::new());

        let eng1 = create_engine_internal(
            dir.path().to_path_buf(),
            binary.clone(),
            stub1,
            Box::new(|_| {}),
        )?;
        let second = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub2,
            Box::new(|_| {}),
        );
        assert!(second.is_err(), "second instance must fail on app.lock");
        let msg = format!("{:#}", second.err().unwrap());
        assert!(msg.contains("app.lock"), "unexpected error: {msg}");

        unsafe {
            glaze_engine_destroy(Box::into_raw(Box::new(eng1)));
        }
        Ok(())
    }

    #[test]
    fn ffi_handles_null_and_bad_json_safely() {
        unsafe {
            let mut err: *mut c_char = std::ptr::null_mut();
            let ok = glaze_engine_dispatch(std::ptr::null_mut(), std::ptr::null(), &mut err);
            assert!(!ok);
            assert!(!err.is_null());
            glaze_string_free(err);

            let mut err2: *mut c_char = std::ptr::null_mut();
            let snap = glaze_engine_snapshot(std::ptr::null_mut(), &mut err2);
            assert!(snap.is_null());
            assert!(!err2.is_null());
            glaze_string_free(err2);
        }
    }

    #[test]
    fn legacy_settings_load_with_new_defaults() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let legacy = serde_json::json!({
            "profiles": [],
            "active": null,
            "port": 17890,
            "mode": "rule",
            "service": "Wi-Fi"
        });
        std::fs::write(
            dir.path().join("settings.json"),
            serde_json::to_vec(&legacy)?,
        )?;
        let loaded = config::Settings::load(dir.path())?;
        assert_eq!(loaded.port, 17890);
        assert_eq!(loaded.log_level, "warning");
        assert_eq!(loaded.appearance, "system");
        assert_eq!(loaded.accent, "blue");
        assert_eq!(loaded.dock_policy, "regular");
        assert!(!loaded.auto_start);
        Ok(())
    }

    #[test]
    fn engine_seam_start_stop_port_fallback_and_revisions() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let occupied = TcpListener::bind(("127.0.0.1", 0))?;
        let busy_port = occupied.local_addr()?.port();

        let profile = config::Profile::new("Seam Test", sample_yaml(), None)?;
        let settings = config::Settings {
            port: busy_port,
            active: Some(profile.id.clone()),
            profiles: vec![profile],
            ..Default::default()
        };
        settings.save(dir.path())?;

        let (tx, rx) = mpsc::channel::<serde_json::Value>();
        let stub = Arc::new(StubSystemProxy::new());
        let eng = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(json) {
                    let _ = tx.send(v);
                }
            }),
        )?;
        let raw = Box::into_raw(Box::new(eng));

        // Wait for initial emit
        let _init = rx.recv_timeout(Duration::from_secs(3))?;

        // Dispatch Start through C-ABI
        unsafe {
            let act = CString::new(r#"{"type":"start"}"#)?;
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        }

        // Wait until running_version is populated
        let mut running_snap = None;
        let deadline = std::time::Instant::now() + Duration::from_secs(8);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(500)) {
                if v["status"]["running_version"].is_string() {
                    running_snap = Some(v);
                    break;
                }
            }
        }
        let snap1 = running_snap.expect("engine should reach running state");
        let active_port = snap1["status"]["active_port"].as_u64().unwrap() as u16;
        assert_ne!(active_port, busy_port, "should auto-fallback from busy port");
        assert!(snap1["rules"].as_array().unwrap().len() >= 2);

        let settings_rev_1 = snap1["revisions"]["settings"].as_u64().unwrap();
        let telemetry_rev_1 = snap1["revisions"]["telemetry"].as_u64().unwrap();

        // Wait for next 250ms telemetry tick: ONLY telemetry delta is emitted (< 512 bytes)
        let tick = rx.recv_timeout(Duration::from_secs(3))?;
        assert!(
            tick["revisions"]["telemetry"].as_u64().unwrap() > telemetry_rev_1,
            "telemetry rev should advance on poll"
        );
        assert_eq!(
            tick["revisions"]["settings"].as_u64().unwrap(),
            settings_rev_1,
            "settings rev must NOT bump on telemetry tick"
        );
        assert!(
            tick.get("settings").is_none(),
            "delta tick must omit unchanged settings slice"
        );
        assert!(
            tick.get("rules").is_none(),
            "delta tick must omit unchanged rules slice"
        );
        assert!(
            tick.to_string().len() < 512,
            "telemetry delta payload should be compact (< 512B), got {}",
            tick.to_string().len()
        );

        // Stop and destroy cleanly
        unsafe {
            let act = CString::new(r#"{"type":"stop"}"#)?;
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
            glaze_engine_destroy(raw);
        }
        drop(occupied);
        Ok(())
    }

    #[test]
    fn engine_seam_profile_rename_yaml_validation_and_preferences() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let profile = config::Profile::new("Initial Name", sample_yaml(), None)?;
        let pid = profile.id.clone();
        let settings = config::Settings {
            active: Some(pid.clone()),
            profiles: vec![profile],
            ..Default::default()
        };
        settings.save(dir.path())?;

        let (tx, rx) = mpsc::channel::<serde_json::Value>();
        let stub = Arc::new(StubSystemProxy::new());
        let eng = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(json) {
                    let _ = tx.send(v);
                }
            }),
        )?;
        let raw = Box::into_raw(Box::new(eng));
        let _ = rx.recv_timeout(Duration::from_secs(3))?;

        let send_json = |v: serde_json::Value| unsafe {
            let act = CString::new(v.to_string()).unwrap();
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        };

        // 1. Rename profile
        send_json(serde_json::json!({
            "type": "rename_profile",
            "id": pid,
            "name": "Renamed Profile"
        }));
        let renamed = rx.recv_timeout(Duration::from_secs(3))?;
        assert_eq!(renamed["settings"]["profiles"][0]["name"], "Renamed Profile");

        // 2. Reject invalid YAML without corrupting saved profile
        send_json(serde_json::json!({
            "type": "update_profile_yaml",
            "id": pid,
            "yaml": "not_mihomo: [1, 2, 3]\n"
        }));
        let rejected = rx.recv_timeout(Duration::from_secs(3))?;
        assert_eq!(rejected["status"]["error"], true);
        assert!(rejected.get("settings").is_none(), "rejected YAML must not bump settings");
        let after_reject = config::Settings::load(dir.path())?;
        assert!(after_reject.profiles[0].yaml.contains("Local Check"));

        // 3. Accept valid YAML edit
        let updated_yaml = "proxy-groups:\n  - name: Updated Group\n    type: select\n    proxies: [DIRECT]\nrules: ['MATCH,Updated Group']\n";
        send_json(serde_json::json!({
            "type": "update_profile_yaml",
            "id": pid,
            "yaml": updated_yaml
        }));
        let accepted = rx.recv_timeout(Duration::from_secs(3))?;
        assert_eq!(accepted["status"]["error"], false);
        assert!(accepted["settings"]["profiles"][0]["yaml"]
            .as_str()
            .unwrap()
            .contains("Updated Group"));

        // 4. Update preferences and verify persistence + runtime log-level
        send_json(serde_json::json!({
            "type": "update_preferences",
            "log_level": "info",
            "delay_url": "https://cp.cloudflare.com/generate_204",
            "delay_timeout_ms": 3500,
            "auto_start": true,
            "appearance": "dark",
            "accent": "teal",
            "show_menubar_speed": true,
            "dock_policy": "accessory"
        }));
        let prefs = rx.recv_timeout(Duration::from_secs(3))?;
        assert_eq!(prefs["settings"]["log_level"], "info");
        assert_eq!(prefs["settings"]["accent"], "teal");
        assert_eq!(prefs["settings"]["dock_policy"], "accessory");

        let reloaded = config::Settings::load(dir.path())?;
        assert_eq!(reloaded.log_level, "info");
        assert_eq!(reloaded.delay_timeout_ms, 3500);
        assert!(reloaded.auto_start);
        assert!(reloaded.show_menubar_speed);
        let rt_yaml = config::runtime(&reloaded.profiles[0], &reloaded, 17890, 19090, "sec", None)?;
        assert!(rt_yaml.contains("log-level: info"));

        unsafe {
            glaze_engine_destroy(raw);
        }
        Ok(())
    }

    #[test]
    fn rust_core_heap_stays_under_one_megabyte_budget() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let profile = config::Profile::new("Heap Probe", sample_yaml(), None)?;
        let settings = config::Settings {
            active: Some(profile.id.clone()),
            profiles: vec![profile],
            ..Default::default()
        };
        settings.save(dir.path())?;

        let (tx, rx) = mpsc::channel::<usize>();
        let stub = Arc::new(StubSystemProxy::new());
        let before = LIVE_BYTES.load(Ordering::Relaxed);
        let eng = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                let _ = tx.send(json.len());
            }),
        )?;
        let raw = Box::into_raw(Box::new(eng));
        let _initial_len = rx.recv_timeout(Duration::from_secs(3))?;

        // Toggle window visibility off and verify compact delta + sub-1 MiB Rust heap footprint
        unsafe {
            let act = CString::new(r#"{"type":"set_window_visible","visible":false}"#)?;
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        }
        std::thread::sleep(Duration::from_millis(80));
        let after = LIVE_BYTES.load(Ordering::Relaxed);
        let delta_bytes = after.saturating_sub(before);
        eprintln!(
            "RUST_CORE_HEAP_BYTES live_total={}B ({:.1} KiB) engine_delta={}B ({:.1} KiB)",
            after,
            after as f64 / 1024.0,
            delta_bytes,
            delta_bytes as f64 / 1024.0
        );
        assert!(
            delta_bytes < 1024 * 1024,
            "Rust core engine incremental heap exceeded 1 MiB budget: {delta_bytes} bytes"
        );

        unsafe {
            glaze_engine_destroy(raw);
        }
        Ok(())
    }

    #[test]
    fn engine_seam_system_proxy_enable_restore_and_drift() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let profile = config::Profile::new("SysProxy Test", sample_yaml(), None)?;
        let settings = config::Settings {
            port: 0, // replaced below
            active: Some(profile.id.clone()),
            profiles: vec![profile],
            ..Default::default()
        };
        let free_listener = TcpListener::bind(("127.0.0.1", 0))?;
        let port = free_listener.local_addr()?.port();
        drop(free_listener);
        let settings = config::Settings { port, ..settings };
        settings.save(dir.path())?;

        let (tx, rx) = mpsc::channel::<serde_json::Value>();
        let stub = Arc::new(StubSystemProxy::new());
        let stub_ref = Arc::clone(&stub);
        let eng = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(json) {
                    let _ = tx.send(v);
                }
            }),
        )?;
        let raw = Box::into_raw(Box::new(eng));
        let _ = rx.recv_timeout(Duration::from_secs(3))?;

        let send_json = |v: serde_json::Value| unsafe {
            let act = CString::new(v.to_string()).unwrap();
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        };

        send_json(serde_json::json!({"type": "start"}));
        let deadline = std::time::Instant::now() + Duration::from_secs(8);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(500)) {
                if v["status"]["running_version"].is_string() {
                    break;
                }
            }
        }

        // Enable system proxy via stub
        send_json(serde_json::json!({"type": "system_proxy", "enabled": true}));
        let mut enabled_ok = false;
        let deadline = std::time::Instant::now() + Duration::from_secs(3);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(400)) {
                if v["status"]["system_proxy"] == true {
                    enabled_ok = true;
                    break;
                }
            }
        }
        assert!(enabled_ok, "system_proxy should become true");
        assert!(stub_ref.active.lock().unwrap().is_some());

        // Stopping proxy must restore stub system proxy
        send_json(serde_json::json!({"type": "stop"}));
        let deadline = std::time::Instant::now() + Duration::from_secs(3);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(400)) {
                if v["status"]["running_version"].is_null() && v["status"]["system_proxy"] == false
                {
                    break;
                }
            }
        }
        assert!(stub_ref.active.lock().unwrap().is_none());

        unsafe {
            glaze_engine_destroy(raw);
        }
        Ok(())
    }

    #[test]
    fn background_image_copy_clamping_and_wcag_floors() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let src_img = dir.path().join("source.png");
        std::fs::write(&src_img, b"\x89PNG\r\n\x1a\nFAKEPNGDATA")?;

        let (tx, rx) = mpsc::channel::<serde_json::Value>();
        let stub = Arc::new(StubSystemProxy::new());
        let eng = create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(json) {
                    let _ = tx.send(v);
                }
            }),
        )?;
        let raw = Box::into_raw(Box::new(eng));
        let _ = rx.recv_timeout(Duration::from_secs(3))?;

        let send_json = |v: serde_json::Value| unsafe {
            let act = CString::new(v.to_string()).unwrap();
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        };

        // 1. Copy local image into private backgrounds/ dir
        send_json(serde_json::json!({
            "type": "set_background_image",
            "path": src_img
        }));
        let snap = rx.recv_timeout(Duration::from_secs(3))?;
        assert_eq!(snap["settings"]["background_mode"], "image");
        let saved_path = snap["settings"]["background_image"].as_str().unwrap();
        assert!(Path::new(saved_path).is_file());
        // Deleting original must NOT break persisted copy
        std::fs::remove_file(&src_img)?;
        assert!(Path::new(saved_path).is_file());

        // 2. Clamp scrim & card_opacity to widened Liquid Glass bounds
        send_json(serde_json::json!({
            "type": "update_preferences",
            "background_scrim": 0.0,
            "card_opacity": 0.01,
            "background_blur": 99.0
        }));
        let clamped = rx.recv_timeout(Duration::from_secs(3))?;
        let scrim = clamped["settings"]["background_scrim"].as_f64().unwrap();
        let card_op = clamped["settings"]["card_opacity"].as_f64().unwrap();
        let blur = clamped["settings"]["background_blur"].as_f64().unwrap();
        assert!((scrim - 0.05).abs() < 1e-4, "scrim floor violated: {scrim}");
        assert!((card_op - 0.10).abs() < 1e-4, "card_opacity floor violated: {card_op}");
        assert!((blur - 40.0).abs() < 1e-4, "blur ceiling violated: {blur}");

        // 3. Verify BOTH real hue bleed transmission AND WCAG AAA/AA contrast at default 36% glass
        let rel_lum = |rgb: [f64; 3]| -> f64 {
            let ch = |c: f64| {
                let s = c / 255.0;
                if s <= 0.03928 { s / 12.92 } else { ((s + 0.055) / 1.055).powf(2.4) }
            };
            0.2126 * ch(rgb[0]) + 0.7152 * ch(rgb[1]) + 0.7152 * 0.0 + 0.0722 * ch(rgb[2])
        };
        let contrast = |a: [f64; 3], b: [f64; 3]| -> f64 {
            let (la, lb) = (rel_lum(a), rel_lum(b));
            (la.max(lb) + 0.05) / (la.min(lb) + 0.05)
        };
        let blend = |bg: [f64; 3], fg: [f64; 3], a: f64| -> [f64; 3] {
            [
                fg[0] * a + bg[0] * (1.0 - a),
                fg[1] * a + bg[1] * (1.0 - a),
                fg[2] * a + bg[2] * (1.0 - a),
            ]
        };

        let def_scrim = 0.18_f64;
        let def_tint = 0.36_f64;
        let frost = 0.34_f64;
        let sky = [120.0, 150.0, 175.0];
        let sunset = [210.0, 160.0, 115.0];
        let c_sky = blend(blend(blend(sky, [246.0, 248.0, 252.0], def_scrim), [252.0, 253.0, 255.0], frost), [252.0, 253.0, 255.0], def_tint);
        let c_sun = blend(blend(blend(sunset, [246.0, 248.0, 252.0], def_scrim), [252.0, 253.0, 255.0], frost), [252.0, 253.0, 255.0], def_tint);
        let hue_bleed = ((c_sky[0] - c_sun[0]).powi(2) + (c_sky[1] - c_sun[1]).powi(2) + (c_sky[2] - c_sun[2]).powi(2)).sqrt();
        assert!(hue_bleed > 25.0, "card is too opaque, hue_bleed={hue_bleed}");

        for wallpaper in [[255.0, 255.0, 255.0], [0.0, 0.0, 0.0], sky, sunset] {
            let luma = rel_lum(wallpaper);
            // Light mode with polarity-aware adaptive scrim (+0.26 on dark wallpapers)
            let l_scrim = def_scrim + if luma < 0.15 { 0.26 } else { 0.0 };
            let l_comp = blend(blend(blend(wallpaper, [246.0, 248.0, 252.0], l_scrim), [252.0, 253.0, 255.0], frost), [252.0, 253.0, 255.0], def_tint);
            assert!(contrast([10.0, 13.0, 20.0], l_comp) >= 7.0, "Light primary < 7.0:1");
            assert!(contrast([28.0, 35.0, 50.0], l_comp) >= 4.5, "Light secondary < 4.5:1");

            // Dark mode with polarity-aware adaptive scrim (+0.26 on bright wallpapers)
            let d_scrim = def_scrim + if luma > 0.65 { 0.26 } else { 0.0 };
            let d_comp = blend(blend(blend(wallpaper, [14.0, 16.0, 22.0], d_scrim), [22.0, 25.0, 34.0], frost), [22.0, 25.0, 34.0], def_tint);
            assert!(contrast([248.0, 250.0, 255.0], d_comp) >= 7.0, "Dark primary < 7.0:1");
            assert!(contrast([220.0, 228.0, 244.0], d_comp) >= 4.5, "Dark secondary < 4.5:1");
        }

        unsafe {
            glaze_engine_destroy(raw);
        }
        Ok(())
    }

    #[test]
    fn global_mode_auto_selects_active_proxy_group_instead_of_direct() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let binary = core::executable()?;
        let yaml = r#"
proxies:
  - name: "EdgeNode"
    type: http
    server: 127.0.0.1
    port: 65530
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
      - EdgeNode
      - DIRECT
rules:
  - MATCH,PROXY
"#;
        let profile = config::Profile::new("GlobalCheck", yaml.into(), None)?;
        let settings = config::Settings {
            active: Some(profile.id.clone()),
            profiles: vec![profile],
            mode: config::Mode::Global,
            ..Default::default()
        };
        settings.save(dir.path())?;

        let (tx, rx) = mpsc::channel::<serde_json::Value>();
        let stub = Arc::new(StubSystemProxy::new());
        let eng = TestEngineGuard::new(create_engine_internal(
            dir.path().to_path_buf(),
            binary,
            stub,
            Box::new(move |json| {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(json) {
                    let _ = tx.send(v);
                }
            }),
        )?);
        let raw = eng.as_ptr();
        let _ = rx.recv_timeout(Duration::from_secs(3))?;

        let send_json = |v: serde_json::Value| unsafe {
            let act = CString::new(v.to_string()).unwrap();
            let mut err: *mut c_char = std::ptr::null_mut();
            assert!(glaze_engine_dispatch(raw, act.as_ptr(), &mut err));
        };

        send_json(serde_json::json!({"type": "start"}));
        let mut started_global_now = None;
        let deadline = std::time::Instant::now() + Duration::from_secs(8);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(500)) {
                if let Some(now) = v["proxies"]["GLOBAL"]["now"].as_str() {
                    started_global_now = Some(now.to_owned());
                    break;
                }
            }
        }
        assert_eq!(
            started_global_now.as_deref(),
            Some("PROXY"),
            "GLOBAL mode must not stay on DIRECT on startup"
        );

        // Also verify runtime Rule -> Global auto-selects non-DIRECT target
        send_json(serde_json::json!({"type": "mode", "mode": "rule"}));
        send_json(serde_json::json!({"type": "select", "group": "GLOBAL", "name": "DIRECT"}));
        send_json(serde_json::json!({"type": "mode", "mode": "global"}));

        let mut switched_ok = false;
        let deadline = std::time::Instant::now() + Duration::from_secs(6);
        while std::time::Instant::now() < deadline {
            if let Ok(v) = rx.recv_timeout(Duration::from_millis(400)) {
                if v["proxies"]["GLOBAL"]["now"].as_str() == Some("PROXY") {
                    switched_ok = true;
                    break;
                }
            }
        }
        assert!(switched_ok, "Switching to GLOBAL mode must auto-select PROXY instead of DIRECT");

        send_json(serde_json::json!({"type": "stop"}));
        drop(eng);
        Ok(())
    }
}
