use anyhow::{bail, Context, Result};
use reqwest::blocking::Client;
use reqwest::Url;
use serde::{Deserialize, Serialize};
use serde_yaml::{Mapping, Value};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::Duration;

const MAX_PROFILE: u64 = 4 * 1024 * 1024;

pub const DEFAULT_DELAY_URL: &str = "https://www.gstatic.com/generate_204";
pub const DEFAULT_DELAY_TIMEOUT_MS: u32 = 5000;

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    #[default]
    Rule,
    Global,
    Direct,
}

impl Mode {
    pub fn key(self) -> &'static str {
        match self {
            Self::Rule => "rule",
            Self::Global => "global",
            Self::Direct => "direct",
        }
    }
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub struct Tunnel {
    pub host: String,
    pub user: String,
    pub port: u16,
    pub key: PathBuf,
    pub host_keys: PathBuf,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub struct Profile {
    pub id: String,
    pub name: String,
    pub yaml: String,
    pub subscription: Option<String>,
    pub tunnel: Option<Tunnel>,
}

impl Profile {
    pub fn load_exit_proxy(root: &Path) -> Result<Option<Self>> {
        let primary = root.join("exit_proxy.json");
        let legacy = root.join("residential.json");
        let path = if primary.is_file() {
            primary
        } else if legacy.is_file() {
            legacy
        } else {
            return Ok(None);
        };
        let data = fs::read(&path)?;
        let profile: Self = serde_json::from_slice(&data).context("无法读取住宅 IP 出口配置")?;
        if profile.id.len() != 32 || !profile.id.bytes().all(|byte| byte.is_ascii_hexdigit()) {
            bail!("住宅 IP 出口配置 ID 无效");
        }
        Ok(Some(profile))
    }

    pub fn save_exit_proxy(&self, root: &Path) -> Result<()> {
        atomic_write(&root.join("exit_proxy.json"), &serde_json::to_vec(self)?)
    }

    pub fn clear_exit_proxy(root: &Path) -> Result<()> {
        for name in ["exit_proxy.json", "residential.json"] {
            let p = root.join(name);
            if p.is_file() {
                fs::remove_file(p)?;
            }
        }
        Ok(())
    }

    pub fn validate_name(name: &str) -> Result<String> {
        let name = name.trim();
        if name.is_empty() || name.chars().count() > 80 {
            bail!("配置名称须为 1 至 80 个字符");
        }
        Ok(name.into())
    }

    pub fn validate_yaml(yaml: &str) -> Result<Mapping> {
        let raw = parse(yaml)?;
        if ["proxies", "proxy-providers", "rules", "proxy-groups"]
            .iter()
            .all(|key| !raw.contains_key(*key))
        {
            bail!("需要包含节点、策略组、节点提供者或规则的 Mihomo YAML");
        }
        Ok(raw)
    }

    pub fn new(name: &str, yaml: String, subscription: Option<String>) -> Result<Self> {
        let name = Self::validate_name(name)?;
        Self::validate_yaml(&yaml)?;
        Ok(Self {
            id: random_id()?,
            name,
            yaml,
            subscription,
            tunnel: None,
        })
    }
}

fn default_port() -> u16 {
    17890
}

fn default_service() -> String {
    "Wi-Fi".into()
}

fn default_log_level() -> String {
    "warning".into()
}

fn default_delay_url() -> String {
    DEFAULT_DELAY_URL.into()
}

fn default_delay_timeout_ms() -> u32 {
    DEFAULT_DELAY_TIMEOUT_MS
}

fn default_appearance() -> String {
    "system".into()
}

fn default_accent() -> String {
    "blue".into()
}

fn default_dock_policy() -> String {
    "regular".into()
}

fn default_background_mode() -> String {
    "none".into()
}

fn default_background_preset() -> String {
    "mist_blue".into()
}

fn default_background_blur() -> f32 {
    4.0
}

fn default_background_scrim() -> f32 {
    0.18
}

fn default_card_opacity() -> f32 {
    0.36
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(default)]
pub struct Settings {
    pub profiles: Vec<Profile>,
    pub active: Option<String>,
    #[serde(default = "default_port")]
    pub port: u16,
    pub mode: Mode,
    #[serde(default = "default_service")]
    pub service: String,
    #[serde(default = "default_log_level")]
    pub log_level: String,
    #[serde(default = "default_delay_url")]
    pub delay_url: String,
    #[serde(default = "default_delay_timeout_ms")]
    pub delay_timeout_ms: u32,
    #[serde(default)]
    pub auto_start: bool,
    #[serde(default = "default_appearance")]
    pub appearance: String,
    #[serde(default = "default_accent")]
    pub accent: String,
    #[serde(default)]
    pub show_menubar_speed: bool,
    #[serde(default = "default_dock_policy")]
    pub dock_policy: String,
    #[serde(default = "default_background_mode")]
    pub background_mode: String,
    #[serde(default = "default_background_preset")]
    pub background_preset: String,
    #[serde(default)]
    pub background_image: Option<String>,
    #[serde(default = "default_background_blur")]
    pub background_blur: f32,
    #[serde(default = "default_background_scrim")]
    pub background_scrim: f32,
    #[serde(default = "default_card_opacity")]
    pub card_opacity: f32,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            profiles: Vec::new(),
            active: None,
            port: default_port(),
            mode: Mode::Rule,
            service: default_service(),
            log_level: default_log_level(),
            delay_url: default_delay_url(),
            delay_timeout_ms: default_delay_timeout_ms(),
            auto_start: false,
            appearance: default_appearance(),
            accent: default_accent(),
            show_menubar_speed: false,
            dock_policy: default_dock_policy(),
            background_mode: default_background_mode(),
            background_preset: default_background_preset(),
            background_image: None,
            background_blur: default_background_blur(),
            background_scrim: default_background_scrim(),
            card_opacity: default_card_opacity(),
        }
    }
}

