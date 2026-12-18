use crate::config::{self, ExitProtocol, Mode, Profile, Settings};
use crate::core::{self, Connection, Core, Proxy, RuleItem, Snapshot};
use crate::system_proxy::SystemProxyBackend;
use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Action {
    Start,
    Stop,
    AddFile {
        path: PathBuf,
    },
    AddSubscription {
        name: String,
        url: String,
    },
    Refresh {
        id: String,
    },
    AddNode {
        name: String,
        host: String,
        port: u16,
        password: String,
    },
    SaveExitProxy {
        name: String,
        protocol: ExitProtocol,
        host: String,
        port: u16,
        username: String,
        password: String,
    },
    ClearExitProxy,
    ToggleExitProxy {
        enabled: bool,
    },
    Activate {
        id: String,
    },
    Remove {
        id: String,
    },
    RenameProfile {
        id: String,
        name: String,
    },
    UpdateProfileYaml {
        id: String,
        yaml: String,
    },
    Mode {
        mode: Mode,
    },
    Port {
        port: u16,
    },
    SystemProxy {
        enabled: bool,
    },
    Service {
        service: String,
    },
    UpdatePreferences {
        log_level: Option<String>,
        delay_url: Option<String>,
        delay_timeout_ms: Option<u32>,
        auto_start: Option<bool>,
        appearance: Option<String>,
        accent: Option<String>,
        show_menubar_speed: Option<bool>,
        dock_policy: Option<String>,
        background_mode: Option<String>,
        background_preset: Option<String>,
        background_blur: Option<f32>,
        background_scrim: Option<f32>,
        card_opacity: Option<f32>,
    },
    SetBackgroundImage {
        path: Option<PathBuf>,
    },
    Select {
        group: String,
        name: String,
    },
    Delay {
        name: String,
    },
    DelayGroup {
        group: String,
    },
    DelayAndSelectFastest {
        group: String,
    },
    SetWindowVisible {
        visible: bool,
    },
    CloseConnection {
        id: Option<String>,
    },
    ClearNotice,
    Quit,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Revisions {
    pub telemetry: u64,
    pub proxies: u64,
    pub connections: u64,
    pub rules: u64,
    pub settings: u64,
    pub logs: u64,
    pub status: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct TelemetrySlice {
    pub upload: u64,
    pub download: u64,
    pub up_rate: u64,
    pub down_rate: u64,
    pub connection_count: usize,
    pub sampled_epoch_ms: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct StatusSlice {
    pub running_version: Option<String>,
    pub active_port: Option<u16>,
    pub exit_proxy_configured: bool,
    pub exit_proxy_enabled: bool,
    pub system_proxy: bool,
    pub services: Vec<String>,
    pub data_dir: String,
    pub notice: String,
    pub error: bool,
    pub drift_alert: Option<String>,
    pub switching: bool,
    pub quitting: bool,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct StateSnapshot {
    pub revisions: Revisions,
    pub status: StatusSlice,
    pub telemetry: TelemetrySlice,
    pub settings: Settings,
    pub proxies: BTreeMap<String, Proxy>,
    pub connections: Vec<Connection>,
    pub rules: Vec<RuleItem>,
    pub logs: String,
}

#[derive(Serialize)]
struct DeltaSnapshot<'a> {
    revisions: &'a Revisions,
    #[serde(skip_serializing_if = "Option::is_none")]
    status: Option<&'a StatusSlice>,
    #[serde(skip_serializing_if = "Option::is_none")]
    telemetry: Option<&'a TelemetrySlice>,
    #[serde(skip_serializing_if = "Option::is_none")]
    settings: Option<&'a Settings>,
    #[serde(skip_serializing_if = "Option::is_none")]
    proxies: Option<&'a BTreeMap<String, Proxy>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    connections: Option<&'a Vec<Connection>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    rules: Option<&'a Vec<RuleItem>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    logs: Option<&'a str>,
}

pub struct EngineHandle {
    pub actions: Sender<Action>,
    pub shared_state: Arc<Mutex<StateSnapshot>>,
    pub join: Option<JoinHandle<()>>,
    pub _lock: std::fs::File,
}

struct Worker {
    root: PathBuf,
    binary: PathBuf,
    sys_proxy: Arc<dyn SystemProxyBackend>,
    core: Option<Core>,
    state: Arc<Mutex<StateSnapshot>>,
    emitted: Revisions,
    window_visible: bool,
    on_emit: Box<dyn Fn(&str) + Send>,
}

pub fn launch(
    root: PathBuf,
    binary: PathBuf,
    settings: Settings,
    lock: std::fs::File,
    sys_proxy: Arc<dyn SystemProxyBackend>,
    on_emit: Box<dyn Fn(&str) + Send>,
) -> EngineHandle {
    let (actions, requests) = mpsc::channel();
    let initial = StateSnapshot {
        revisions: Revisions {
            telemetry: 1,
            proxies: 1,
            connections: 1,
            rules: 1,
            settings: 1,
            logs: 1,
            status: 1,
        },
        status: StatusSlice {
            data_dir: root.display().to_string(),
            ..StatusSlice::default()
        },
        settings,
        ..StateSnapshot::default()
    };
    let shared_state = Arc::new(Mutex::new(initial));
    let worker_state = Arc::clone(&shared_state);

    let join = std::thread::spawn(move || {
        let mut worker = Worker {
            root,
            binary,
            sys_proxy,
            core: None,
            state: worker_state,
            emitted: Revisions::default(),
            window_visible: true,
            on_emit,
        };
        if let Err(error) = worker.sys_proxy.restore(&worker.root) {
            worker.set_error(error);
        }
        let services = worker.sys_proxy.services().unwrap_or_default();
        let initial_logs = core::logs(&worker.root).unwrap_or_default();
        let exit_configured = match Profile::load_exit_proxy(&worker.root) {
            Ok(p) => p.is_some(),
            Err(error) => {
                worker.set_error(error);
                false
            }
        };
        let auto_start_ready = {
            let mut st = worker.lock_state();
            st.status.services = services;
            st.status.exit_proxy_configured = exit_configured;
            st.logs = initial_logs;
            st.revisions.status += 1;
            st.revisions.logs += 1;
            st.settings.auto_start && st.settings.active().is_some()
        };
        worker.emit_delta();

        if auto_start_ready {
            if let Err(error) = worker.handle_action(Action::Start) {
                worker.set_error(error);
            }
            worker.emit_delta();
        }

        let mut next_poll = Instant::now() + worker.poll_interval();
        let mut tick_count: u32 = 0;

        loop {
            let timeout = next_poll.saturating_duration_since(Instant::now());
            match requests.recv_timeout(timeout) {
                Ok(Action::Quit) => {
                    if let Err(error) = worker.stop() {
                        worker.set_error(error);
                    }
                    {
                        let mut st = worker.lock_state();
                        st.status.quitting = true;
                        st.revisions.status += 1;
                    }
                    worker.emit_delta();
                    break;
                }
                Err(RecvTimeoutError::Disconnected) => {
                    let _ = worker.stop();
                    break;
                }
                Ok(action) => {
                    let clear_notice = !matches!(action, Action::SetWindowVisible { .. });
                    if clear_notice {
                        let mut st = worker.lock_state();
                        if !st.status.notice.is_empty() || st.status.error {
                            st.status.notice.clear();
                            st.status.error = false;
                            st.revisions.status += 1;
                        }
                    }
                    if let Err(error) = worker.handle_action(action) {
                        worker.set_error(error);
                    }
                    if worker.window_visible {
                        worker.refresh_logs();
                    }
                    worker.emit_delta();
                    next_poll = Instant::now() + worker.poll_interval();
                }
                Err(RecvTimeoutError::Timeout) => {}
            }

            if Instant::now() >= next_poll {
                tick_count = tick_count.wrapping_add(1);
                let mut changed = false;
                let poll_proxies = worker.window_visible && (tick_count % 6 == 0);
                let check_drift = tick_count % 20 == 0;
                if let Err(error) = worker.poll(poll_proxies, check_drift) {
                    worker.set_error(error);
                    changed = true;
                } else if worker.core.is_some() {
                    changed = true;
                }
                if poll_proxies && worker.refresh_logs() {
                    changed = true;
                }
                if changed {
                    worker.emit_delta();
                }
                next_poll = Instant::now() + worker.poll_interval();
            }
        }
    });

    EngineHandle {
        actions,
        shared_state,
        join: Some(join),
        _lock: lock,
    }
}

impl Worker {
    fn lock_state(&self) -> std::sync::MutexGuard<'_, StateSnapshot> {
        self.state
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn poll_interval(&self) -> Duration {
        if self.core.is_none() {
            return Duration::from_millis(1000);
        }
        if self.window_visible {
            Duration::from_millis(500)
        } else {
            let show_speed = self.lock_state().settings.show_menubar_speed;
            if show_speed {
                Duration::from_millis(1000)
            } else {
                Duration::from_millis(3000)
            }
        }
    }

    fn emit_delta(&mut self) {
        let prev = self.emitted.clone();
        let emitted_pair = {
            let st = self.lock_state();
            let rev = &st.revisions;
            if rev == &prev {
                None
            } else {
                let delta = DeltaSnapshot {
                    revisions: rev,
                    status: (rev.status != prev.status).then_some(&st.status),
                    telemetry: (rev.telemetry != prev.telemetry).then_some(&st.telemetry),
                    settings: (rev.settings != prev.settings).then_some(&st.settings),
                    proxies: (rev.proxies != prev.proxies).then_some(&st.proxies),
                    connections: (rev.connections != prev.connections)
                        .then_some(&st.connections),
                    rules: (rev.rules != prev.rules).then_some(&st.rules),
                    logs: (rev.logs != prev.logs).then_some(st.logs.as_str()),
                };
                serde_json::to_string(&delta).ok().map(|json| (rev.clone(), json))
            }
        };
        if let Some((next_rev, json)) = emitted_pair {
            self.emitted = next_rev;
            (self.on_emit)(&json);
        }
    }

    fn set_error(&mut self, error: anyhow::Error) {
        let mut st = self.lock_state();
        st.status.notice = format!("{error:#}");
        st.status.error = true;
        st.revisions.status += 1;
    }

    fn set_notice(&mut self, msg: impl Into<String>) {
        let mut st = self.lock_state();
        st.status.notice = msg.into();
        st.status.error = false;
        st.revisions.status += 1;
    }

    fn refresh_logs(&mut self) -> bool {
        let next = core::logs(&self.root).unwrap_or_default();
        let mut st = self.lock_state();
        if next != st.logs {
            st.logs = next;
            st.revisions.logs += 1;
            true
        } else {
            false
        }
    }

    fn change_settings(&mut self, update: impl FnOnce(&mut Settings)) -> Result<()> {
        let mut next = self.lock_state().settings.clone();
        update(&mut next);
        next.save(&self.root)?;
        let mut st = self.lock_state();
        if next != st.settings {
            st.settings = next;
            st.revisions.settings += 1;
        }
        Ok(())
    }

    fn stopped(&self) -> Result<()> {
        if self.core.is_some() {
            bail!("请先停止代理");
        }
        Ok(())
    }

    fn core(&self) -> Result<&Core> {
        self.core.as_ref().context("请先启动代理")
    }

    fn apply_traffic_tick(&mut self, tick: core::TrafficTick) {
        let epoch_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0);
        let next_telemetry = TelemetrySlice {
            upload: tick.upload,
            download: tick.download,
            up_rate: tick.up_rate,
            down_rate: tick.down_rate,
            connection_count: tick.connections.len(),
            sampled_epoch_ms: epoch_ms,
        };
        let mut st = self.lock_state();
        st.telemetry = next_telemetry;
        st.revisions.telemetry += 1;

        if self.window_visible {
            if st.connections != tick.connections {
                st.connections = tick.connections;
                st.revisions.connections += 1;
            }
        } else if !st.connections.is_empty() {
            st.connections.clear();
            st.connections.shrink_to_fit();
            st.revisions.connections += 1;
        }
    }

    fn apply_snapshot(&mut self, live: Snapshot) {
        self.apply_traffic_tick(core::TrafficTick {
            connections: live.connections,
            upload: live.upload,
            download: live.download,
            up_rate: live.up_rate,
            down_rate: live.down_rate,
        });
        let mut st = self.lock_state();
        if st.proxies != live.proxies {
            st.proxies = live.proxies;
            st.revisions.proxies += 1;
        }
    }

    fn stop(&mut self) -> Result<()> {
        self.sys_proxy.restore(&self.root)?;
        self.core.take();
        let mut st = self.lock_state();
        st.status.system_proxy = false;
        st.status.running_version = None;
        st.status.active_port = None;
        st.status.exit_proxy_enabled = false;
        st.status.drift_alert = None;
        st.revisions.status += 1;

        st.telemetry = TelemetrySlice::default();
        st.revisions.telemetry += 1;
        if !st.proxies.is_empty() {
            st.proxies.clear();
            st.revisions.proxies += 1;
        }
        if !st.connections.is_empty() {
            st.connections.clear();
            st.connections.shrink_to_fit();
            st.revisions.connections += 1;
        }
        if !st.rules.is_empty() {
            st.rules.clear();
            st.rules.shrink_to_fit();
            st.revisions.rules += 1;
        }
        Ok(())
    }

    fn poll(&mut self, poll_proxies: bool, check_drift: bool) -> Result<()> {
        if let Some(core) = &mut self.core {
            if core.exited()? {
                self.core.take();
                let _ = self.sys_proxy.restore(&self.root);
                let mut st = self.lock_state();
                st.status.running_version = None;
                st.status.active_port = None;
                st.status.system_proxy = false;
                st.status.exit_proxy_enabled = false;
                st.status.drift_alert = Some("Mihomo 内核异常退出，系统代理已自动恢复".into());
                st.revisions.status += 1;
                st.telemetry = TelemetrySlice::default();
                st.revisions.telemetry += 1;
                bail!("Mihomo 已退出，请查看日志页");
            }
            let port = core.port;
            if poll_proxies {
                let live = core.poll()?;
                self.apply_snapshot(live);
            } else {
                let tick = core.poll_traffic()?;
                self.apply_traffic_tick(tick);
            }

            if check_drift {
                let (sys_enabled, service) = {
                    let st = self.lock_state();
                    (st.status.system_proxy, st.settings.service.clone())
                };
                if sys_enabled {
                    match self.sys_proxy.verify_enabled(&service, port) {
                        Ok(true) => {
                            let mut st = self.lock_state();
                            if st.status.drift_alert.is_some() {
                                st.status.drift_alert = None;
                                st.revisions.status += 1;
                            }
                        }
                        Ok(false) => {
                            let msg = "检测到 macOS 系统代理已被外部修改".to_string();
                            let mut st = self.lock_state();
                            if st.status.drift_alert.as_deref() != Some(msg.as_str()) {
                                st.status.drift_alert = Some(msg.clone());
                                st.status.notice = msg;
                                st.status.error = true;
                                st.revisions.status += 1;
                            }
                        }
                        Err(_) => {}
                    }
                }
            }
        }
        Ok(())
    }

    fn ensure_global_selected(core: &Core, proxies: &BTreeMap<String, core::Proxy>) -> bool {
        let Some(target) = pick_default_global_target(proxies) else {
            return false;
        };
        core.select("GLOBAL", &target).is_ok()
    }

    fn switch_exit_proxy(&mut self, enabled: bool) -> Result<()> {
        if self.lock_state().status.exit_proxy_enabled == enabled {
            return Ok(());
        }
        self.core()?;
        let mut settings = self.lock_state().settings.clone();
        let exit_profile;
        let profile = if enabled {
            settings.mode = Mode::Rule;
            exit_profile = Profile::load_exit_proxy(&self.root)?.context("请先在「设置」页配置住宅 IP 出口")?;
            &exit_profile
        } else {
            settings.active().context("请先选用常规代理配置")?
        };
        let mut next = Core::start(&self.binary, &self.root, &settings, profile)?;
        let mut live = next.poll()?;
        if !enabled && settings.mode == Mode::Global && Self::ensure_global_selected(&next, &live.proxies) {
            if let Ok(refreshed) = next.poll() {
                live = refreshed;
            }
        }
        let rules = next.rules().unwrap_or_default();
        if self.lock_state().status.system_proxy {
            self.sys_proxy.switch_port(&self.root, next.port)?;
        }
        {
            let mut st = self.lock_state();
            st.status.running_version = Some(next.version.clone());
            st.status.active_port = Some(next.port);
            st.status.exit_proxy_enabled = enabled;
            st.status.drift_alert = None;
            st.revisions.status += 1;
            if st.rules != rules {
                st.rules = rules;
                st.revisions.rules += 1;
            }
        }
        self.core = Some(next);
        self.apply_snapshot(live);
        Ok(())
    }

    fn handle_action(&mut self, action: Action) -> Result<()> {
        match action {
            Action::Start => {
                self.stopped()?;
                let settings = self.lock_state().settings.clone();
                let profile = settings
                    .active()
                    .cloned()
                    .context("请先导入配置或添加节点")?;
                let mut core = Core::start(&self.binary, &self.root, &settings, &profile)?;
                let mut live = core.poll()?;
                if settings.mode == Mode::Global && Self::ensure_global_selected(&core, &live.proxies) {
                    if let Ok(refreshed) = core.poll() {
                        live = refreshed;
                    }
                }
                let rules = core.rules().unwrap_or_default();
                {
                    let mut st = self.lock_state();
                    st.status.running_version = Some(core.version.clone());
                    st.status.active_port = Some(core.port);
                    st.status.drift_alert = None;
                    st.revisions.status += 1;
                    if st.rules != rules {
                        st.rules = rules;
                        st.revisions.rules += 1;
                    }
                }
                self.core = Some(core);
                self.apply_snapshot(live);
            }
            Action::Stop => self.stop()?,
            Action::AddFile { path } => {
                let profile = file_profile(&path)?;
                self.add_profile(profile)?;
            }
            Action::AddSubscription { name, url } => {
                let url = url.trim().to_owned();
                let profile = Profile::new(&name, config::download(&url)?, Some(url))?;
                self.add_profile(profile)?;
            }
            Action::Refresh { id } => {
                let p = self
                    .lock_state()
                    .settings
                    .profiles
                    .iter()
                    .find(|profile| profile.id == id)
                    .context("找不到此配置")?
                    .clone();
                let url = p.subscription.as_deref().context("此配置没有订阅链接")?;
                let yaml = Profile::new(&p.name, config::download(url)?, None)?.yaml;
                self.change_settings(|settings| {
                    if let Some(profile) = settings.profiles.iter_mut().find(|p| p.id == id) {
                        profile.yaml = yaml;
                    }
                })?;
                self.set_notice(if self.core.is_some() {
                    "订阅已更新，下次启动生效"
                } else {
                    "订阅已更新"
                });
            }
            Action::AddNode {
                name,
                host,
                port,
                password,
            } => {
                let profile = config::ss_profile(&name, &host, port, &password)?;
                self.add_profile(profile)?;
            }
            Action::SaveExitProxy {
                name,
                protocol,
                host,
                port,
                username,
                password,
            } => {
                if self.lock_state().status.exit_proxy_enabled {
                    bail!("请先关闭住宅 IP 出口再修改配置");
                }
                let profile = config::exit_proxy_profile(
                    &name, protocol, &host, port, &username, &password,
                )?;
                profile.save_exit_proxy(&self.root)?;
                {
                    let mut st = self.lock_state();
                    st.status.exit_proxy_configured = true;
                    st.revisions.status += 1;
                }
                self.set_notice("住宅 IP 出口配置已保存");
            }
            Action::ClearExitProxy => {
                if self.lock_state().status.exit_proxy_enabled {
                    bail!("请先关闭住宅 IP 出口再清除配置");
                }
                Profile::clear_exit_proxy(&self.root)?;
                {
                    let mut st = self.lock_state();
                    st.status.exit_proxy_configured = false;
                    st.revisions.status += 1;
                }
                self.set_notice("已清除住宅 IP 出口配置");
            }
            Action::ToggleExitProxy { enabled } => self.switch_exit_proxy(enabled)?,
            Action::Activate { id } => {
                self.stopped()?;
                if !self.lock_state().settings.profiles.iter().any(|p| p.id == id) {
                    bail!("找不到此配置");
                }
                self.change_settings(|settings| settings.active = Some(id))?;
            }
            Action::Remove { id } => {
                self.stopped()?;
                self.change_settings(|settings| {
                    settings.profiles.retain(|profile| profile.id != id);
                    if settings.active.as_ref() == Some(&id) {
                        settings.active = settings.profiles.first().map(|p| p.id.clone());
                    }
                })?;
                let path = self.root.join("profiles").join(id);
                if path.is_dir() {
                    std::fs::remove_dir_all(path)?;
                }
            }
            Action::RenameProfile { id, name } => {
                let valid = Profile::validate_name(&name)?;
                if !self.lock_state().settings.profiles.iter().any(|p| p.id == id) {
                    bail!("找不到此配置");
                }
                self.change_settings(|settings| {
                    if let Some(p) = settings.profiles.iter_mut().find(|p| p.id == id) {
                        p.name = valid;
                    }
                })?;
                self.set_notice("配置名称已更新");
            }
            Action::UpdateProfileYaml { id, yaml } => {
                Profile::validate_yaml(&yaml)?;
                if !self.lock_state().settings.profiles.iter().any(|p| p.id == id) {
                    bail!("找不到此配置");
                }
                self.change_settings(|settings| {
                    if let Some(p) = settings.profiles.iter_mut().find(|p| p.id == id) {
                        p.yaml = yaml;
                    }
                })?;
                self.set_notice(if self.core.is_some() {
                    "YAML 已保存，下次启动代理生效"
                } else {
                    "YAML 已保存"
                });
            }
            Action::Mode { mode } => {
                if self.lock_state().status.exit_proxy_enabled {
                    bail!("请先关闭住宅 IP 出口再切换代理模式");
                }
                let previous = self.lock_state().settings.mode;
                if previous == mode {
                    return Ok(());
                }
                if let Some(core) = &self.core {
                    core.mode(mode)?;
                }
                if let Err(error) = self.change_settings(|settings| settings.mode = mode) {
                    if let Some(core) = &self.core {
                        let _ = core.mode(previous);
                    }
                    return Err(error);
                }
                if let Some(core) = &self.core {
                    if mode == Mode::Global {
                        let current_proxies = core
                            .poll_proxies()
                            .unwrap_or_else(|_| self.lock_state().proxies.clone());
                        if Self::ensure_global_selected(core, &current_proxies) {
                            if let Ok(updated) = core.poll_proxies() {
                                let mut st = self.lock_state();
                                st.proxies = updated;
                                st.revisions.proxies += 1;
                            }
                        }
                    }
                    let _ = core.close(None);
                }
            }
            Action::Port { port } => {
                self.stopped()?;
                if port < 1024 {
                    bail!("本地代理端口须在 1024–65535 之间");
                }
                self.change_settings(|settings| settings.port = port)?;
                self.set_notice(format!("本地端口已保存为 {port}"));
            }
            Action::Service { service } => {
                if self.lock_state().status.system_proxy {
                    bail!("请先关闭系统代理");
                }
                self.change_settings(|settings| settings.service = service)?;
            }
            Action::SystemProxy { enabled } => {
                if enabled {
                    let port = self.core()?.port;
                    let service = self.lock_state().settings.service.clone();
                    self.sys_proxy.enable(&self.root, &service, port)?;
                } else {
                    self.sys_proxy.restore(&self.root)?;
                }
                let mut st = self.lock_state();
                st.status.system_proxy = enabled;
                st.status.drift_alert = None;
                st.revisions.status += 1;
            }
            Action::UpdatePreferences {
                log_level,
                delay_url,
                delay_timeout_ms,
                auto_start,
                appearance,
                accent,
                show_menubar_speed,
                dock_policy,
                background_mode,
                background_preset,
                background_blur,
                background_scrim,
                card_opacity,
            } => {
                self.change_settings(|s| {
                    if let Some(v) = log_level {
                        if matches!(v.as_str(), "silent" | "error" | "warning" | "info" | "debug") {
                            s.log_level = v;
                        }
                    }
                    if let Some(v) = delay_url {
                        let trimmed = v.trim();
                        if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
                            s.delay_url = trimmed.to_owned();
                        }
                    }
                    if let Some(v) = delay_timeout_ms {
                        s.delay_timeout_ms = v.clamp(1000, 15000);
                    }
                    if let Some(v) = auto_start {
                        s.auto_start = v;
                    }
                    if let Some(v) = appearance {
                        if matches!(v.as_str(), "system" | "light" | "dark") {
                            s.appearance = v;
                        }
                    }
                    if let Some(v) = accent {
                        s.accent = v;
                    }
                    if let Some(v) = show_menubar_speed {
                        s.show_menubar_speed = v;
                    }
                    if let Some(v) = dock_policy {
                        if matches!(v.as_str(), "regular" | "accessory") {
                            s.dock_policy = v;
                        }
                    }
                    if let Some(v) = background_mode {
                        if matches!(v.as_str(), "none" | "preset" | "image") {
                            s.background_mode = v;
                        }
                    }
                    if let Some(v) = background_preset {
                        if matches!(
                            v.as_str(),
                            "mist_blue"
                                | "morning_mint"
                                | "lavender_silk"
                                | "warm_sand"
                                | "deep_twilight"
                        ) {
                            s.background_preset = v;
                        }
                    }
                    if let Some(v) = background_blur {
                        if v.is_finite() {
                            s.background_blur = v.clamp(0.0, 40.0);
                        }
                    }
                    if let Some(v) = background_scrim {
                        if v.is_finite() {
                            s.background_scrim = v.clamp(0.05, 0.70);
                        }
                    }
                    if let Some(v) = card_opacity {
                        if v.is_finite() {
                            s.card_opacity = v.clamp(0.10, 0.85);
                        }
                    }
                })?;
            }
            Action::SetBackgroundImage { path } => {
                let bg_dir = self.root.join("backgrounds");
                match path {
                    Some(src) => {
                        let meta = std::fs::metadata(&src).context("无法读取所选图片文件")?;
                        if meta.len() > 32 * 1024 * 1024 {
                            bail!("背景图片不能超过 32 MiB");
                        }
                        let ext = src
                            .extension()
                            .and_then(|e| e.to_str())
                            .map(str::to_lowercase)
                            .filter(|e| matches!(e.as_str(), "png" | "jpg" | "jpeg" | "heic" | "webp"))
                            .context("仅支持 PNG / JPG / HEIC / WebP 背景图片")?;
                        config::private_dir(&bg_dir)?;
                        // Clean previous cached custom backgrounds
                        if let Ok(entries) = std::fs::read_dir(&bg_dir) {
                            for entry in entries.flatten() {
                                let _ = std::fs::remove_file(entry.path());
                            }
                        }
                        let dest = bg_dir.join(format!("custom.{ext}"));
                        let bytes = std::fs::read(&src).context("读取背景图片失败")?;
                        config::atomic_write(&dest, &bytes)?;
                        let dest_str = dest.display().to_string();
                        self.change_settings(|s| {
                            s.background_image = Some(dest_str);
                            s.background_mode = "image".into();
                        })?;
                        self.set_notice("背景图片已应用");
                    }
                    None => {
                        if let Ok(entries) = std::fs::read_dir(&bg_dir) {
                            for entry in entries.flatten() {
                                let _ = std::fs::remove_file(entry.path());
                            }
                        }
                        self.change_settings(|s| {
                            s.background_image = None;
                            if s.background_mode == "image" {
                                s.background_mode = "preset".into();
                            }
                        })?;
                        self.set_notice("已清除自定义背景图片");
                    }
                }
            }
            Action::Select { group, name } => {
                self.core()?.select(&group, &name)?;
                let mut st = self.lock_state();
                if let Some(proxy) = st.proxies.get_mut(&group) {
                    proxy.now = name;
                    st.revisions.proxies += 1;
                }
            }
            Action::Delay { name } => {
                let (url, timeout) = {
                    let st = self.lock_state();
                    (st.settings.delay_url.clone(), st.settings.delay_timeout_ms)
                };
                let delay = self
                    .core()?
                    .delay(&name, &url, timeout)
                    .context("节点测速失败")?;
                if let Some(core) = &mut self.core {
                    if let Ok(live) = core.poll() {
                        self.apply_snapshot(live);
                    }
                }
                self.set_notice(format!("{name}  ·  {delay} ms"));
            }
            Action::DelayGroup { group } => {
                let (url, timeout) = {
                    let st = self.lock_state();
                    (st.settings.delay_url.clone(), st.settings.delay_timeout_ms)
                };
                let delays = self
                    .core()?
                    .group_delay(&group, &url, timeout)
                    .context("策略组测速失败")?;
                if let Some(core) = &mut self.core {
                    if let Ok(live) = core.poll() {
                        self.apply_snapshot(live);
                    }
                }
                self.set_notice(format!("{group} 测速完成（{} 个节点）", delays.len()));
            }
            Action::DelayAndSelectFastest { group } => {
                let (url, timeout) = {
                    let st = self.lock_state();
                    (st.settings.delay_url.clone(), st.settings.delay_timeout_ms)
                };
                let delays = self
                    .core()?
                    .group_delay(&group, &url, timeout)
                    .context("策略组测速失败")?;
                let best = delays
                    .iter()
                    .filter(|(name, ms)| **ms > 0 && name.as_str() != "DIRECT" && name.as_str() != "REJECT")
                    .min_by_key(|(_, ms)| **ms)
                    .or_else(|| delays.iter().filter(|(_, ms)| **ms > 0).min_by_key(|(_, ms)| **ms));
                if let Some((fastest_name, fastest_ms)) = best {
                    self.core()?.select(&group, fastest_name)?;
                    if let Some(core) = &mut self.core {
                        if let Ok(live) = core.poll() {
                            self.apply_snapshot(live);
                        }
                    }
                    self.set_notice(format!("已选最快节点：{fastest_name}（{fastest_ms} ms）"));
                } else {
                    if let Some(core) = &mut self.core {
                        if let Ok(live) = core.poll() {
                            self.apply_snapshot(live);
                        }
                    }
                    bail!("{group} 暂无可用节点（全部超时）");
                }
            }
            Action::SetWindowVisible { visible } => {
                self.window_visible = visible;
                if visible {
                    if let Some(core) = &mut self.core {
                        if let Ok(live) = core.poll() {
                            self.apply_snapshot(live);
                        }
                    }
                    self.refresh_logs();
                } else {
                    let mut st = self.lock_state();
                    if !st.connections.is_empty() {
                        st.connections.clear();
                        st.connections.shrink_to_fit();
                        st.revisions.connections += 1;
                    }
                }
            }
            Action::CloseConnection { id } => {
                self.core()?.close(id.as_deref())?;
                if let Some(core) = &mut self.core {
                    if let Ok(live) = core.poll() {
                        self.apply_snapshot(live);
                    }
                }
            }
            Action::ClearNotice => {
                let mut st = self.lock_state();
                st.status.notice.clear();
                st.status.error = false;
                st.revisions.status += 1;
            }
            Action::Quit => unreachable!(),
        }
        Ok(())
    }

    fn add_profile(&mut self, profile: Profile) -> Result<()> {
        self.change_settings(|settings| {
            if settings.active.is_none() {
                settings.active = Some(profile.id.clone());
            }
            settings.profiles.push(profile);
        })?;
        self.set_notice("配置已保存");
        Ok(())
    }
}

pub(crate) fn pick_default_global_target(proxies: &BTreeMap<String, core::Proxy>) -> Option<String> {
    let global = proxies.get("GLOBAL")?;
    let is_builtin = |name: &str| {
        matches!(
            name,
            "" | "DIRECT" | "REJECT" | "REJECT-DROP" | "PASS" | "COMPATIBLE" | "GLOBAL"
        )
    };
    if !is_builtin(global.now.as_str()) {
        return None;
    }
    let all = global.all.as_ref()?;
    if let Some(group_name) = all.iter().find(|name| {
        !is_builtin(name)
            && proxies
                .get(name.as_str())
                .map(|p| p.all.is_some() && !is_builtin(p.now.as_str()))
                .unwrap_or(false)
    }) {
        return Some(group_name.clone());
    }
    if let Some(group_name) = all.iter().find(|name| {
        !is_builtin(name)
            && proxies
                .get(name.as_str())
                .map(|p| p.all.is_some())
                .unwrap_or(false)
    }) {
        return Some(group_name.clone());
    }
    all.iter().find(|name| !is_builtin(name)).cloned()
}

pub fn file_profile(path: &Path) -> Result<Profile> {
    let name = path
        .file_stem()
        .and_then(|name| name.to_str())
        .unwrap_or("本地配置");
    Profile::new(name, config::read_profile(path)?, None)
}
