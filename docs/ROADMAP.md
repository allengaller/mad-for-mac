# MadReader 开发计划（Roadmap）

> 定位：个人本地使用的 macOS Markdown 阅读器。原则：只做强化"打开即读"的功能，
> 每个迭代必须通过 `make ci`（build + 单测 + 模板契约测试）与真机 UI 冒烟。
> 最后更新：2026-12-08

## 迭代 1 · 已完成（2026-12）

| # | 功能 | 状态 | 实现要点 |
|---|---|---|---|
| 1 | 打开目录自动选 README / index | ✅ | `TreeNavigation.preferredEntry`（README → index → 首个文档） |
| 2 | 阅读位置记忆（按文件、跨启动） | ✅ | `ReadingPositionStore` + 页面按 pageKey 上报/恢复 scrollY |
| 3 | 前进 / 后退（⌘[ / ⌘]） | ✅ | `AppState` 历史栈（上限 50，去重） |
| 4 | 最近文件（菜单 + 欢迎页） | ✅ | `RecentFilesStore`，最多 8 条，失效条目自动过滤 |
| 5 | 代码块复制按钮 | ✅ | 页面 JS + `navigator.clipboard`（`execCommand` 兜底） |
| 6 | 图片点击放大 | ✅ | 纯 CSS lightbox，Esc / 点击关闭 |
| 7 | 阅读进度条 | ✅ | 顶部 2px 指示条，随 scrollspy 同源滚动事件更新 |

回归过程中顺带修复：

- 相对图片/同目录链接无法加载 → 改用 `madres://` 自定义 scheme 由应用提供文件（`LocalFileSchemeHandler`）
- WebView 获焦时 ↑↓ 被网页吞掉 → App 级按键监听（文本编辑状态自动放行）
- 外部打开事件产生重复窗口、Windows 抢用同一 WebView → 单窗口 `Window` 场景

## 迭代 2 · 已完成（2026-12）

| # | 功能 | 状态 | 实现要点 |
|---|---|---|---|
| 1 | 快速打开 ⌘P | ✅ | `QuickOpenIndex` 后台目录索引 + `FuzzyMatcher`；点击/回车直达，不改变根目录 |
| 2 | 侧栏文件名过滤 | ✅ | 过滤态平铺已加载树中的匹配文档（`TreeNavigation.loadedMarkdownFiles`） |
| 3 | 打印 / 导出 PDF | ✅ | `WKWebView.printOperation` / `createPDF` + 保存面板 |
| 4 | 排版偏好 | ✅ | `ReaderAppearance`（字号/版心/米黄主题）持久化 + CSS 注入，改动即重载保位 |
| 5 | frontmatter 元信息卡 | ✅ | `Frontmatter.split` 剥离 YAML，页面渲染折叠 `<details>` 卡片 |
| 6 | Finder 显示 / 复制路径 | ✅ | ⇧⌘O / ⌥⌘C |

回归过程中顺带修复：

- 快速打开的根目录包含判断受 `/tmp → /private/tmp` 符号链接影响，误触发重设根目录 → 统一解析符号链接后比较
- 快速打开面板输入焦点易被侧栏过滤框抢占；补 `.task` 聚焦延迟与 Return/Esc 的 AppKit 默认/取消动作兜底

## 迭代 3 · 下一步（按需挑做）

- 全库全文搜索：后台扫描 + 结果列表，点击复用现有跳转链路
- ~~`[[wiki 双链]]`~~ ✅ 已完成（2026-12-08）：`Models/Wikilinks.swift` 渲染前改写 + `MarkdownPathIndex` 全库路径索引（精确 / 后缀 / 同名唯一），打开目录时预热
- 渲染栈切换 markdown-it（与 mad-for-web 统一，获得脚注/公式生态；需重跑全部渲染测试）
- 标签页：刻意后置——先看"前进/后退 + 最近文件"是否已够用

## 明确不做

编辑能力、同步 / 云、插件体系、多窗口分屏——都会稀释"打开即读"的核心价值，
且与单数据源 / 单 WebView 架构冲突。

## 迭代流程

1. 更新本页状态（完成项标 ✅ 并写一行实现要点）
2. `make ci` 全绿（当前 151 项断言）
3. 真机 UI 冒烟（关键路径截图）
4. 一个迭代一个提交，提交信息引用对应条目