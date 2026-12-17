# Verge Glass

**Verge Glass** 是一款面向 Apple Silicon **macOS 26 (Tahoe)** 的开源原生代理客户端，采用 **Core–Shell 架构**：底层由 Rust 编译为带 `catch_unwind` 保护的 C-ABI 静态库管理 Mihomo 内核、配置持久化与系统代理；前端采用纯原生 macOS 26 **SwiftUI**（`NavigationSplitView`、`.glassEffect()`、`ConcentricRectangle`、60fps Metal `Canvas`、`MenuBarExtra`）提供高密度 Clash Verge Rev 风格仪表盘体验。

## 特性

- **macOS 26 原生 Liquid Glass 与自定义背景**
  - 遵循 Apple macOS 26 原生视觉规范：`NavigationSplitView` 侧边栏、单层原生分段路由切换器（`.sharedBackgroundVisibility(.hidden)` 零套娃）、无框高对比页面大标题、弹出面板与 Toast。
  - 支持内置 5 款弥散渐变预设与本地图片自定义背景（ImageIO 硬件下采样缓存 + 32×32 壁纸亮度自适应遮罩），卡片采用 `.glassEffect(.regular.tint(...))` 局部实时模糊，可自由调节模糊度、遮罩强度与卡片乳白度；抗冲淡 `GlassInk` 文字令牌保证极端明暗壁纸下依然清晰可读。
  - 默认跟随 macOS 系统深浅色，设置页支持手动切换（跟随系统 / 浅色 / 深色）与 6 种 Apple 系统强调色；所有速率、延迟与计数启用等宽数字（`monospacedDigit()`）防止跳动。
- **7 页完整仪表盘**
  - **概览**：状态控制条、4 列 KPI 卡片、60fps 保单调 Hermite 实时双曲线流量波形图（零回折/零过冲/阻尼 Y 轴）、严格等高的「系统代理」与「终端代理（Mixed 端口 + 一键复制 `export` 环境变量命令）」快捷卡片，以及内核异常退出与外部系统代理漂移告警。
  - **节点**：可折叠策略组、自适应 3 列节点卡片矩阵、整组并发测速、独立点击延迟徽章单点测速、按延迟/名称排序、隐藏超时、定位当前选中节点。
  - **配置**：支持本地 YAML 导入、HTTPS 订阅添加与更新、Shadowsocks 2022（敏感字段支持显隐切换），内置重命名、带 Mihomo 校验的 YAML 弹窗编辑器与 Finder 打开目录。
  - **规则 & 连接**：高密度原生列表，支持规则实时检索与策略着色、活动连接流量排序与单条/全部断开。
  - **日志 & 设置**：默认 `warning` 日志级别（支持 `silent / error / warning / info / debug` 切换）、关键词与级别筛选、自动滚底与复制；原生 macOS 分组设置页统一管理外观、背景材质、菜单栏、端口、测速与内核参数。
- **菜单栏常驻（`MenuBarExtra`）**
  - 关闭主窗口退居后台继续代理，菜单栏弹出控制中心式快捷面板（启停代理、切模式、实时网速、系统代理开关、主策略组速切节点、打开主窗口、彻底退出）。
  - 支持可选菜单栏实时网速展示，以及 `.regular`（保留 Dock 图标）/ `.accessory`（纯菜单栏模式）切换。
- **单进程安全架构**
  - Rust 核心通过 MVU 单向状态流与 7 切片版本号快照（`telemetry / proxies / connections / rules / settings / logs / status`）驱动 SwiftUI，250ms 高频流量采样与 1.5s 节点轮询解耦，避免遥测抖动无关页面。
  - 独立数据目录 `~/Library/Application Support/Verge Glass`（权限 `0700`），配合 `app.lock` 排他锁与 `system-proxy-restore.json` 崩溃回滚机制。

## 架构概览