impl Settings {
    pub fn load(root: &Path) -> Result<Self> {
        let path = root.join("settings.json");
        let data = match fs::read(path) {
            Ok(data) => data,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Self::default()),
            Err(e) => return Err(e.into()),
        };
        let settings: Self = serde_json::from_slice(&data).context("无法读取项目配置")?;
        if settings
            .profiles
            .iter()
            .any(|p| p.id.len() != 32 || !p.id.bytes().all(|v| v.is_ascii_hexdigit()))
        {
            bail!("存在无效配置 ID");
        }
        Ok(settings)
    }

    pub fn save(&self, root: &Path) -> Result<()> {
        atomic_write(&root.join("settings.json"), &serde_json::to_vec(self)?)
    }

    pub fn active(&self) -> Option<&Profile> {
        self.profiles
            .iter()
            .find(|profile| Some(&profile.id) == self.active.as_ref())
    }

    pub fn sanitized_log_level(&self) -> &str {
        match self.log_level.as_str() {
            "silent" | "error" | "warning" | "info" | "debug" => self.log_level.as_str(),
            _ => "warning",
        }
    }
}

pub fn data_dir() -> Result<PathBuf> {
    if let Some(custom) = std::env::var_os("GLAZE_DATA_DIR") {
        if !custom.is_empty() {
            return Ok(PathBuf::from(custom));
        }
    }
    let home = std::env::var_os("HOME").context("没有找到用户目录")?;
    Ok(PathBuf::from(home).join("Library/Application Support/Glaze"))
}

pub fn private_dir(path: &Path) -> Result<()> {
    use std::os::unix::fs::PermissionsExt;
    fs::create_dir_all(path)?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))?;
    Ok(())
}

pub fn atomic_write(path: &Path, bytes: &[u8]) -> Result<()> {
    let mut staging = tempfile::NamedTempFile::new_in(path.parent().context("没有目标目录")?)?;
    staging.write_all(bytes)?;
    staging.as_file().sync_all()?;
    staging.persist(path)?;
    Ok(())
}

pub fn random_id() -> Result<String> {
    let mut bytes = [0; 16];
    getrandom::fill(&mut bytes).map_err(|err| anyhow::anyhow!("系统随机源不可用 ({err})"))?;
    Ok(bytes.iter().map(|part| format!("{part:02x}")).collect())
}

fn limited_text(read: impl Read) -> Result<String> {
    let mut buffer = Vec::new();
    read.take(MAX_PROFILE + 1).read_to_end(&mut buffer)?;
    if buffer.len() as u64 > MAX_PROFILE {
        bail!("配置文件超过 4 MiB");
    }
    String::from_utf8(buffer).context("配置文件必须是 UTF-8")
}

pub fn read_profile(path: &Path) -> Result<String> {
    limited_text(File::open(path).context("无法打开配置文件")?)
}

