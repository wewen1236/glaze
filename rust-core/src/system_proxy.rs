use crate::config;
use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};
use std::fs;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpStream};
use std::path::Path;
use std::process::Command;
use std::time::Duration;

const KINDS: [&str; 3] = ["webproxy", "securewebproxy", "socksfirewallproxy"];
const HOST: &str = "127.0.0.1";

#[derive(Clone, Deserialize, Serialize)]
struct Proxy {
    host: String,
    port: u16,
    enabled: bool,
    authenticated: bool,
}

#[derive(Clone, Deserialize, Serialize)]
struct Journal {
    service: String,
    port: u16,
    #[serde(default)]
    pending_port: Option<u16>,
    entries: Vec<(String, Proxy)>,
}

pub trait SystemProxyBackend: Send + Sync {
    fn services(&self) -> Result<Vec<String>>;
    fn enable(&self, root: &Path, service: &str, port: u16) -> Result<()>;
    fn switch_port(&self, root: &Path, port: u16) -> Result<()>;
    fn restore(&self, root: &Path) -> Result<()>;
    fn verify_enabled(&self, service: &str, port: u16) -> Result<bool>;
}

pub struct MacOsSystemProxy;

impl SystemProxyBackend for MacOsSystemProxy {
    fn services(&self) -> Result<Vec<String>> {
        services()
    }

    fn enable(&self, root: &Path, service: &str, port: u16) -> Result<()> {
        enable(root, service, port)
    }

    fn switch_port(&self, root: &Path, port: u16) -> Result<()> {
        switch_port(root, port)
    }

    fn restore(&self, root: &Path) -> Result<()> {
        restore(root)
    }

    fn verify_enabled(&self, service: &str, port: u16) -> Result<bool> {
        verify_enabled(service, port)
    }
}

#[cfg(test)]
pub struct StubSystemProxy {
    pub active: std::sync::Mutex<Option<(String, u16)>>,
    pub force_drift: std::sync::atomic::AtomicBool,
}

#[cfg(test)]
impl StubSystemProxy {
    pub fn new() -> Self {
        Self {
            active: std::sync::Mutex::new(None),
            force_drift: std::sync::atomic::AtomicBool::new(false),
        }
    }
}

#[cfg(test)]
impl SystemProxyBackend for StubSystemProxy {
    fn services(&self) -> Result<Vec<String>> {
        Ok(vec!["Wi-Fi".into(), "Ethernet".into()])
    }

    fn enable(&self, _root: &Path, service: &str, port: u16) -> Result<()> {
        *self.active.lock().unwrap() = Some((service.to_owned(), port));
        Ok(())
    }

    fn switch_port(&self, _root: &Path, port: u16) -> Result<()> {
        if let Some((_, p)) = self.active.lock().unwrap().as_mut() {
            *p = port;
        }
        Ok(())
    }

    fn restore(&self, _root: &Path) -> Result<()> {
        *self.active.lock().unwrap() = None;
        Ok(())
    }

    fn verify_enabled(&self, service: &str, port: u16) -> Result<bool> {
        if self.force_drift.load(std::sync::atomic::Ordering::Relaxed) {
            return Ok(false);
        }
        Ok(self.active.lock().unwrap().as_ref() == Some(&(service.to_owned(), port)))
    }
}

fn networksetup(args: &[&str]) -> Result<String> {
    let output = Command::new("/usr/sbin/networksetup")
        .env("LC_ALL", "C")
        .args(args)
        .output()
        .context("无法调用 macOS 网络设置")?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    if !output.status.success() || stdout.contains("** Error") {
        let details = String::from_utf8_lossy(&output.stderr);
        bail!("macOS 网络设置失败：{} {}", stdout.trim(), details.trim());
    }
    Ok(stdout.into_owned())
}

pub fn services() -> Result<Vec<String>> {
    Ok(networksetup(&["-listallnetworkservices"])?
        .lines()
        .skip(1)
        .filter(|line| !line.starts_with('*'))
        .map(str::to_owned)
        .collect())
}

fn read(kind: &str, service: &str) -> Result<Proxy> {
    let text = networksetup(&[&format!("-get{kind}"), service])?;
    let field = |name: &str| -> Result<&str> {
        text.lines()
            .find_map(|line| line.strip_prefix(name))
            .map(str::trim)
            .with_context(|| format!("无法读取系统代理字段 {name}"))
    };
    Ok(Proxy {
        enabled: field("Enabled:")? == "Yes",
        host: field("Server:")?.to_owned(),
        port: field("Port:")?.parse().context("无效的系统代理端口")?,
        authenticated: field("Authenticated Proxy Enabled:")? != "0",
    })
}

pub fn verify_enabled(service: &str, port: u16) -> Result<bool> {
    for kind in KINDS {
        let current = read(kind, service)?;
        if !current.enabled || current.host != HOST || current.port != port || current.authenticated {
            return Ok(false);
        }
    }
    Ok(true)
}

fn set_state(kind: &str, service: &str, enabled: bool) -> Result<()> {
    networksetup(&[
        &format!("-set{kind}state"),
        service,
        if enabled { "on" } else { "off" },
    ])?;
    Ok(())
}

fn set_address(kind: &str, service: &str, host: &str, port: u16) -> Result<()> {
    networksetup(&[
        &format!("-set{kind}"),
        service,
        host,
        &port.to_string(),
        "off",
    ])?;
    Ok(())
}

