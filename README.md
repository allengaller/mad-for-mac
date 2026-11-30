# MadReader

> 给 Mac 的精简 Markdown 阅读器。打开一个目录 → 左侧文件树 → 点击即读。

[![CI](https://github.com/allengaller/mad-for-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/allengaller/mad-for-mac/actions/workflows/ci.yml)

## 特性

- **目录即书库** — ⌘O 选目录、拖放到窗口 / Dock 图标、`open -a` 打开；只索引 `.md / .markdown / .mdown / .mkd`，记住最近目录并在启动时恢复。
- **懒加载文件树** — 后台枚举、展开才读取，过滤 `.git` / `node_modules` 等噪音目录；几万个文件不卡。
- **秒开离线渲染** — WKWebView 单例复用 + 本地 marked.js / highlight.js，零第三方依赖；文档内的远程资源被 `WKContentRuleList` 阻断，外链点击仍交浏览器。
- **Mermaid 图** — 只对含 `mermaid` 代码块的文档注入运行时（3.4MB 大库不拖累普通文档），流程图 / 时序图离线渲染，跟随系统明暗主题重绘。
- **自动刷新** — FSEvents 监听目录：`git pull`、增删文件自动更新文件树；当前文件被外部修改才重读，不打断滚动位置（⌘R 手动全量刷新）。
- **编码宽容** — 自动识别 UTF-8（含 BOM）/ UTF-16 / GB18030，老仓库里的非 UTF-8 文档也能直接打开。
- **页内查找 ⌘F** — 实时高亮全部匹配、n/N 计数、↑↓ / Enter 循环跳转、Esc 关闭。
- **文章目录 ⇧⌘T** — 目录固定在阅读区左侧（布局与 mad-for-web 一致），滚动时高亮当前章节，点击直达；折叠状态跨启动记忆。
- **键盘流** — ↑↓ 切换文件、⌘R 刷新、⌘+ / ⌘- / ⌘0 缩放；Web 内容进程崩溃时自动恢复当前页面。
- **双发行形态，同一二进制** — 直接分发 `.dmg`（非沙盒）与 App Store 沙盒版由签名时的 entitlements 决定；沙盒下用 security-scoped bookmark 持久化目录访问权。

## 快速开始

要求 macOS 14+（Apple Silicon）。只需 Command Line Tools，**不要求完整 Xcode**。

```bash
make run    # 编译 → 打开 App
make test   # 单元测试（纯 swiftc，无 Xcode / XCTest 依赖）
make dmg    # 打包可分发的 .dmg
make mas    # 签名 + 打 Mac App Store .pkg（见 APP_STORE_CN.md）
```

| 目标 | 说明 |
|---|---|
| `make build` | swiftc 直编为 `build/MadReader.app` |
| `make gen` | 可选：用 XcodeGen 生成 `.xcodeproj`（需 `brew install xcodegen`） |
| `make icon` | 从矢量 mark 重新生成 AppIcon 全部尺寸 |
| `make icon-check` | 校验仓库内 AppIcon 与生成脚本一致（CI 同款门禁） |
| `make notarize` | Developer ID 签名 + 公证 + staple 的直发 dmg（见 APP_STORE_CN.md §7） |
| `make ci` | build + test，与 CI 一致 |
| `make clean` | 清理构建产物 |

版本号唯一来源是 `Config/Version.xcconfig`（Makefile 与 XcodeGen 共用）。

## 架构

单窗口、单数据源：`AppState` 是唯一可变状态；文件树后台懒加载；阅读区是一个进程级复用的 `WKWebView`。文档渲染全部发生在本地 WebView 内，原生侧只负责模板组装与 JS Bridge。

```mermaid
flowchart TB
    subgraph UI["表现层 · SwiftUI"]
        Welcome[WelcomeScreen]
        Sidebar[SidebarView 文件树]
        Reader[ReaderView 阅读区]
        Outline[OutlinePanel 文章目录]
    end
    subgraph STATE["状态层 · MainActor"]
        AppState[AppState · 单一数据源]
        Coord[ReaderCoordinator · 复用 WKWebView]
    end
    subgraph SVC["服务层 · Foundation"]
        Loader[FileTreeLoader 后台枚举]
        Watcher[FolderWatcher FSEvents]
        Store[BookmarkStore 书签]
        Renderer[MarkdownRenderer 模板]
    end
    subgraph WEB["渲染层 · WKWebView 离线"]
        Marked[marked.js]
        HLJS[highlight.js]
        Mermaid[mermaid.js 按需注入]
    end
    UI --> STATE
    STATE --> SVC
    Coord --> WEB
```

```mermaid
flowchart LR
    A[选中 .md] --> B[后台读取 + 编码识别]
    B --> C{含 mermaid 块?}
    C -- 是 --> D[注入 mermaid runtime]
    C -- 否 --> E[轻量装载]
    D --> F[loadHTMLString]
    E --> F
    F --> G[marked → HTML]
    G --> H[highlight.js 高亮]
    G --> I[mermaid.run 渲染图]
    G --> J[采集标题大纲 → JS Bridge]
```

模块职责、生命周期时序、并发不变量、沙盒状态机与构建管线等完整图解见 **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**。

## 项目结构

```
mad-for-mac/
├── MadReader/
│   ├── App/            # @main 入口、菜单命令、AppState、根布局
│   ├── Models/         # 文件节点、树加载、FSEvents、书签、文档读取（编码识别）
│   ├── Features/       # Sidebar / Reader / Outline / WelcomeScreen
│   └── Resources/      # marked.js / highlight.js / mermaid.js / page.css
├── Tests/              # 单元测试（harness + 按模块拆分的套件，纯 swiftc）
├── Scripts/            # GenerateAppIcon.swift（make icon）
├── Config/             # Version.xcconfig：版本号单一来源
├── docs/               # ARCHITECTURE.md 架构图解
├── archive/            # 旧项目归档
├── .github/workflows/  # CI：build + test + icon-check；Release：v* tag → dmg
├── Makefile            # build / run / test / icon / dmg / mas
├── project.yml         # XcodeGen 工程定义（可选）
├── MadReader.entitlements
├── LICENSE             # MIT
└── APP_STORE_CN.md     # 中国区上架手册
```

## 已知限制

- 切走再切回同一文件会回到顶部（阅读位置记忆未实现）。
- 只有单文档页内查找 ⌘F，不做全库搜索。
- 正式 AppIcon 已内置（`make icon` 从矢量 mark 重生成全部尺寸）；无 `actool` 的纯 CLT 环境会跳过 `Assets.car`，Dock 图标退回代码绘制的矢量 mark。

范围上刻意保持精简：不做编辑、同步 / 云、插件系统。

## 文档

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — 架构与关键流程（diagram 解析）
- [APP_STORE_CN.md](APP_STORE_CN.md) — 中国区上架实操手册

## License

MIT