pub fn download(url: &str) -> Result<String> {
    let url = Url::parse(url).map_err(|_| anyhow::anyhow!("订阅链接无效"))?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        bail!("请输入不含 HTTP 登录凭据的 HTTPS 订阅链接");
    }
    let client = Client::builder()
        .no_proxy()
        .timeout(Duration::from_secs(20))
        .https_only(true)
        .redirect(reqwest::redirect::Policy::limited(5))
        .user_agent("mihomo Glaze/0.1")
        .build()?;
    let response = client
        .get(url)
        .send()
        .map_err(reqwest::Error::without_url)?;
    limited_text(
        response
            .error_for_status()
            .map_err(reqwest::Error::without_url)?,
    )
}

fn parse(text: &str) -> Result<Mapping> {
    let mut value: Value = serde_yaml::from_str(text).map_err(|error| {
        if let Some(location) = error.location() {
            anyhow::anyhow!(
                "YAML 解析失败（第 {} 行，第 {} 列）",
                location.line(),
                location.column()
            )
        } else {
            anyhow::anyhow!("YAML 解析失败")
        }
    })?;
    value
        .apply_merge()
        .map_err(|_| anyhow::anyhow!("无效的 YAML 合并键"))?;
    let Value::Mapping(map) = value else {
        bail!("YAML 的顶层必须是映射")
    };
    Ok(map)
}

fn apply_node_policy(config: &mut Mapping) -> Result<()> {
    if config.len() != 3 || config.get("rules") != Some(&serde_yaml::to_value(["MATCH,节点选择"])?)
    {
        return Ok(());
    }
    let Some([Value::Mapping(proxy)]) = config
        .get("proxies")
        .and_then(Value::as_sequence)
        .map(Vec::as_slice)
    else {
        return Ok(());
    };
    let Some(name @ "Shadowsocks") = proxy.get("name").and_then(Value::as_str)
    else {
        return Ok(());
    };
    if proxy.get("type").and_then(Value::as_str) != Some("ss") {
        return Ok(());
    }
    let selector =
        serde_json::json!({"name":"节点选择","type":"select","proxies":[name,"DIRECT"]});
    if config.get("proxy-groups") != Some(&serde_yaml::to_value([&selector])?) {
        return Ok(());
    }
    let global = serde_json::json!({"name":"GLOBAL","type":"select","proxies":[name]});
    config.insert(
        "proxy-groups".into(),
        serde_yaml::to_value([selector, global])?,
    );
    config.insert(
        "rules".into(),
        serde_yaml::to_value([
            "DOMAIN-SUFFIX,localhost,DIRECT",
            "DOMAIN-SUFFIX,local,DIRECT",
            "DOMAIN-SUFFIX,lan,DIRECT",
            "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve",
            "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve",
            "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve",
            "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve",
            "IP-CIDR6,::1/128,DIRECT,no-resolve",
            "IP-CIDR6,fc00::/7,DIRECT,no-resolve",
            "MATCH,节点选择",
        ])?,
    );
    Ok(())
}

