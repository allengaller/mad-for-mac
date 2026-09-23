# MadReader

> 给 Mac 的精简 Markdown 阅读器。打开一个目录 → 左边树状结构 → 点击即读 → 尽可能快。

## 特点

- 📂 **一键打开目录** — 选一个文件夹或把文件夹拖到 Dock 图标上，左侧自动生成 Markdown 文件树。
- 🌳 **树状导航** — 懒加载、后台扫描，只看 `.md / .markdown`，几万个文件也不卡。
- 🔄 **自动刷新** — FSEvents 监听目录：`git pull`、新建/删除文件自动反映到树；正在读的文件被外部修改后自动重读（⌘R 手动全量刷新）。
- 🔍 **页内查找** — ⌘F 查找条：实时高亮全部匹配、n/N 计数、↑↓ 循环跳转。
- 📑 **大纲面板** — ⇧⌘T 打开文档标题大纲，点击直达对应章节。
- ⚡ **秒开渲染** — WKWebView + 本地 marked.js / highlight.js，无网络依赖。
- 🎨 **精致排版** — 优秀的 CSS 排版，跟随系统暗色模式。
- 🪶 **极简原生** — Swift + SwiftUI，无依赖、内存占用极低；App Store 沙盒可选（见 [APP_STORE_CN.md](APP_STORE_CN.md)）。
- ⌨️ **键盘友好** — ↑↓ 切换文件、⌘F 页内查找、⌘R 刷新、Esc 关闭查找。

## 构建

需要 macOS 14+（Apple Silicon）。**不需要完整 Xcode**，只要有 Command Line Tools 即可用 `swiftc` 直接编译：

```bash
make run     # 编译 → 打开 app
make dmg     # 打包成可分发的 .dmg
make clean   # 清理
```

若安装了 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`），可用 `make gen` 生成可在 Xcode 里打开的工程（可选）。

> 注：当前环境用 `swiftc` 直编到 `.app` bundle，绕过了 `xcodebuild`（无需完整 Xcode）。Assets.car 资源编译（AppIcon/AccentColor）需要 Xcode 的 `actool`，缺失时会自动跳过，不影响应用运行。

## 项目结构

```
mad-reader/
├── archive/susu-legacy/   # 旧项目归档（保留历史）
├── MadReader/             # 新项目源码
│   ├── App/               # @main 入口与菜单、全局状态、根布局
│   ├── Models/            # 树节点、后台遍历、FSEvents 监听、书签持久化
│   ├── Features/
│   │   ├── Sidebar/       # 目录树
│   │   ├── Reader/        # WKWebView 渲染 + 查找条
│   │   ├── Outline/       # 大纲面板（inspector）
│   │   └── WelcomeScreen.swift
│   └── Resources/         # marked.js / highlight.js / page.css
├── MadReader.entitlements # 沙盒（App Store 形态）
├── project.yml            # XcodeGen 配置
├── Makefile               # build / run / dmg / mas
└── APP_STORE_CN.md        # 中国区上架实操手册
```

## 开发进展

> 最后更新：2026-09-22（代码最后提交：2026-09-14）。功能开发已全部完成，`make build` 通过；剩下的都是上架流程项。

| 模块 | 状态 |
|---|---|
| 目录打开（⌘O / 欢迎页拖放 / Dock「打开方式」/ `open -a`）+ 最近目录 | ✅ 安全作用域书签持久化，重启自动恢复 |
| 文件树（后台懒加载、只列 `.md`、过滤 `.git`/`node_modules`、预取属性省 stat） | ✅ |
| 渲染（内置 marked.js + highlight.js，离线，明暗双主题 CSS） | ✅ WebView 单例复用，generation token 防快速切换串台 |
| 页内查找 ⌘F（浮动 HUD、实时高亮全部匹配、n/N 循环、Esc 关闭） | ✅ |
| 大纲面板 ⇧⌘T（inspector 栏、点击锚点跳转） | ✅ |
| FSEvents 自动刷新（去抖；只在动到当前文件时重读，不打断滚动） | ✅ 原计划外新增 |
| ⌘R 全量刷新、↑↓ 切换文件、文档内 `.md` 链接应用内跳转、外链交浏览器 | ✅ |
| App Store 沙盒双形态（`MadReader.entitlements` + `make mas`，同一二进制） | ✅ 本地 ad-hoc 冒烟通过（2026-09-14） |
| `make dmg` 直接分发 | ✅ |

**已知缺口**

- 阅读位置记忆 — 切走再切回同一文件会回到顶部（设计里有、未实现）。
- 全库全文搜索 — 刻意不做，见下方范围；目前只有单文档 ⌘F。
- `Assets.car`（AppIcon/AccentColor）需 Xcode 的 `actool`，当前环境跳过，用代码绘制的矢量 mark 兜底 Dock 图标。

**非代码待办（上架）**

开发者账号、ICP 备案（周期最长，需尽早启动）、正式证书签名后复跑自查清单、App Store Connect 元数据与截图 —— 完整流程见 [APP_STORE_CN.md](APP_STORE_CN.md)。

**范围（保持精简，不做）**

不做编辑功能、不做同步/云/数据库、不做插件系统。

## License

MIT
