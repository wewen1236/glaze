<p align="center">
  <img src="assets/app-icon.png" width="128" height="128" alt="Glaze App Icon" />
</p>

<h1 align="center">Glaze</h1>

<p align="center">
  <strong>面向 Apple Silicon macOS 26 (Tahoe) 的极简、极低内存原生代理客户端</strong><br/>
  Rust C-ABI 增量引擎（实测堆内存 < 0.25 MiB） × 原生 SwiftUI Liquid Glass 壳 × Mihomo 数据面
</p>

<p align="center">
  <a href="https://github.com/wewen1236/glaze/releases/latest">
    <img src="https://img.shields.io/github/v/release/wewen1236/glaze?style=flat-square&color=0A73F0&label=Release" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-26.0%2B%20Apple%20Silicon-05A3B8?style=flat-square" alt="macOS 26+ Apple Silicon" />
  <img src="https://img.shields.io/badge/Rust%20Core-%3C0.25%20MiB%20Heap-111827?style=flat-square" alt="Rust Core <0.25 MiB Heap" />
  <img src="https://img.shields.io/badge/SwiftUI-6.4%20Liquid%20Glass-3B82F6?style=flat-square" alt="SwiftUI Liquid Glass" />
</p>

---

## 演示预览（视频 & 截图）

<p align="center">
  <img src="docs/media/glaze-demo.gif" width="880" alt="Glaze Live Walkthrough" />
</p>

<p align="center">
  🎬 <a href="https://github.com/wewen1236/glaze/releases/download/v0.1.0/glaze-demo.mp4"><strong>观看 / 下载高清 1080p 演示视频（glaze-demo.mp4）</strong></a>
  &nbsp;·&nbsp;
  📦 <a href="https://github.com/wewen1236/glaze/releases/latest"><strong>前往 Releases 下载 Glaze.app</strong></a>
</p>

### 界面实拍

| 概览页（浅色 · 极省内存模式） | 概览页（深色 · 冰川蓝 / 极光青折线图） |
| :---: | :---: |
| ![Overview Light](docs/media/overview-light.png) | ![Overview Dark](docs/media/overview-dark.png) |

| 节点矩阵（并发测速 · 一键优选最快） | 设置页（深色 · 外观 / 材质 / 登录自启） |
| :---: | :---: |
| ![Nodes Matrix](docs/media/nodes.png) | ![Settings Dark](docs/media/settings-dark.png) |

<p align="center">
  <strong>菜单栏常驻控制面板（关窗不断代理 · 极简双菱叠窗矢量图标）</strong><br/><br/>
  <img src="docs/media/menubar.png" width="320" alt="Menu Bar Popover" />
</p>

---

## 核心特性

- **macOS 26 原生 Liquid Glass 与 Apple Music 级舒展排版**
  - 原生 `NavigationSplitView` 侧边栏、严格单层 `.glassEffect()` 标题与「规则 / 全局 / 直连」模式胶囊（零双层套娃）、配套极简双菱叠窗菜单栏模板图标。
  - 参考 Apple Music macOS 设计的语义字阶体系（主指标 22pt Bold、卡片标题 15.5pt、侧边栏 14pt、正文 13.5pt、辅助信息 12.5pt），所有实时速率、延迟与计数严格启用等宽数字（`.monospacedDigit()`）。
  - **1 秒沉稳速率读数 + 利落折线图**：下载（冰川蓝）与上传（极光青）速率按 1 秒窗口平滑均值配合 Apple 原生 `.contentTransition(.numericText)` 柔和过渡，附带 12% 单位迟滞防闪烁；下方流量图采用单次闭环多边形渐变填充、30fps 平滑推进与 0.28s 三次缓出，兼顾丝滑观感与极低内存开销。
- **极致低内存架构（突出 Rust 核心优势）**
  - Rust 静态库通过 **按切片增量 FFI 协议** 驱动 SwiftUI（500ms 高频遥测帧 `< 512 B`，绝不重复序列化 `rules` / `logs` / `settings`），`GlobalAlloc` 单测探针实测引擎堆内存 `< 0.22 MiB`（远低于 1 MiB 预算）。
  - 默认纯系统底色极省内存模式（前台 `footprint` 物理脏内存 **44.3 MB**），同时可在设置页按需开启 5 款弥散渐变预设或本地自定义壁纸（ImageIO 下采样 + 亮度自适应遮罩 + 实时模糊玻璃卡片，前台约 **53 MB**）。
  - 通过原生 `NSWindow` 生命周期直连监测，关窗退居菜单栏时立即冻结动画、将后台轮询降至 3 秒低频，并主动释放壁纸图形缓存（实测 `IOSurface` 下降 95%，关窗后降至 **48 MB**）。
- **独立住宅 IP 出口快速切换（通用 SOCKS5 / HTTP）**
  - 在 **「设置」** 页集中配置独立的 SOCKS5 / HTTP 静态住宅出口信息（服务器、端口、认证凭据，仅以 `0600` 权限保存在本机数据目录），支持在 **「概览」** 页和 **菜单栏面板** 中一键热切换开关，随时在规则代理与独立住宅出口之间无缝切换。