```text
verge-glass/
├── rust-core/                 # Rust C-ABI 静态库 (libverge_core.a)
│   ├── include/verge_core.h   # C-ABI 桥接头文件
│   └── src/
│       ├── lib.rs             # catch_unwind FFI 入口 + 引擎接缝测试
│       ├── worker.rs          # MVU 后台状态机与切片版本号快照
│       ├── core.rs            # Mihomo 进程监管与 REST API 客户端
│       ├── config.rs          # 配置模型、YAML 校验与运行时生成
│       └── system_proxy.rs    # macOS networksetup 接管与崩溃回滚
├── swift-app/Sources/         # macOS 26 原生 SwiftUI 6.4 壳
├── assets/app-icon.png        # 应用图标源图（打包时自动生成 .icns）
├── scripts/
│   ├── build-app.sh           # 可移植编译脚本：构建静态库 + SwiftUI 并签名打包 .app
│   ├── test-spline.sh         # 保单调 Hermite 波形不变量与性能测试
│   └── check-oss-hygiene.sh   # 开源发布前去私有化与顶栏单层门禁检查
├── .cursor/skills/verify-verge-glass/  # 隔离式端到端验证技能与控制脚本
└── SPEC.md                    # 完整产品与架构规格文档
```

## 环境要求

- Apple Silicon Mac（`arm64`）
- **macOS 26.0+**（支持原生 SwiftUI `.glassEffect()`、`ConcentricRectangle` 与 `.sharedBackgroundVisibility(.hidden)`）
- Apple Command Line Tools（Swift 6.4+ / macOS SDK 26+）
- Rust stable 工具链（`cargo` / `rustc`）
- Mihomo 内核二进制（ARM64，可通过 `MIHOMO_BIN=/path/to/mihomo` 指定，或放置于 `.local/mihomo` / `PATH` 中）

## 构建与运行

```bash
# 编译 libverge_core.a + SwiftUI 壳并签名打包为 dist/Verge Glass.app
# （如 mihomo 不在 PATH 或 .local/mihomo，可通过 MIHOMO_BIN 指定）
MIHOMO_BIN=/path/to/mihomo bash scripts/build-app.sh

# 打开应用
open "dist/Verge Glass.app"
```

## 测试与验证

```bash
# 1. 运行开源卫生门禁（零私有配置残留、零硬编码绝对路径、顶栏单层不变量）
bash scripts/check-oss-hygiene.sh

# 2. 运行 Rust C-ABI 引擎接缝测试（互斥锁、FFI 安全、YAML 校验、端口回退、背景与对比度）
cargo test --manifest-path rust-core/Cargo.toml

# 3. 运行保单调流量波形不变量测试（零回折 / 零负值 / 零过冲）
bash scripts/test-spline.sh

# 4. 运行打包后的端到端回环转发自检（HTTP / SOCKS5 / 规则查询 / 端口自动切换）
"dist/Verge Glass.app/Contents/MacOS/VergeGlass" --self-test

# 5. 隔离式完整验证（不触碰真实配置目录与系统代理）
RUN_ID="verify-$(date +%s)"
.cursor/skills/verify-verge-glass/scripts/control-verge seed --run-id "$RUN_ID"
.cursor/skills/verify-verge-glass/scripts/control-verge launch --run-id "$RUN_ID"
.cursor/skills/verify-verge-glass/scripts/control-verge doctor --run-id "$RUN_ID"
.cursor/skills/verify-verge-glass/scripts/control-verge cleanup --run-id "$RUN_ID"
```

## 数据目录与安全说明

- 默认配置与日志存储在独立目录 `~/Library/Application Support/Verge Glass`（权限 `0700`），可通过环境变量 `VERGE_GLASS_DATA_DIR` 指定隔离目录。
- 本项目聚焦纯用户态零提权运行（HTTP / SOCKS5 本地监听 + macOS 系统代理），**不包含**需要 root 提权的 TUN 虚拟网卡模式。
- 代理内核由上游 [Mihomo (MetaCubeX)](https://github.com/MetaCubeX/mihomo) 提供支持。