fn journal(root: &Path) -> std::path::PathBuf {
    root.join("system-proxy-restore.json")
}

pub fn enable(root: &Path, service: &str, port: u16) -> Result<()> {
    restore(root)?;
    if !services()?.iter().any(|name| name == service) {
        bail!("请选择当前启用的网络服务");
    }
    if networksetup(&["-getautoproxyurl", service])?
        .lines()
        .any(|line| line.trim() == "Enabled: Yes")
        || networksetup(&["-getproxyautodiscovery", service])?
            .lines()
            .any(|line| line.ends_with(": On"))
    {
        bail!("该网络服务开启了自动代理，建议使用应用指定的本地代理地址");
    }
    let entries = KINDS
        .iter()
        .map(|kind| Ok((kind.to_string(), read(kind, service)?)))
        .collect::<Result<Vec<_>>>()?;
    if entries.iter().any(|(_, proxy)| proxy.authenticated) {
        bail!("该网络服务的代理使用登录凭据，建议使用应用指定的本地代理地址");
    }
    let state = Journal {
        service: service.to_string(),
        port,
        pending_port: None,
        entries,
    };
    config::atomic_write(&journal(root), &serde_json::to_vec(&state)?)?;
    let apply = || -> Result<()> {
        for kind in KINDS {
            set_address(kind, service, HOST, port)?;
            set_state(kind, service, true)?;
            let actual = read(kind, service)?;
            if !actual.enabled || actual.host != HOST || actual.port != port {
                bail!("系统未采用新的代理设置");
            }
        }
        Ok(())
    };
    if let Err(error) = apply() {
        if let Err(recovery) = restore(root) {
            bail!("{error}；系统代理恢复失败：{recovery}");
        }
        return Err(error);
    }
    Ok(())
}

pub fn switch_port(root: &Path, port: u16) -> Result<()> {
    let path = journal(root);
    let mut state: Journal = serde_json::from_slice(&fs::read(&path)?)?;
    if state.pending_port.is_some() {
        bail!("已有未完成的系统代理切换，请先关闭系统代理");
    }
    for kind in KINDS {
        let current = read(kind, &state.service)?;
        if current.host != HOST
            || current.port != state.port
            || !current.enabled
            || current.authenticated
        {
            bail!("系统代理已被其他应用修改，请重新开启系统代理");
        }
    }
    let previous = state.port;
    state.pending_port = Some(port);
    config::atomic_write(&path, &serde_json::to_vec(&state)?)?;
    let set_port = |port| -> Result<()> {
        for kind in KINDS {
            set_address(kind, &state.service, HOST, port)?;
            let current = read(kind, &state.service)?;
            if current.host != HOST
                || current.port != port
                || !current.enabled
                || current.authenticated
            {
                bail!("系统未采用新的代理设置");
            }
        }
        Ok(())
    };
    let commit = |port| {
        let mut journal = state.clone();
        journal.port = port;
        journal.pending_port = None;
        config::atomic_write(&path, &serde_json::to_vec(&journal)?)
    };
    if let Err(error) = set_port(port).and_then(|()| commit(port)) {
        set_port(previous)
            .and_then(|()| commit(previous))
            .with_context(|| format!("切换系统代理失败：{error:#}。恢复原端口也失败"))?;
        return Err(error.context("切换系统代理失败，已恢复原端口"));
    }
    Ok(())
}

pub fn restore(root: &Path) -> Result<()> {
    let path = journal(root);
    let bytes = match fs::read(&path) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(error) => return Err(error.into()),
    };
    let state: Journal = serde_json::from_slice(&bytes).context("无法读取系统代理恢复记录")?;
    for (kind, original) in &state.entries {
        if !KINDS.contains(&kind.as_str()) {
            bail!("系统代理恢复记录无效");
        }
        let current = read(kind, &state.service)?;
        if current.host != HOST
            || (current.port != state.port && Some(current.port) != state.pending_port)
            || current.authenticated
        {
            continue;
        }
        if original.enabled && inactive_loopback(original, &state) {
            set_state(kind, &state.service, false)?;
            continue;
        }
        if !original.host.is_empty()
            && (original.host != current.host || original.port != current.port)
        {
            set_address(kind, &state.service, &original.host, original.port)?;
        }
        set_state(kind, &state.service, original.enabled)?;
    }
    fs::remove_file(path)?;
    Ok(())
}

fn inactive_loopback(proxy: &Proxy, journal: &Journal) -> bool {
    let host = proxy.host.trim_matches(['[', ']']);
    let addresses = if host.eq_ignore_ascii_case("localhost") {
        vec![
            IpAddr::V4(Ipv4Addr::LOCALHOST),
            IpAddr::V6(std::net::Ipv6Addr::LOCALHOST),
        ]
    } else {
        match host.parse::<IpAddr>() {
            Ok(address) if address.is_loopback() => vec![address],
            _ => return false,
        }
    };
    !addresses.into_iter().any(|address| {
        let owned_port = address == IpAddr::V4(Ipv4Addr::LOCALHOST)
            && (proxy.port == journal.port || Some(proxy.port) == journal.pending_port);
        !owned_port
            && TcpStream::connect_timeout(
                &SocketAddr::new(address, proxy.port),
                Duration::from_millis(200),
            )
            .is_ok()
    })
}
