use crate::config::{self, Mode, Profile, Settings};
use anyhow::{bail, Context, Result};
use reqwest::blocking::{Client, RequestBuilder};
use reqwest::{Method, Url};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs::{File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom};
use std::net::{TcpListener, UdpSocket};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(default)]
pub struct Proxy {
    #[serde(rename = "type")]
    pub kind: String,
    pub all: Option<Vec<String>>,
    pub now: String,
    pub history: Vec<Delay>,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub struct Delay {
    pub delay: u64,
}

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(default)]
pub struct RuleItem {
    #[serde(rename = "type")]
    pub kind: String,
    pub payload: String,
    pub proxy: String,
}

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct ConnectionList {
    upload_total: u64,
    download_total: u64,
    connections: Option<Vec<Connection>>,
}

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(default)]
pub struct Connection {
    pub id: String,
    pub metadata: Metadata,
    pub upload: u64,
    pub download: u64,
    pub chains: Vec<String>,
    pub rule: String,
}

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Metadata {
    pub host: String,
    #[serde(rename = "destinationIP")]
    pub destination_ip: String,
    pub network: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct TrafficTick {
    pub connections: Vec<Connection>,
    pub upload: u64,
    pub download: u64,
    pub up_rate: u64,
    pub down_rate: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Snapshot {
    pub proxies: BTreeMap<String, Proxy>,
    pub connections: Vec<Connection>,
    pub upload: u64,
    pub download: u64,
    pub up_rate: u64,
    pub down_rate: u64,
}

struct Api {
    client: Client,
    base: Url,
    token: String,
}

impl Api {
    fn request(&self, method: Method, segments: &[&str]) -> RequestBuilder {
        let mut url = self.base.clone();
        url.path_segments_mut()
            .expect("HTTP URL")
            .pop_if_empty()
            .extend(segments);
        self.client.request(method, url).bearer_auth(&self.token)
    }

    fn get<T: DeserializeOwned>(&self, path: &[&str]) -> Result<T> {
        Ok(self
            .request(Method::GET, path)
            .send()?
            .error_for_status()?
            .json()?)
    }
}

struct ChildGuard(Child);

impl Drop for ChildGuard {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

pub struct Core {
    child: ChildGuard,
    api: Api,
    tunnel: Option<ChildGuard>,
    _runtime: tempfile::NamedTempFile,
    previous: Option<(Instant, u64, u64)>,
    ema_up: f64,
    ema_down: f64,
    pub version: String,
    pub port: u16,
}

fn reserve_proxy_port(preferred: u16) -> Result<(TcpListener, UdpSocket)> {
    let bind = |port| -> io::Result<_> {
        let tcp = TcpListener::bind(("127.0.0.1", port))?;
        let udp = UdpSocket::bind(tcp.local_addr()?)?;
        Ok((tcp, udp))
    };
    for port in std::iter::once(preferred).chain(std::iter::repeat_n(0, 8)) {
        match bind(port) {
            Ok(reservation) => return Ok(reservation),
            Err(error) if error.kind() == io::ErrorKind::AddrInUse => continue,
            Err(error) => return Err(error).context("无法绑定本地代理端口"),
        }
    }
    bail!("无法找到空闲的本地代理端口")
}

impl Core {
    pub fn start(
        binary: &Path,
        root: &Path,
        settings: &Settings,
        profile: &Profile,
    ) -> Result<Self> {
        if settings.port < 1024 {
            bail!("本地代理端口须在 1024–65535 之间");
        }
        let proxy_reservation = reserve_proxy_port(settings.port)?;
        let port = proxy_reservation.0.local_addr()?.port();
        let api_reservation = TcpListener::bind(("127.0.0.1", 0))?;
        let api_port = api_reservation.local_addr()?.port();
        let token = config::random_id()?;
        let logs = root.join("mihomo.log");
        let log = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .mode(0o600)
            .open(&logs)?;
        use std::os::unix::fs::PermissionsExt;
        log.set_permissions(std::fs::Permissions::from_mode(0o600))?;
        let (tunnel, forwarded_port) = match &profile.tunnel {
            Some(tunnel) => {
                let (process, port) = open_tunnel(tunnel, &log)?;
                (Some(process), Some(port))
            }
            None => (None, None),
        };
        let work = root.join("profiles").join(&profile.id);
        config::private_dir(&work)?;
        let mut runtime = tempfile::Builder::new()
            .prefix("runtime-")
            .suffix(".yaml")
            .tempfile_in(&work)?;
        runtime.as_file().set_permissions(std::fs::Permissions::from_mode(0o600))?;
        use std::io::Write;
        runtime.write_all(
            config::runtime(profile, settings, port, api_port, &token, forwarded_port)?
                .as_bytes(),
        )?;
        runtime.as_file().sync_all()?;

        let check = Command::new(binary)
            .args(["-t", "-d"])
            .arg(&work)
            .arg("-f")
            .arg(runtime.path())
            .stdout(Stdio::from(log.try_clone()?))
            .stderr(Stdio::from(log.try_clone()?))
            .status()
            .context("无法运行 Mihomo 检查配置")?;
        if !check.success() {
            bail!("配置文件校验未通过，请查看日志页");
        }

        drop(proxy_reservation);
        drop(api_reservation);

        let mut child = ChildGuard(
            Command::new(binary)
                .arg("-d")
                .arg(&work)
                .arg("-f")
                .arg(runtime.path())
                .stdout(Stdio::from(log.try_clone()?))
                .stderr(Stdio::from(log))
                .spawn()
                .context("无法启动 Mihomo")?,
        );
        let api = Api {
            client: Client::builder()
                .no_proxy()
                .timeout(Duration::from_secs(2))
                .build()?,
            base: Url::parse(&format!("http://127.0.0.1:{api_port}/"))?,
            token,
        };
        let deadline = Instant::now() + Duration::from_secs(6);
        let version = loop {
            if child.0.try_wait()?.is_some() {
                bail!("Mihomo 启动后退出，请查看日志页");
            }
            #[derive(Deserialize)]
            struct Version {
                version: String,
            }
            if let Ok(info) = api.get::<Version>(&["version"]) {
                break info.version;
            }
            if Instant::now() >= deadline {
                bail!("本地代理启动超时，请查看日志页");
            }
            thread::sleep(Duration::from_millis(80));
        };
        let core = Self {
            child,
            api,
            tunnel,
            _runtime: runtime,
            previous: None,
            ema_up: 0.0,
            ema_down: 0.0,
            version,
            port,
        };
        if settings.mode == Mode::Global {
            core.ensure_global_selected();
        }
        Ok(core)
    }

    pub fn exited(&mut self) -> Result<bool> {
        if self.child.0.try_wait()?.is_some() {
            return Ok(true);
        }
        match &mut self.tunnel {
            Some(tunnel) => Ok(tunnel.0.try_wait()?.is_some()),
            None => Ok(false),
        }
    }

    pub fn mode(&self, mode: Mode) -> Result<()> {
        self.api
            .request(Method::PATCH, &["configs"])
            .json(&serde_json::json!({"mode": mode.key()}))
            .send()?
            .error_for_status()?;
        if mode == Mode::Global {
            self.ensure_global_selected();
        }
        Ok(())
    }

    fn ensure_global_selected(&self) {
        let Ok(proxies) = self.poll_proxies() else {
            return;
        };
        let Some(target) = pick_default_global_target(&proxies) else {
            return;
        };
        let _ = self.select("GLOBAL", &target);
    }

    pub fn select(&self, group: &str, name: &str) -> Result<()> {
        self.api
            .request(Method::PUT, &["proxies", group])
            .json(&serde_json::json!({"name": name}))
            .send()?
            .error_for_status()?;
        Ok(())
    }

    pub fn delay(&self, name: &str, url: &str, timeout_ms: u32) -> Result<u64> {
        let timeout_str = timeout_ms.to_string();
        let req_timeout = Duration::from_millis(timeout_ms as u64 + 2500);
        let response: Delay = self
            .api
            .request(Method::GET, &["proxies", name, "delay"])
            .timeout(req_timeout)
            .query(&[("url", url), ("timeout", timeout_str.as_str())])
            .send()?
            .error_for_status()?
            .json()?;
        Ok(response.delay)
    }

    pub fn group_delay(&self, group: &str, url: &str, timeout_ms: u32) -> Result<BTreeMap<String, u64>> {
        let timeout_str = timeout_ms.to_string();
        let req_timeout = Duration::from_millis(timeout_ms as u64 + 3500);
        let response: BTreeMap<String, u64> = self
            .api
            .request(Method::GET, &["group", group, "delay"])
            .timeout(req_timeout)
            .query(&[("url", url), ("timeout", timeout_str.as_str())])
            .send()?
            .error_for_status()?
            .json()?;
        Ok(response)
    }

    pub fn rules(&self) -> Result<Vec<RuleItem>> {
        #[derive(Deserialize)]
        struct RulesResp {
            #[serde(default)]
            rules: Vec<RuleItem>,
        }
        let resp: RulesResp = self.api.get(&["rules"])?;
        Ok(resp.rules)
    }

    pub fn close(&self, id: Option<&str>) -> Result<()> {
        let mut path = vec!["connections"];
        path.extend(id);
        self.api
            .request(Method::DELETE, &path)
            .send()?
            .error_for_status()?;
        Ok(())
    }

    /// Lightweight high-frequency telemetry tick (250ms) reading only `/connections`
    /// byte totals with mild EMA smoothing so sub-second bursts stay crisp without jitter.
    pub fn poll_traffic(&mut self) -> Result<TrafficTick> {
        let traffic: ConnectionList = self.api.get(&["connections"])?;
        let now = Instant::now();
        let (raw_up, raw_down) = match self.previous {
            Some((then, up, down)) => {
                let elapsed = now.duration_since(then).as_secs_f64().max(0.05);
                (
                    traffic.upload_total.saturating_sub(up) as f64 / elapsed,
                    traffic.download_total.saturating_sub(down) as f64 / elapsed,
                )
            }
            None => (0.0, 0.0),
        };
        self.previous = Some((now, traffic.upload_total, traffic.download_total));
        // Gentle EMA smoothing (alpha=0.55) keeps fast response while removing 250ms quantization锯齿.
        let alpha = 0.55;
        self.ema_up = if raw_up == 0.0 && self.ema_up < 8.0 {
            0.0
        } else {
            self.ema_up * (1.0 - alpha) + raw_up * alpha
        };
        self.ema_down = if raw_down == 0.0 && self.ema_down < 8.0 {
            0.0
        } else {
            self.ema_down * (1.0 - alpha) + raw_down * alpha
        };
        Ok(TrafficTick {
            connections: traffic.connections.unwrap_or_default(),
            upload: traffic.upload_total,
            download: traffic.download_total,
            up_rate: self.ema_up.round() as u64,
            down_rate: self.ema_down.round() as u64,
        })
    }

    pub fn poll_proxies(&self) -> Result<BTreeMap<String, Proxy>> {
        #[derive(Deserialize)]
        struct Proxies {
            proxies: BTreeMap<String, Proxy>,
        }
        let proxies: Proxies = self.api.get(&["proxies"])?;
        Ok(proxies.proxies)
    }

    pub fn poll(&mut self) -> Result<Snapshot> {
        let proxies = self.poll_proxies()?;
        let tick = self.poll_traffic()?;
        Ok(Snapshot {
            proxies,
            connections: tick.connections,
            upload: tick.upload,
            download: tick.download,
            up_rate: tick.up_rate,
            down_rate: tick.down_rate,
        })
    }
}

fn open_tunnel(tunnel: &config::Tunnel, log: &File) -> Result<(ChildGuard, u16)> {
    let listener = TcpListener::bind(("127.0.0.1", 0))?;
    let local = listener.local_addr()?.port();
    drop(listener);
    let mut process = ChildGuard(
        Command::new("/usr/bin/ssh")
            .args([
                "-N",
                "-T",
                "-o",
                "BatchMode=yes",
                "-o",
                "ExitOnForwardFailure=yes",
                "-o",
                "IdentitiesOnly=yes",
                "-o",
                "ServerAliveInterval=30",
                "-o",
                "ServerAliveCountMax=3",
                "-o",
                "StrictHostKeyChecking=yes",
                "-o",
                &format!("UserKnownHostsFile={}", tunnel.host_keys.display()),
                "-i",
            ])
            .arg(&tunnel.key)
            .arg("-L")
            .arg(format!("127.0.0.1:{local}:127.0.0.1:{}", tunnel.port))
            .arg(format!("{}@{}", tunnel.user, tunnel.host))
            .stdout(Stdio::from(log.try_clone()?))
            .stderr(Stdio::from(log.try_clone()?))
            .spawn()
            .context("无法启动 SSH 转发")?,
    );
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if process.0.try_wait()?.is_some() {
            bail!("SSH 转发未能连接服务器，请查看日志页");
        }
        if std::net::TcpStream::connect(("127.0.0.1", local)).is_ok() {
            return Ok((process, local));
        }
        if Instant::now() >= deadline {
            bail!("SSH 转发连接超时");
        }
        thread::sleep(Duration::from_millis(80));
    }
}

pub fn executable() -> Result<PathBuf> {
    if let Some(custom) = std::env::var_os("GLAZE_MIHOMO") {
        let p = PathBuf::from(custom);
        if p.is_file() {
            return Ok(p);
        }
    }
    let current = std::env::current_exe().context("无法确定程序路径")?;
    let mut candidates = Vec::new();
    if let Some(dir) = current.parent() {
        candidates.push(dir.join("mihomo"));
    }
    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join(".local/mihomo"));
        candidates.push(cwd.join("../.local/mihomo"));
        candidates.push(cwd.join("../../.local/mihomo"));
    }
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            candidates.push(dir.join("mihomo"));
        }
    }
    candidates
        .into_iter()
        .find(|path| path.is_file())
        .context("找不到随应用打包的 Mihomo 内核（可通过 GLAZE_MIHOMO 指定路径）")
}

pub fn logs(root: &Path) -> Result<String> {
    let mut file = match File::open(root.join("mihomo.log")) {
        Ok(file) => file,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(String::new()),
        Err(error) => return Err(error.into()),
    };
    let length = file.metadata()?.len();
    file.seek(SeekFrom::Start(length.saturating_sub(16 * 1024)))?;
    let mut buffer = Vec::new();
    file.take(16 * 1024).read_to_end(&mut buffer)?;
    Ok(String::from_utf8_lossy(&buffer).into_owned())
}

fn pick_default_global_target(proxies: &BTreeMap<String, Proxy>) -> Option<String> {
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
