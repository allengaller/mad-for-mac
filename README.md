# MadReader

> 给 Mac 的精简 Markdown 阅读器。打开一个目录 → 左侧文件树 → 点击即读。

[![CI](https://github.com/allengaller/mad-for-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/allengaller/mad-for-mac/actions/workflows/ci.yml)

## 特性

- **目录即书库** — ⌘O 选目录、拖放到窗口 / Dock 图标、`open -a` 打开；只索引 `.md / .markdown / .mdown / .mkd`，打开目录自动优先选中 `README.md` / `index.md`。
- **懒加载文件树** — 后台枚举、展开才读取，过滤 `.git` / `node_modules` 等噪音目录；几万个文件不卡。侧栏顶部可按文件名即时过滤。
- **快速打开 ⌘P** — 目录级 Markdown 索引 + 模糊匹配，回车或点击直达；⌘R / 切换目录后自动重建索引。索引覆盖整个书库（上限 50 万篇，四万级仓库也能全量命中）。
- **Wiki 双链 `[[…]]`** — 渲染前把 `[[路径|显示名]]` 改写成标准 Markdown 链接并可点开：先按文档目录相对解析，再查全库路径索引（精确路径 → 路径后缀 → 同名唯一）；代码块 / 行内代码 / `![[嵌入]]` 不动，解析不到的目标保持原文。
- **秒开离线渲染** — WKWebView 单例复用 + 本地 marked.js / highlight.js，零第三方依赖；文档内的远程资源被 `WKContentRuleList` 阻断，外链点击仍交浏览器；`../` 跨目录的本地图片按所选书库根目录放行。
- **Mermaid 图** — 只对含 `mermaid` 代码块的文档注入运行时（3.4MB 大库不拖累普通文档），流程图 / 时序图离线渲染，跟随系统明暗主题重绘。
- **自动刷新** — FSEvents 监听目录：`git pull`、增删文件自动更新文件树；当前文件被外部修改才重读，不打断滚动位置（⌘R 手动全量刷新）。
- **编码宽容** — 自动识别 UTF-8（含 BOM）/ UTF-16 / GB18030，老仓库里的非 UTF-8 文档也能直接打开。
- **页内查找 ⌘F** — 实时高亮全部匹配、n/N 计数、↑↓ / Enter 循环跳转、Esc 关闭。
- **文章目录 ⇧⌘T** — 目录固定在阅读区左侧（布局与 mad-for-web 一致），滚动时高亮当前章节，点击直达；折叠状态跨启动记忆。
- **导航记忆** — 前进 / 后退（⌘[ / ⌘]）、最近文件（菜单 + 欢迎页）、每篇文档的阅读位置（跨启动恢复）；失效的目录 / 文件条目自动过滤。
- **阅读增强** — 代码块一键复制、图片点击放大（lightbox）、顶部阅读进度条、frontmatter 折叠为「元信息」卡。
- **排版偏好** — 字号、版心宽度与米黄主题（菜单「阅读偏好」），修改即生效并跨启动记忆。
- **导出与定位** — 打印（⇧⌘P）、导出 PDF（⇧⌘E）、在 Finder 中显示（⇧⌘O）、复制文件路径（⌥⌘C）。
- **键盘流** — ⌘P 快速打开、↑↓ 切换文件（阅读区内同样有效）、⌘R 刷新、⌘+ / ⌘- / ⌘0 缩放；Web 内容进程崩溃时自动恢复当前页面。个人自用为主，不走上架 / 对外分发。

## 快速开始

要求 macOS 14+（Apple Silicon）。只需 Command Line Tools，**不要求完整 Xcode**。

```bash
make run    # 编译 → 打开 App
make test   # 单元测试（纯 swiftc，无 Xcode / XCTest 依赖）
make dmg    # 打包可备份/分享的 .dmg
```

| 目标 | 说明 |
|---|---|
| `make build` | swiftc 直编为 `build/MadReader.app` |
| `make gen` | 可选：用 XcodeGen 生成 `.xcodeproj`（需 `brew install xcodegen`） |
| `make icon` | 从矢量 mark 重新生成 AppIcon 全部尺寸 |
| `make icon-check` | 校验仓库内 AppIcon 与生成脚本一致（CI 同款门禁） |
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
│   ├── Models/         # 文件节点、树加载/导航、FSEvents、书签、编码读取、
│   │                    # 快速打开索引/模糊匹配、frontmatter、阅读偏好
│   ├── Features/       # Sidebar / Reader / Outline / QuickOpen / WelcomeScreen
│   └── Resources/      # marked.js / highlight.js / mermaid.js / page.css
├── Tests/              # 单元测试（harness + 按模块拆分的套件，纯 swiftc）
├── Scripts/            # GenerateAppIcon.swift（make icon）
├── Config/             # Version.xcconfig：版本号单一来源
├── docs/               # ARCHITECTURE.md 架构图解 + ROADMAP.md 开发计划
├── archive/            # 旧项目归档
├── .github/workflows/  # CI：build + test + icon-check
├── Makefile            # build / run / test / icon / dmg
├── project.yml         # XcodeGen 工程定义（可选）
└── LICENSE             # MIT
```

## 已知限制

- 只有单文档页内查找 ⌘F，不做全库搜索（见 Roadmap 迭代 3）。
- `[[note#heading]]` 只打开目标文档，不定位到章节；纯页内锚点 `[[#heading]]` 不处理。
- 正式 AppIcon 已内置（`make icon` 从矢量 mark 重生成全部尺寸）；无 `actool` 的纯 CLT 环境会跳过 `Assets.car`，Dock 图标退回代码绘制的矢量 mark。

范围上刻意保持精简：不做编辑、同步 / 云、插件系统。

## 文档

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — 架构与关键流程（diagram 解析）
- [docs/ROADMAP.md](docs/ROADMAP.md) — 功能发展建议与迭代状态

## License

MIT