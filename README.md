<p align="center">
  <img src="assets/app-icon.png" width="124" height="124" alt="Glaze App Icon" />
</p>

<h1 align="center">Glaze</h1>

<p align="center">
  <strong>为 macOS 26 (Tahoe) 原生打造的液态玻璃代理客户端</strong><br/>
  零 Electron · 零 WebView · 默认前台仅 <strong>44 MB</strong> · Rust 核心堆内存 <strong>&lt; 0.25 MiB</strong><br/>
  <sub>A native Liquid Glass proxy client for Apple Silicon macOS 26 — Rust C-ABI Core × SwiftUI 6.4 × Mihomo</sub>
</p>

<p align="center">
  <a href="https://github.com/wewen1236/glaze/releases/latest">
    <img src="https://img.shields.io/github/v/release/wewen1236/glaze?style=flat-square&color=0A73F0&label=Download" alt="Latest Release" />
  </a>
  <a href="https://github.com/wewen1236/glaze/stargazers">
    <img src="https://img.shields.io/github/stars/wewen1236/glaze?style=flat-square&color=F59E0B&label=Stars" alt="GitHub Stars" />
  </a>
  <a href="https://github.com/wewen1236/glaze/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/wewen1236/glaze/ci.yml?style=flat-square&label=CI" alt="CI Status" />
  </a>
  <img src="https://img.shields.io/badge/macOS-26.0%2B%20Apple%20Silicon-05A3B8?style=flat-square" alt="macOS 26+ Apple Silicon" />
  <img src="https://img.shields.io/badge/Rust%20Core-%3C0.25%20MiB%20Heap-111827?style=flat-square" alt="Rust Core <0.25 MiB Heap" />
  <img src="https://img.shields.io/badge/Zero%20Sudo-Pure%20User--Space-10B981?style=flat-square" alt="Zero Sudo Pure User-Space" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-GPL--3.0-6366F1?style=flat-square" alt="GPL-3.0 License" />
  </a>
</p>

<p align="center">
  <a href="#3-分钟快速上手"><strong>⬇️ 立即下载安装</strong></a>
  &nbsp;·&nbsp;
  <a href="#演示与界面实拍"><strong>🎬 界面预览</strong></a>
  &nbsp;·&nbsp;
  <a href="#为什么选择-glaze"><strong>⚡ 为什么选择 Glaze</strong></a>
  &nbsp;·&nbsp;
  <a href="#实测内存表现"><strong>📊 实测内存</strong></a>
  &nbsp;·&nbsp;
  <a href="#常见问题-faq"><strong>❓ 常见问题</strong></a>
  &nbsp;·&nbsp;
  <a href="#从源码构建与开发"><strong>🛠️ 从源码构建</strong></a>
</p>

---

## 演示与界面实拍

<p align="center">
  <img src="docs/media/glaze-demo.gif" width="880" alt="Glaze Live Walkthrough" />
</p>

<p align="center">
  📦 <a href="https://github.com/wewen1236/glaze/releases/latest"><strong>前往 Releases 下载最新正式版 Glaze.app</strong></a>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  🎬 <a href="https://github.com/wewen1236/glaze/releases/latest/download/glaze-demo.mp4"><strong>观看 1080p 高清演示视频（MP4）</strong></a>
</p>

| 概览页（浅色 · 纯系统底色极省内存） | 概览页（深色 · 冰川蓝 / 极光青折线图） |
| :---: | :---: |
| ![Overview Light](docs/media/overview-light.png) | ![Overview Dark](docs/media/overview-dark.png) |

| 节点矩阵（并发测速 · 一键优选最快） | 设置页（深色 · 液态玻璃材质 / 住宅出口 / 开机自启） |
| :---: | :---: |
| ![Nodes Matrix](docs/media/nodes.png) | ![Settings Dark](docs/media/settings-dark.png) |

<p align="center">
  <strong>菜单栏常驻面板（关窗不断代理 · 极简双菱叠窗矢量图标 · 快捷切换节点与住宅出口）</strong><br/><br/>
  <img src="docs/media/menubar.png" width="320" alt="Menu Bar Popover" />
</p>

---

## 为什么选择 Glaze

很多桌面代理客户端基于 Electron / WebView 封装，长期挂在后台动辄占用 200–400 MB 内存，也很难融入 macOS 26 的原生液态玻璃质感。**Glaze 从零采用「Rust C-ABI 增量核心 × macOS 26 原生 SwiftUI 壳」架构**，把体积、功耗与原生体验做到极致：