- **纯用户态零提权 & 安全隔离**
  - 独立私有数据目录 `~/Library/Application Support/Glaze`（权限 `0700`），配合 `app.lock` 单实例排他锁与 `system-proxy-restore.json` 崩溃自动回滚机制。
  - 专注 HTTP / SOCKS5 本地混合监听与 macOS `networksetup` 系统代理，**无需 sudo / root 提权**，不安装后台特权守护进程。

---

## 具体使用方法

### 第一步：下载与安装

1. 前往 [GitHub Releases](https://github.com/wewen1236/glaze/releases/latest) 下载最新版 `Glaze-v0.1.2-arm64.zip`。
2. 解压后将 **`Glaze.app`** 拖入 `/Applications`（应用程序）目录。
3. 由于本开源版本使用 Ad-hoc 本地签名（未经 Apple 付费公证），**首次打开**如系统提示“无法验证开发者”或“已损坏”，请在终端执行一次以下命令解除隔离属性后即可正常打开：

```bash
xattr -dr com.apple.quarantine /Applications/Glaze.app
open /Applications/Glaze.app
```

> 要求：Apple Silicon（M1 / M2 / M3 / M4）Mac，系统版本 **macOS 26.0+**。

### 第二步：导入你的代理配置

首次启动 Glaze 时，概览页顶部会显示 **「快速开始」** 引导卡片，支持以下 3 种方式任选其一导入配置：

1. **直接拖拽导入（最快）**：将任意 Mihomo / Clash 兼容的 `.yaml` 或 `.yml` 配置文件直接拖进 Glaze 窗口任意位置，松手即完成校验与导入。
2. **添加 HTTPS 订阅**：复制你的 `https://` 订阅链接，点击概览页 **「粘贴订阅」**，或切到 **「配置」** 页（`⌘3`）点击 **「添加订阅」**（订阅地址与密码均带显隐切换按钮）。
3. **手动添加 Shadowsocks 2022 节点**：在 **「配置」** 页点击 **「Shadowsocks」**，填写服务器、端口与密码一键生成可用配置。

> 在 **「配置」** 页还支持随时重命名配置、点击 **「编辑 YAML」** 在内置编辑器中修改并自动执行 Mihomo 语法校验、或点击 **「更新订阅」** 刷新远程配置。

### 第三步：启动代理并让流量生效

1. 回到 **「概览」** 页（`⌘1`），点击右上角 **「启动代理」**（或直接按快捷键 **`⌘R`**）。
2. 状态变为 **「代理运行中」** 后，你可以按需选择以下两种接管方式（可同时使用）：
   - **让浏览器与系统应用走代理**：打开概览页左下角 **「系统代理」** 开关（或按 **`⌘⇧S`**），自动接管当前网络服务（默认 `Wi-Fi`），退出或崩溃重启时自动恢复原系统代理配置。
   - **一键切换独立住宅 IP 出口**：先在 **「设置」** 页（`⌘,`）配置你的独立 SOCKS5 / HTTP 静态出口参数，随后可在概览页右下角卡片或菜单栏面板中一键启停。
   - **让终端（Terminal / Git / curl / Homebrew）走代理**：点击概览页顶部状态栏的 **「终端命令」** 按钮一键复制环境变量，在终端粘贴执行即可：
     ```bash
     export https_proxy=http://127.0.0.1:17890 http_proxy=http://127.0.0.1:17890 all_proxy=socks5://127.0.0.1:17890
     ```

### 第四步：切换路由模式、节点测速与自动优选

- **随时切模式**：点击顶部悬浮胶囊中的 **「规则 / 全局 / 直连」**（实时热切换，无需重启内核）。
- **节点测速与自动优选**：切到 **「节点」** 页（`⌘2`）：
  - 点击策略组右侧 **「优选最快」**，并发测速后自动切换到延迟最低的可用节点；
  - 点击 **「全部测速」** 批量刷新延迟，或直接点击任意节点右侧的延迟徽章单独重测该节点；
  - 支持按名称搜索、按延迟/名称排序、勾选「隐藏超时」及一键「定位当前」。
- **实时排障**：切到 **「规则」**（`⌘4`）检索生效分流规则、**「连接」**（`⌘5`）查看实时会话流量并断开指定连接、**「日志」**（`⌘6`）按级别过滤内核日志。

### 第五步：菜单栏常驻、自定义玻璃背景与快捷键

- **关窗不断代理**：直接点击主窗口左上角红色关闭按钮，Glaze 会退居菜单栏持续代理并自动释放主窗口图形缓存；点击右上角菜单栏的**双菱叠窗图标**即可快速切模式、切节点、看实时网速或重新打开主窗口；如需彻底结束进程，点菜单栏面板右下角 **「彻底退出」** 或按 `⌘Q`。
- **自定义液态玻璃背景**：进入 **「设置」**（`⌘,`）→ **「背景与材质」**，可自由切换「纯系统底色（极省内存）」、「内置弥散渐变预设」或「自定义图片」，并实时微调背景模糊度、护眼遮罩强度与卡片乳白度。
- **开机自启与菜单栏网速**：在 **「设置 → 外观与菜单栏」** 可一键开启「登录 macOS 时自动启动」（原生 `SMAppService`）、「菜单栏显示实时网速」及关闭窗口后是否保留 Dock 图标。

#### 快捷键速查

| 快捷键 | 功能 |
| :---: | :--- |
| `⌘1` – `⌘7` | 快速切换 概览 / 节点 / 配置 / 规则 / 连接 / 日志 / 设置 |
| `⌘R` | 启动 / 停止 Mihomo 代理内核 |
| `⌘⇧S` | 开启 / 关闭 macOS 系统代理 |
| `⌘,` | 打开设置页 |
| `⌘Q` | 恢复系统代理并彻底退出 Glaze |

---

## 实测内存表现（Apple Silicon macOS 26.7.3）

| 测量项 | 实测结果 | 测量方式 |
| :--- | ---: | :--- |
| **Rust 引擎核心（`glaze_core`）堆内存** | **~147 KiB 增量 / ~216 KiB 总活跃堆**（`< 1 MiB`） | `GlobalAlloc` 单元测试探针 |
| **高频遥测 FFI 帧体积** | **< 512 B**（前台 500ms / 关窗 3s） | 增量切片 JSON 断言测试 |
| **默认前台物理脏内存（系统底色）** | **44.3 MB**（峰值 **44.9 MB**） | macOS 原生 `footprint --pid` |
| **开启自定义壁纸（前台 → 关窗退居菜单栏）** | **53 MB → 48 MB**（`IOSurface` 下降 95%） | macOS 原生 `footprint --pid` |
| **Mihomo 数据面子进程（上游 Go 二进制）** | **~40 MB** | 独立进程，随代理启停 |

---

## 架构概览

```text
glaze/
├── rust-core/                 # Rust C-ABI 静态库 (libglaze_core.a)
│   ├── include/glaze_core.h   # C-ABI 桥接头文件
│   └── src/
│       ├── lib.rs             # catch_unwind FFI 入口 + 引擎接缝与 1 MB 堆探针测试
│       ├── worker.rs          # MVU 后台状态机与增量切片版本号快照
│       ├── core.rs            # Mihomo 进程监管与 REST API 客户端
│       ├── config.rs          # 配置模型、YAML 校验与运行时生成
│       └── system_proxy.rs    # macOS networksetup 接管与崩溃回滚
├── swift-app/Sources/         # macOS 26 原生 SwiftUI 6.4 壳
├── assets/app-icon.png        # Apple HIG 标准白底高斯模糊液态玻璃超椭圆图标
├── docs/media/                # 官方截图与演示视频 / GIF
├── scripts/
│   ├── build-app.sh           # 可移植编译脚本：构建静态库 + SwiftUI 并签名打包 dist/Glaze.app
│   ├── test-spline.sh         # 波形缓出、1 Hz 速率平滑与单位迟滞不变量测试
│   └── check-oss-hygiene.sh   # 开源卫生、顶栏单层胶囊与字号下限门禁
├── .cursor/skills/verify-glaze/  # 隔离式端到端验证技能与控制脚本
└── SPEC.md                    # 产品与架构规格文档
```

---

## 从源码构建与验证

### 环境要求

- Apple Silicon Mac（`arm64`）与 **macOS 26.0+**
- Apple Command Line Tools（Swift 6.4+ / macOS SDK 26+）
- Rust stable 工具链（`cargo` / `rustc`）
- ARM64 版 [Mihomo](https://github.com/MetaCubeX/mihomo/releases) 二进制（通过 `MIHOMO_BIN` 指定，或置于 `.local/mihomo` / `PATH`）

### 构建与测试命令

```bash
# 1. 编译 libglaze_core.a + SwiftUI 壳并签名打包为 dist/Glaze.app
MIHOMO_BIN=/path/to/mihomo bash scripts/build-app.sh

# 2. 运行开源卫生、单层顶栏与字号下限门禁
bash scripts/check-oss-hygiene.sh

# 3. 运行 Rust C-ABI 引擎接缝与 1 MB 堆预算测试
cargo test --manifest-path rust-core/Cargo.toml

# 4. 运行波形与速率平滑不变量测试
bash scripts/test-spline.sh

# 5. 运行打包后的端到端回环转发自检（HTTP / SOCKS5 / 规则查询 / 端口自动切换）
"dist/Glaze.app/Contents/MacOS/Glaze" --self-test
```

---

## 数据目录与安全说明

- 默认配置、日志与自定义壁纸存储在 `~/Library/Application Support/Glaze`（权限 `0700`），可通过环境变量 `GLAZE_DATA_DIR` 指定独立隔离目录。
- 本项目聚焦纯用户态零提权运行（HTTP / SOCKS5 本地监听 + macOS 系统代理），**不包含**需要 root 提权的 TUN 虚拟网卡模式。
- 代理内核由上游 [Mihomo (MetaCubeX)](https://github.com/MetaCubeX/mihomo) 提供支持。
