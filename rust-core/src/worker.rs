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
    AddResidential {
        name: String,
        protocol: ExitProtocol,
        host: String,
        port: u16,
        username: String,
        password: String,
    },
    Residential {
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
    pub residential_name: Option<String>,
    pub residential_enabled: bool,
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

pub struct EngineHandle {
    pub actions: Sender<Action>,
    pub latest_json: Arc<Mutex<String>>,
    pub join: Option<JoinHandle<()>>,
    pub _lock: std::fs::File,
}

struct Worker {
    root: PathBuf,
    binary: PathBuf,
    sys_proxy: Arc<dyn SystemProxyBackend>,
    core: Option<Core>,
    state: StateSnapshot,
    latest_json: Arc<Mutex<String>>,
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
    let initial_json = serde_json::to_string(&initial).unwrap_or_else(|_| "{}".into());
    let latest_json = Arc::new(Mutex::new(initial_json));
    let shared_json = Arc::clone(&latest_json);

    let join = std::thread::spawn(move || {
        let mut worker = Worker {
            root,
            binary,
            sys_proxy,
            core: None,
            state: initial,
            latest_json: shared_json,
            on_emit,
        };
        if let Err(error) = worker.sys_proxy.restore(&worker.root) {
            worker.set_error(error);
        }
        match Profile::load_residential(&worker.root) {
            Ok(profile) => {
                worker.state.status.residential_name = profile.map(|p| p.name);
            }
            Err(error) => worker.set_error(error),
        }
        worker.state.status.services = worker.sys_proxy.services().unwrap_or_default();
        worker.state.logs = core::logs(&worker.root).unwrap_or_default();
        worker.state.revisions.status += 1;
        worker.state.revisions.logs += 1;
        worker.emit();

        if worker.state.settings.auto_start && worker.state.settings.active().is_some() {
            if let Err(error) = worker.handle_action(Action::Start) {
                worker.set_error(error);
            }
            worker.emit();
        }

        let mut next_poll = Instant::now() + Duration::from_millis(250);
        let mut tick_count: u32 = 0;

        loop {
            let timeout = next_poll.saturating_duration_since(Instant::now());
            match requests.recv_timeout(timeout) {
                Ok(Action::Quit) => {
                    if let Err(error) = worker.stop() {
                        worker.set_error(error);
                    }
                    worker.state.status.quitting = true;
                    worker.state.revisions.status += 1;
                    worker.emit();
                    break;
                }
                Err(RecvTimeoutError::Disconnected) => {
                    let _ = worker.stop();
                    break;
                }
                Ok(action) => {
                    worker.state.status.notice.clear();
                    worker.state.status.error = false;
                    if let Err(error) = worker.handle_action(action) {
                        worker.set_error(error);
                    }
                    worker.refresh_logs();
                    worker.emit();
                }
                Err(RecvTimeoutError::Timeout) => {}
            }

            if Instant::now() >= next_poll {
                tick_count = tick_count.wrapping_add(1);
                let mut changed = false;
                let poll_proxies = tick_count % 6 == 0;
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
                    worker.emit();
                }
                next_poll = Instant::now() + Duration::from_millis(250);
            }
        }
    });

    EngineHandle {
        actions,
        latest_json,
        join: Some(join),
        _lock: lock,
    }
}

impl Worker {
    fn emit(&self) {
        if let Ok(json) = serde_json::to_string(&self.state) {
            if let Ok(mut guard) = self.latest_json.lock() {
                *guard = json.clone();
            }
            (self.on_emit)(&json);
        }
    }

    fn set_error(&mut self, error: anyhow::Error) {
        self.state.status.notice = format!("{error:#}");
        self.state.status.error = true;
        self.state.revisions.status += 1;
    }

    fn set_notice(&mut self, msg: impl Into<String>) {
        self.state.status.notice = msg.into();
        self.state.status.error = false;
        self.state.revisions.status += 1;
    }