pub fn runtime(
    profile: &Profile,
    settings: &Settings,
    port: u16,
    api: u16,
    secret: &str,
    forwarded_port: Option<u16>,
) -> Result<String> {
    let mut config = parse(&profile.yaml)?;
    apply_node_policy(&mut config)?;
    if let Some(port) = forwarded_port {
        let Some(Value::Sequence(proxies)) = config.get_mut("proxies") else {
            bail!("SSH 配置需要一个 Shadowsocks 节点");
        };
        let [Value::Mapping(proxy)] = proxies.as_mut_slice() else {
            bail!("SSH 配置仅支持单个节点");
        };
        if proxy.get("type").and_then(Value::as_str) != Some("ss") {
            bail!("SSH 配置需要 Shadowsocks 节点");
        }
        proxy.insert(
            Value::String("server".into()),
            Value::String("127.0.0.1".into()),
        );
        proxy.insert(Value::String("port".into()), serde_yaml::to_value(port)?);
        proxy.insert(Value::String("udp".into()), Value::Bool(false));
    }

    for key in [
        "port",
        "socks-port",
        "redir-port",
        "tproxy-port",
        "listeners",
        "ss-config",
        "vmess-config",
        "tuic-server",
        "tunnels",
        "tun",
        "external-controller-unix",
        "external-controller-pipe",
        "external-controller-tls",
        "external-controller-cors",
        "external-ui",
        "external-ui-url",
        "external-ui-name",
        "authentication",
        "skip-auth-prefixes",
        "ebpf",
        "iptables",
        "experimental",
    ] {
        config.remove(key);
    }
    for (key, value) in [
        ("allow-lan", Value::Bool(false)),
        ("bind-address", Value::String("127.0.0.1".into())),
        ("mixed-port", serde_yaml::to_value(port)?),
        (
            "external-controller",
            Value::String(format!("127.0.0.1:{api}")),
        ),
        ("secret", Value::String(secret.into())),
        ("mode", Value::String(settings.mode.key().into())),
        (
            "log-level",
            Value::String(settings.sanitized_log_level().into()),
        ),
    ] {
        config.insert(Value::String(key.into()), value);
    }
    config.remove("lan-allowed-ips");
    config.remove("lan-disallowed-ips");
    if let Some(Value::Mapping(dns)) = config.get_mut("dns") {
        dns.remove("listen");
    }
    let profile_key = Value::String("profile".into());
    if !matches!(config.get(&profile_key), Some(Value::Mapping(_))) {
        config.insert(profile_key.clone(), Value::Mapping(Mapping::new()));
    }
    if let Some(Value::Mapping(state)) = config.get_mut(profile_key) {
        state.insert(Value::String("store-selected".into()), Value::Bool(true));
    }
    Ok(serde_yaml::to_string(&config)?)
}

pub fn ss_profile(name: &str, server: &str, port: u16, password: &str) -> Result<Profile> {
    let server = server.trim().trim_matches(['[', ']']);
    if server.is_empty()
        || server.contains(char::is_whitespace)
        || port == 0
        || password.trim().is_empty()
    {
        bail!("请输入服务器地址、有效端口和节点密码");
    }
    let value = serde_json::json!({
        "proxies": [{"name": "Shadowsocks", "type": "ss", "server": server,
            "port": port, "password": password.trim(), "cipher": "2022-blake3-aes-256-gcm", "udp": true}],
        "proxy-groups": [{"name": "节点选择", "type": "select", "proxies": ["Shadowsocks", "DIRECT"]}],
        "rules": ["MATCH,节点选择"],
    });
    Profile::new(name, serde_yaml::to_string(&value)?, None)
}

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum ExitProtocol {
    #[default]
    Socks5,
    Http,
    Https,
}

pub fn exit_proxy_profile(
    name: &str,
    protocol: ExitProtocol,
    server: &str,
    port: u16,
    username: &str,
    password: &str,
) -> Result<Profile> {
    let server = server.trim().trim_matches(['[', ']']);
    if server.is_empty() || server.contains(char::is_whitespace) || port == 0 {
        bail!("请输入出口代理服务器地址和有效端口");
    }
    let username = username.trim();
    let password = password.trim();
    if username.is_empty() != password.is_empty() {
        bail!("代理认证须同时填写用户名和密码，或两者留空");
    }
    let mut proxy = serde_json::Map::new();
    proxy.insert("name".into(), "独立出口".into());
    proxy.insert(
        "type".into(),
        match protocol {
            ExitProtocol::Socks5 => "socks5",
            ExitProtocol::Http | ExitProtocol::Https => "http",
        }
        .into(),
    );
    proxy.insert("server".into(), server.into());
    proxy.insert("port".into(), port.into());
    if protocol == ExitProtocol::Https {
        proxy.insert("tls".into(), true.into());
    }
    if !username.is_empty() {
        proxy.insert("username".into(), username.into());
        proxy.insert("password".into(), password.into());
    }
    let value = serde_json::json!({
        "proxies": [proxy],
        "proxy-groups": [
            {"name": "节点选择", "type": "select", "proxies": ["独立出口", "DIRECT"]},
            {"name": "GLOBAL", "type": "select", "proxies": ["独立出口"]},
        ],
        "rules": [
            "DOMAIN-SUFFIX,localhost,DIRECT",
            "DOMAIN-SUFFIX,local,DIRECT",
            "DOMAIN-SUFFIX,lan,DIRECT",
            "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve",
            "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve",
            "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve",
            "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve",
            "IP-CIDR6,::1/128,DIRECT,no-resolve",
            "IP-CIDR6,fc00::/7,DIRECT,no-resolve",
            "MATCH,节点选择",
        ],
    });
    Profile::new(name, serde_yaml::to_string(&value)?, None)
}