| 对比维度 | **Glaze**（SwiftUI 6.4 + Rust 静态库） | 常见 Electron / WebView 客户端 |
| :--- | :--- | :--- |
| **原生材质与排版** | 原生 `NavigationSplitView` + 单层 `.glassEffect()` 液态玻璃 + 等宽数字 | 网页 CSS 模拟毛玻璃，难以同步系统深浅色与无障碍对比度 |
| **前台物理脏内存** | **44.3 MB**（纯系统底色）/ **53 MB**（自定义壁纸） | 通常 200–400+ MB |
| **关窗退居菜单栏** | 主动冻结动画、轮询降频至 3s、`IOSurface` 显存直降 **95%**（回落至 **48 MB**） | 渲染进程常驻，显存与内存难释放 |
| **控制面核心开销** | Rust 增量切片 FFI（高频帧 `< 512 B`），引擎堆内存 **`< 0.25 MiB`** | JS 运行时 + 频繁全量状态序列化 |
| **安全与权限模型** | **纯用户态零 `sudo`**，无特权后台守护进程，退出或崩溃自动恢复系统代理 | 部分功能需安装 root Helper / 虚拟网卡驱动 |

---

## 核心特性

- **macOS 26 原生 Liquid Glass 与 Apple Music 级舒展排版**
  - 原生侧边栏、严格单层 `.glassEffect()` 页面标题与「规则 / 全局 / 直连」模式胶囊（零双层套娃）、白底高斯模糊双菱叠窗图标与配套菜单栏模板图标。
  - 统一语义字阶体系（主指标 `22pt Bold`、卡片标题 `15.5pt`、正文 `13.5pt`），所有速率、延迟与连接计数严格启用等宽数字（`.monospacedDigit()`），高速跳动零横向抖动。
  - **1 秒沉稳速率读数 + 利落折线图**：下载（冰川蓝）与上传（极光青）按 1 秒平滑窗口配合 Apple 原生数字滚动过渡，附带 12% 单位迟滞防闪烁；流量图采用单次闭环多边形渐变填充与 0.28s 三次缓出，丝滑且极省内存。
- **按需定制的玻璃背景与壁纸**
  - 默认纯系统底色极省内存；可在 **「设置 → 背景与材质」** 随时切换 5 款内置弥散渐变预设或本地自定义壁纸（`ImageIO` 下采样缓存 + 亮度自适应护眼遮罩 + 实时模糊透光玻璃卡片）。
- **独立住宅 IP 出口一键热切**
  - 在 **「设置」** 页集中配置独立的 SOCKS5 / HTTP 静态住宅出口（凭据仅以 `0600` 权限存于本机私有目录），支持在 **「概览」** 页和 **菜单栏面板** 一键热切换开关，随时在日常分流与纯净住宅出口间无缝切换。
- **开箱即用的日常效率**
  - 支持直接拖拽 `.yaml` / `.yml` 到窗口一键导入、HTTPS 订阅添加与更新、Shadowsocks 2022 快速配置、内置带校验的 YAML 编辑器。
  - 策略组支持并发测速与 **「优选最快」**；切换 **「全局」** 模式时自动对齐主代理策略组（杜绝 Mihomo 默认 `GLOBAL → DIRECT` 导致外网超时）。
  - 支持原生 `SMAppService` 登录自启、单实例 `app.lock` 排他锁、`SIGTERM`/`SIGINT` 优雅退出防孤儿内核，以及 `system-proxy-restore.json` 崩溃自动回滚系统代理。

---

## 3 分钟快速上手

> [!NOTE]
> **系统要求**：Apple Silicon（M1 / M2 / M3 / M4）Mac，系统版本 **macOS 26.0 (Tahoe)+**。

### 1. 下载与安装