    fn refresh_logs(&mut self) -> bool {
        let next = core::logs(&self.root).unwrap_or_default();
        if next != self.state.logs {
            self.state.logs = next;
            self.state.revisions.logs += 1;
            true
        } else {
            false
        }
    }

    fn change_settings(&mut self, update: impl FnOnce(&mut Settings)) -> Result<()> {
        let mut next = self.state.settings.clone();
        update(&mut next);
        next.save(&self.root)?;
        if next != self.state.settings {
            self.state.settings = next;
            self.state.revisions.settings += 1;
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
        self.state.telemetry = next_telemetry;
        self.state.revisions.telemetry += 1;

        if self.state.connections != tick.connections {
            self.state.connections = tick.connections;
            self.state.revisions.connections += 1;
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
        if self.state.proxies != live.proxies {
            self.state.proxies = live.proxies;
            self.state.revisions.proxies += 1;
        }
    }

    fn stop(&mut self) -> Result<()> {
        self.sys_proxy.restore(&self.root)?;
        self.core.take();
        self.state.status.system_proxy = false;
        self.state.status.running_version = None;
        self.state.status.active_port = None;
        self.state.status.residential_enabled = false;
        self.state.status.drift_alert = None;
        self.state.revisions.status += 1;

        self.state.telemetry = TelemetrySlice::default();
        self.state.revisions.telemetry += 1;
        if !self.state.proxies.is_empty() {
            self.state.proxies.clear();
            self.state.revisions.proxies += 1;
        }
        if !self.state.connections.is_empty() {
            self.state.connections.clear();
            self.state.revisions.connections += 1;
        }
        if !self.state.rules.is_empty() {
            self.state.rules.clear();
            self.state.revisions.rules += 1;
        }
        Ok(())
    }

    fn poll(&mut self, poll_proxies: bool, check_drift: bool) -> Result<()> {
        if let Some(core) = &mut self.core {
            if core.exited()? {
                self.core.take();
                let _ = self.sys_proxy.restore(&self.root);
                self.state.status.running_version = None;
                self.state.status.active_port = None;
                self.state.status.system_proxy = false;
                self.state.status.residential_enabled = false;
                self.state.status.drift_alert = Some("Mihomo 内核异常退出，系统代理已自动恢复".into());
                self.state.revisions.status += 1;
                self.state.telemetry = TelemetrySlice::default();
                self.state.revisions.telemetry += 1;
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

            if check_drift && self.state.status.system_proxy {
                match self
                    .sys_proxy
                    .verify_enabled(&self.state.settings.service, port)
                {
                    Ok(true) => {
                        if self.state.status.drift_alert.is_some() {
                            self.state.status.drift_alert = None;
                            self.state.revisions.status += 1;
                        }
                    }
                    Ok(false) => {
                        let msg = "检测到 macOS 系统代理已被外部修改".to_string();
                        if self.state.status.drift_alert.as_deref() != Some(msg.as_str()) {
                            self.state.status.drift_alert = Some(msg.clone());
                            self.state.status.notice = msg;
                            self.state.status.error = true;
                            self.state.revisions.status += 1;
                        }
                    }
                    Err(_) => {}
                }
            }
        }
        Ok(())
    }

    fn switch_residential(&mut self, enabled: bool) -> Result<()> {
        if self.state.status.residential_enabled == enabled {
            return Ok(());
        }
        self.core()?;
        let mut settings = self.state.settings.clone();
        let residential;
        let profile = if enabled {
            settings.mode = Mode::Rule;
            residential = Profile::load_residential(&self.root)?.context("请先配置住宅出口")?;
            &residential
        } else {
            settings.active().context("请先选用服务器配置")?
        };
        let mut next = Core::start(&self.binary, &self.root, &settings, profile)?;
        let live = next.poll()?;
        let rules = next.rules().unwrap_or_default();
        if self.state.status.system_proxy {
            self.sys_proxy.switch_port(&self.root, next.port)?;
        }
        self.state.status.running_version = Some(next.version.clone());
        self.state.status.active_port = Some(next.port);
        self.state.status.residential_enabled = enabled;
        self.state.status.drift_alert = None;
        self.state.revisions.status += 1;
        self.core = Some(next);
        self.apply_snapshot(live);
        if self.state.rules != rules {
            self.state.rules = rules;
            self.state.revisions.rules += 1;
        }
        Ok(())
    }

    fn handle_action(&mut self, action: Action) -> Result<()> {
        match action {
            Action::Start => {
                self.stopped()?;
                let settings = self.state.settings.clone();
                let profile = settings
                    .active()
                    .cloned()
                    .context("请先导入配置或添加节点")?;
                let mut core = Core::start(&self.binary, &self.root, &settings, &profile)?;
                let live = core.poll()?;
                let rules = core.rules().unwrap_or_default();
                self.state.status.running_version = Some(core.version.clone());
                self.state.status.active_port = Some(core.port);
                self.state.status.drift_alert = None;
                self.state.revisions.status += 1;
                self.core = Some(core);
                self.apply_snapshot(live);
                if self.state.rules != rules {
                    self.state.rules = rules;
                    self.state.revisions.rules += 1;
                }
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
                    .state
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
            Action::AddResidential {
                name,
                protocol,
                host,
                port,
                username,
                password,
            } => {
                if self.state.status.residential_enabled {
                    bail!("请先关闭住宅 IP");
                }
                let profile = config::residential_profile(
                    &name, protocol, &host, port, &username, &password,
                )?;
                profile.save_residential(&self.root)?;
                self.state.status.residential_name = Some(profile.name);
                self.set_notice("配置已保存");
            }
            Action::Residential { enabled } => self.switch_residential(enabled)?,
            Action::Activate { id } => {
                self.stopped()?;
                if !self.state.settings.profiles.iter().any(|p| p.id == id) {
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
                if !self.state.settings.profiles.iter().any(|p| p.id == id) {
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
                if !self.state.settings.profiles.iter().any(|p| p.id == id) {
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
                if self.state.status.residential_enabled {
                    bail!("请先关闭住宅 IP 再切换代理模式");
                }
                let previous = self.state.settings.mode;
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
                if self.state.status.system_proxy {
                    bail!("请先关闭系统代理");
                }
                self.change_settings(|settings| settings.service = service)?;
            }
            Action::SystemProxy { enabled } => {
                if enabled {
                    let port = self.core()?.port;
                    self.sys_proxy
                        .enable(&self.root, &self.state.settings.service, port)?;
                } else {
                    self.sys_proxy.restore(&self.root)?;
                }
                self.state.status.system_proxy = enabled;
                self.state.status.drift_alert = None;
                self.state.revisions.status += 1;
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
                            s.background_scrim = v.clamp(0.15, 0.75);
                        }
                    }
                    if let Some(v) = card_opacity {
                        if v.is_finite() {
                            s.card_opacity = v.clamp(0.68, 0.98);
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
                if let Some(proxy) = self.state.proxies.get_mut(&group) {
                    proxy.now = name;
                    self.state.revisions.proxies += 1;
                }
            }
            Action::Delay { name } => {
                let url = self.state.settings.delay_url.clone();
                let timeout = self.state.settings.delay_timeout_ms;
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
                let url = self.state.settings.delay_url.clone();
                let timeout = self.state.settings.delay_timeout_ms;
                let count = self
                    .core()?
                    .group_delay(&group, &url, timeout)
                    .context("策略组测速失败")?;
                if let Some(core) = &mut self.core {
                    if let Ok(live) = core.poll() {
                        self.apply_snapshot(live);
                    }
                }
                self.set_notice(format!("{group} 测速完成（{count} 个节点）"));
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
                self.state.status.notice.clear();
                self.state.status.error = false;
                self.state.revisions.status += 1;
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

pub fn file_profile(path: &Path) -> Result<Profile> {
    let name = path
        .file_stem()
        .and_then(|name| name.to_str())
        .unwrap_or("本地配置");
    Profile::new(name, config::read_profile(path)?, None)
}