1. 前往 [**GitHub Releases**](https://github.com/wewen1236/glaze/releases/latest) 下载最新的 `Glaze-v*-arm64.zip`。
2. 双击解压后，将 **`Glaze.app`** 拖入 `/Applications`（应用程序）文件夹。

> [!IMPORTANT]
> **首次打开若提示「无法验证开发者」或「已损坏，无法打开」**
> 本项目为免费开源软件，采用本地 Ad-hoc 签名（未经 Apple 付费开发者账号公证），macOS Gatekeeper 会对从浏览器下载的未公证应用加上隔离标记。打开「终端（Terminal）」执行一次下面两行命令即可正常使用：
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glaze.app
> open /Applications/Glaze.app
> ```

### 2. 导入代理配置（3 选 1）

首次打开时，概览页顶部会显示 **「快速开始」** 引导栏：

1. **直接拖拽导入（最快）**：将任意 Clash / Mihomo 兼容的 `.yaml` 或 `.yml` 文件直接拖进 Glaze 窗口，松手即校验并导入。
2. **添加 HTTPS 订阅**：复制订阅链接，点概览页 **「粘贴订阅」**，或在 **「配置」** 页（`⌘3`）点 **「添加订阅」**。
3. **手动添加 Shadowsocks 2022 节点**：在 **「配置」** 页点 **「Shadowsocks」**，填入服务器、端口与密码即可生成配置。

### 3. 启动代理并让流量生效

1. 回到 **「概览」** 页（`⌘1`），点击右上角 **「启动代理」**（或按 **`⌘R`**）。
2. 状态变为 **「代理运行中」** 后，按需选择接管方式（可同时使用）：
   - **接管浏览器与系统应用**：打开左下角 **「系统代理」** 开关（或按 **`⌘⇧S`**），自动配置当前网络服务（默认 `Wi-Fi`），退出或异常重启时自动还原。
   - **一键切换独立住宅 IP 出口**：先在 **「设置」** 页（`⌘,`）填入 SOCKS5 / HTTP 静态出口参数，随后可在概览页右下角或菜单栏面板一键热切。
   - **接管终端（Git / curl / Homebrew / Claude / Codex）**：点击概览页顶部状态栏的 **「终端命令」** 一键复制环境变量，粘贴到终端即可：
     ```bash
     export https_proxy=http://127.0.0.1:17890 http_proxy=http://127.0.0.1:17890 all_proxy=socks5://127.0.0.1:17890
     ```

### 4. 日常控制与快捷键

- **随时切模式**：点击顶部悬浮液态玻璃胶囊中的 **「规则 / 全局 / 直连」**（实时热切换，无需重启内核）。
- **测速与优选**：在 **「节点」** 页（`⌘2`）点 **「优选最快」** 自动测速并选中最低延迟节点，也可点击单个节点的延迟徽章独立重测。
- **排障三件套**：**「规则」**（`⌘4`）检索生效分流规则 · **「连接」**（`⌘5`）查看/断开实时会话 · **「日志」**（`⌘6`）按级别过滤内核输出。
- **关窗不断代理**：点主窗口左上角红色关闭按钮后，Glaze 会退居菜单栏持续代理并释放图形缓存；点击菜单栏**双菱叠窗图标**即可随时唤回或快捷操作。

| 快捷键 | 功能 |
| :---: | :--- |
| `⌘1` – `⌘7` | 切换 概览 / 节点 / 配置 / 规则 / 连接 / 日志 / 设置 |
| `⌘R` | 启动 / 停止 Mihomo 代理内核 |
| `⌘⇧S` | 开启 / 关闭 macOS 系统代理 |
| `⌘,` | 打开设置页 |
| `⌘Q` | 恢复系统代理并彻底退出 Glaze |

---

## 实测内存表现

以下数据均在 **Apple Silicon · macOS 26.7.3** 真实环境下使用系统原生 `footprint --pid` 与 Rust `GlobalAlloc` 探针测得：

| 测量项 | 实测结果 | 测量方式 |
| :--- | ---: | :--- |
| **Rust 引擎核心（`glaze_core`）堆内存** | **~147 KiB 增量 / ~216 KiB 总活跃堆**（`< 1 MiB` 预算） | Rust `GlobalAlloc` 单元测试探针 |
| **高频遥测 FFI 增量帧体积** | **`< 512 B`**（前台 500ms / 关窗 3s） | 增量切片 JSON 断言测试 |
| **默认前台物理脏内存（纯系统底色）** | **44.3 MB**（峰值 **44.9 MB**） | macOS 原生 `footprint --pid` |
| **自定义壁纸（前台 → 关窗退居菜单栏）** | **53 MB → 48 MB**（`IOSurface` 下降 **95%**） | macOS 原生 `footprint --pid` |
| **Mihomo 数据面子进程（上游 Go 内核）** | **~40 MB** | 独立进程，随代理启停 |

---

## 常见问题 (FAQ)

<details>
<summary><strong>1. 首次打开提示「Glaze 已损坏，无法打开」或「无法验证开发者」怎么办？</strong></summary>

这是 macOS 对未经 Apple 付费公证的开源软件触发的 Gatekeeper 隔离提示，并非文件真的损坏。将 `Glaze.app` 放入 `/Applications` 后，在终端运行一次即可解除隔离属性：
```bash
xattr -dr com.apple.quarantine /Applications/Glaze.app
open /Applications/Glaze.app
```
</details>

<details>
<summary><strong>2. 为什么只支持 Apple Silicon 和 macOS 26.0+？</strong></summary>

Glaze 直接使用 macOS 26 (Tahoe) 引入的原生 SwiftUI Liquid Glass（`.glassEffect()`、`ConcentricRectangle` 等系统 API）并针对 Apple Silicon (`arm64`) 编译，不引入旧系统兼容层或跨平台 WebView，因此才能做到 44 MB 的极轻内存与原汁原味的系统质感。
</details>

<details>
<summary><strong>3. 为什么不支持 TUN 虚拟网卡模式？</strong></summary>

TUN 模式通常需要安装常驻 root 特权守护进程或反复请求 `sudo` 提权。Glaze 刻意坚持 **纯用户态零提权** 原则：浏览器与桌面应用使用 macOS 原生系统代理（`⌘⇧S`），命令行工具使用概览页顶部一键复制的 `export` 环境变量，安全、透明且零系统侵入。
</details>

<details>
<summary><strong>4. 点击窗口关闭按钮后，程序去哪了？如何彻底退出？</strong></summary>

关闭主窗口会让 Glaze 退居屏幕右上角菜单栏（极简双菱叠窗图标）继续代理，并自动释放主窗口图形缓存。如需彻底退出并还原系统代理，请点击菜单栏面板右下角的 **「彻底退出」**，或在主窗口聚焦时按 **`⌘Q`**。
</details>

<details>
<summary><strong>5. 配置文件和壁纸保存在哪里？</strong></summary>

全部本地数据默认存放在私有目录 `~/Library/Application Support/Glaze`（权限 `0700`），不会上传到任何云端；开发或测试时也可通过环境变量 `GLAZE_DATA_DIR` 指定独立隔离目录。
</details>

---

## 从源码构建与开发

<details>
<summary><strong>展开查看目录架构、构建环境与验证命令</strong></summary>

### 目录架构

```text
glaze/
├── rust-core/                 # Rust C-ABI 静态库 (libglaze_core.a)
│   ├── include/glaze_core.h   # C-ABI 桥接头文件
│   └── src/
│       ├── lib.rs             # catch_unwind FFI 入口 + 引擎接缝与 1 MB 堆探针测试
│       ├── worker.rs          # MVU 后台状态机与增量切片版本号快照
│       ├── core.rs            # Mihomo 进程监管、GLOBAL 自动对齐与 REST API 客户端
│       ├── config.rs          # 配置模型、独立出口配置、YAML 校验与运行时生成
│       └── system_proxy.rs    # macOS networksetup 接管与崩溃回滚
├── swift-app/Sources/         # macOS 26 原生 SwiftUI 6.4 壳
├── assets/app-icon.png        # Apple HIG 白底高斯模糊双菱液态玻璃图标
├── docs/media/                # 官方截图与演示视频 / GIF
├── .github/workflows/ci.yml   # GitHub Actions 统一静态门禁与 Rust 编译检查
└── scripts/
    ├── build-app.sh           # 一键构建静态库 + SwiftUI 壳并签名打包 dist/Glaze.app
    ├── check.sh               # 统一检查门禁：8 项静态架构/卫生检查 + Rust 测试 + 波形不变量测试
    └── test-spline.sh         # 波形缓出、1 Hz 速率平滑与单位迟滞不变量测试
```

### 环境要求

- Apple Silicon Mac（`arm64`）与 **macOS 26.0+**
- Apple Command Line Tools（Swift 6.4+ / macOS SDK 26+，无需安装完整 Xcode）
- Rust stable 工具链（`cargo` / `rustc`）
- ARM64 版 [Mihomo](https://github.com/MetaCubeX/mihomo/releases) 二进制（通过 `MIHOMO_BIN` 指定，或置于 `.local/mihomo` / `PATH`）

### 构建与全量验证

```bash
# 1. 编译 libglaze_core.a + SwiftUI 壳并签名打包为 dist/Glaze.app
MIHOMO_BIN=/path/to/mihomo bash scripts/build-app.sh

# 2. 运行统一检查门禁（8 项静态架构/卫生检查 + Rust 核心单元测试 + 波形与速率不变量测试）
bash scripts/check.sh

# 3. 运行打包后的端到端回环转发自检（HTTP / SOCKS5 / 规则查询 / 端口自动切换）
"dist/Glaze.app/Contents/MacOS/Glaze" --self-test
```

</details>

---

## 致谢与反馈

- 代理数据面由上游开源项目 [Mihomo (MetaCubeX)](https://github.com/MetaCubeX/mihomo) 强力驱动。
- 本项目基于 [GNU GPL-3.0](LICENSE) 开源协议发布，与打包分发的 Mihomo 内核协议保持一致。
- 如果 Glaze 对你有帮助，欢迎点一颗 **Star ⭐** 支持！使用中遇到任何问题或功能建议，欢迎前往 [**Issues**](https://github.com/wewen1236/glaze/issues) 反馈交流。
