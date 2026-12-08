# MadReader 架构解析

> 以图为主：模块分层、领域模型、核心流程时序、并发模型、沙盒状态机与构建管线。
> 源码：`MadReader/`（Swift 5 / SwiftUI + WebKit，约 2k 行）。最后更新：2026-12-01。

## 目录

1. [设计目标与约束](#1-设计目标与约束)
2. [系统上下文](#2-系统上下文)
3. [分层架构](#3-分层架构)
4. [模块职责](#4-模块职责)
5. [领域模型](#5-领域模型)
6. [流程一：启动恢复与打开目录](#6-流程一启动恢复与打开目录)
7. [流程二：文件树懒加载](#7-流程二文件树懒加载)
8. [流程三：渲染管线](#8-流程三渲染管线)
9. [流程四：FSEvents 自动刷新](#9-流程四fsevents-自动刷新)
10. [流程五：查找 / 大纲 / 缩放（JS Bridge）](#10-流程五查找--大纲--缩放js-bridge)
11. [并发模型与不变量](#11-并发模型与不变量)
12. [沙盒与持久化](#12-沙盒与持久化)
13. [构建与发布管线](#13-构建与发布管线)
14. [工程保障](#14-工程保障)
15. [修改指南](#15-修改指南)

---

## 1. 设计目标与约束

| 目标 | 实现方式 | 边界 / 代价 |
|---|---|---|
| 打开即读，无索引 | 懒加载文件树，只枚举展开的目录 | 首次展开有后台磁盘 IO |
| 离线、零依赖 | JS/CSS 全部随包，WebView 不联网 | 包体 ~3.9MB（主要是 mermaid 3.4MB） |
| 渲染秒开 | WebView 进程级复用；HTML 模板只组装一次；mermaid 按需注入 | 单 WebView 串行装载，靠 generation token 防串台 |
| 大目录不卡 | 后台枚举 + 预取 `isDirectory`，过滤噪音目录 | 磁盘变更刷新会重枚举已加载目录 |
| 本地自用 | 无账号 / 无沙盒依赖；`make run`、`make dmg` 即用 | 不提供上架与对外分发通道（按需求已移除） |
| 键盘优先 | 菜单命令直接驱动 `AppState` | — |

---

## 2. 系统上下文

```mermaid
flowchart LR
    User([用户]) -->|⌘O / 拖放 / Dock 打开| App[MadReader.app]
    FS[(本地 Markdown 目录)] -->|FSEvents 变更事件| App
    App -->|最近打开 / 文档树| User
    App -->|外链 http / https / mailto| Browser[默认浏览器]
    App -->|bookmark / recents| Defaults[(UserDefaults<br/>本地偏好)]
```

应用完全离线：不发起任何网络请求，外部链接一律交给默认浏览器。

---

## 3. 分层架构

```mermaid
flowchart TB
    subgraph P["表现层 · SwiftUI"]
        Welcome[WelcomeScreen<br/>空状态 / 拖放 / 最近打开]
        Sidebar[SidebarView / NodeRow<br/>文件树]
        Reader[ReaderView + FindBar<br/>阅读区与查找 HUD]
        Outline[OutlinePanel<br/>文章目录（左侧栏）]
    end
    subgraph S["状态层 · MainActor"]
        AppState[AppState<br/>唯一数据源单例]
        Coord[ReaderCoordinator<br/>WKWebView 宿主单例]
    end
    subgraph V["服务层 · Foundation"]
        Loader[FileTreeLoader<br/>后台目录枚举]
        Watcher[FolderWatcher<br/>FSEvents 去抖]
        Store[BookmarkStore<br/>security-scoped 书签]
        DocLoader[DocumentLoader<br/>编码识别读取]
        Renderer[MarkdownRenderer<br/>HTML 模板组装]
    end
    subgraph W["Web 内容世界 · WKWebView（离线）"]
        Marked[marked.js]
        HLJS[highlight.js]
        Mermaid[mermaid.js 按需]
        PageJS[模板内 JS<br/>大纲 / 查找 / 主题重绘]
    end
    P -->|@Published 观察| S
    S --> V
    Coord -->|loadHTMLString| W
    AppState -.->|outline 回传| Outline
```

关键取舍：**状态收敛在单个 `AppState` 单例**（遵循 SwiftUI 单窗口模型），视图全部是它的投影；渲染的"第二真相"（DOM）由 `ReaderCoordinator` 统一持有，避免视图重建导致 WebView 重载。

---

## 4. 模块职责

| 文件 | 职责 | 关键点 |
|---|---|---|
| `App/MadReaderApp.swift` | `@main`、菜单命令、外部打开事件路由 | `handlesExternalEvents` 把 Dock/Finder 打开事件收敛到同一窗口；`onOpenURL` 区分目录与 `.md` |
| `App/AppState.swift` | 当前目录、选中文件、展开集合、扁平列表、大纲、刷新令牌、导航历史、最近文件、快速打开、侧栏过滤、阅读偏好 | 所有变更在主线程；`rootFolder` 只经 `open(_:)`/`navigate` 写入；所有导航经 `select` / `openFile` / `navigate` 记录历史与最近文件；快速打开按解析符号链接后的路径判断是否在当前根内；偏好变更自增 `refreshToken` 触发原地重载 |
| `App/ContentView.swift` | 根布局：欢迎页 ↔ 侧栏 + 文章目录列 + 阅读区 | 目录列内嵌于 detail、紧贴阅读区左侧（对齐 mad-for-web 的 reader-layout）；仅当大纲 >1 项且偏好开启时出现 |
| `Models/FileNode.swift` | 树节点（URL 即身份） | `ObservableObject`，`children` 异步填充自动触发 UI 刷新；类型判定仅看扩展名 |
| `Models/FileTreeLoader.swift` | 单层目录枚举、过滤、排序 | 预取 `isDirectoryKey` 避免逐项 `stat`；文件夹优先 + 大小写不敏感排序；跳过 `.git`、`node_modules`、隐藏目录等 |
| `Models/TreeNavigation.swift` | 纯函数：可见行扁平化、↑↓ 选择步进、README/index 优先选中、侧栏名字过滤 | 不依赖 SwiftUI / 文件系统；展开语义与钳制边界由单测覆盖 |
| `Models/FuzzyMatcher.swift` | 快速打开的模糊匹配与排序 | 子串优先于子序列，位置/连续/词首加分；纯函数、单测覆盖 |
| `Models/QuickOpenIndex.swift` | 目录级 Markdown 索引（后台构建） | 复用侧栏 skip 规则；符号链接解析后计算相对路径；条目预存小写 `searchKey` 供 ⌘P 打分；上限 50 万篇 |
| `Models/Wikilinks.swift` | `[[wikilink]]` 改写 + 全库路径索引 | 渲染前把双链改写成相对 Markdown 链接（跳过围栏/行内代码/`![[嵌入]]`）；解析顺序：文档相对 → 索引精确路径 → 路径后缀 → 同名唯一；`MarkdownPathIndex` 按书库根缓存，⌘R / 换根失效，打开目录时预热 |
| `Models/Frontmatter.swift` | 拆分 YAML frontmatter 与正文 | 支持 CRLF / 空元数据 / EOF 结束标记；原文保留兜底 |
| `Models/ReaderAppearance.swift` | 字号 / 版心 / 米黄主题偏好 | Codable 持久化 + 钳制；生成注入页面的 CSS（米黄通过覆写调色板变量） |
| `Models/ReadingPositionStore.swift` | 每篇文档的滚动位置（按路径持久化） | 带时间戳的 LRU 裁剪（200 条上限）；主线程访问 |
| `Models/RecentFilesStore.swift` | 最近文件（路径列表，最多 8 条） | 去重置顶；读取时过滤已删除文件 |
| `Features/Reader/LocalFileSchemeHandler.swift` | `madres://` 自定义 scheme 提供本地子资源 | 前缀校验防目录穿越；替代 `loadHTMLString` 无法授权的 file:// 子资源；作用域为所选书库根目录（文档在其外时退化为文档目录），`../` 跨目录图片可加载 |
| `Models/FolderWatcher.swift` | FSEvents 递归监听 + 0.5s 去抖 | C 回调经 `Unmanaged` 圈主线程；事件批量合并后一次回调 |
| `Models/BookmarkStore.swift` | 最后目录 / 最近目录持久化 | security-scoped bookmark；首次启动从旧路径键迁移；失效条目自动丢弃 |
| `Models/DocumentLoader.swift` | 读文件 + 编码识别 | UTF-16(BOM) → UTF-8 → GB18030 → Latin-1 兜底；`mappedIfSafe` 读大文件 |
| `Features/Sidebar/SidebarView.swift` | 递归树行 + 顶部文件名过滤 | 展开状态本地 `@State` 种子化自全局集合，规避重入环；过滤态平铺已加载树中的匹配文档 |
| `Features/QuickOpen/QuickOpenView.swift` | ⌘P 快速打开面板 | 模糊列表、↑↓/Enter/Esc（含 AppKit 默认/取消动作兜底）、点击直达 |
| `Features/Reader/ReaderView.swift` | 阅读区、查找条、导航策略、缩放、阅读位置上报 | WebView 单例；`updateNSView` 对同 (url, refresh) 去重；generation token 丢弃乱序装载；外链交浏览器、`.md` 链接应用内跳转；Web 内容进程崩溃后重放最后一页；`WKContentRuleList` 阻断 http(s) 子资源；页面 origin 用 `madres://`；App 级按键监听把 WebView 内的 ↑↓ 转成切换文件（文本编辑放行） |
| `Features/Reader/MarkdownRenderer.swift` | 组装完整 HTML + 页面内 JS | 模板一次组装；Markdown 以 JSON payload 注入（转义 `</`、U+2028/2029）；mermaid 是文档级按需注入的 user script |
| `Features/Outline/OutlineView.swift` | 文章目录（阅读区左侧栏） | 滚动 spy 经 `mrActive` 消息处理器高亮当前章节；点击 `scrollIntoView`；收起按钮 + 可见性持久化（`MR.tocVisible`） |
| `Features/WelcomeScreen.swift` | 空状态 + 品牌 mark | `MadLogo` 同时是 Dock 图标兜底（无 `actool` 时） |

---

## 5. 领域模型

```mermaid
classDiagram
    direction LR
    class AppState {
        +shared: AppState
        +rootFolder: URL?
        +rootNode: FileNode?
        +selectedFile: FileNode?
        +flatNodes: [FileNode]
        +expandedURLs: Set~URL~
        +recentFolders: [URL]
        +refreshToken: Int
        +outline: [OutlineItem]
        +open(url: URL)
        +toggle(node: FileNode)
        +refresh()
        +moveSelection(by: Int)
    }
    class FileNode {
        +url: URL
        +name: String
        +kind: Kind
        +children: [FileNode]?
        +isLoaded: Bool
        +isFolder: Bool
    }
    class FileTreeLoader {
        +loadChildren(of: URL) [FileNode]
        +shouldSkip(name: String) Bool
    }
    class FolderWatcher {
        +start(url: URL)
        +stop()
    }
    class BookmarkStore {
        +shared: BookmarkStore
        +recordOpen(url: URL)
        +lastFolderData() Data?
        +recentDatas() [Data]
        +resolve(data: Data) URL?
    }
    class ReaderCoordinator {
        +shared: ReaderCoordinator
        +webView: WKWebView
        +onOutline: OutlineHandler
        +pageZoom: CGFloat
        +requestLoadIfNeeded(url: URL, refresh: Int) Int?
        +load(html: String, baseURL: URL, generation: Int, needsMermaid: Bool)
        +zoomIn()
        +zoomOut()
        +resetZoom()
    }
    class MarkdownRenderer {
        +render(source: String, baseURL: URL?) String
        +needsMermaid(source: String) Bool
        +mermaidRuntime: String?
    }
    class DocumentLoader {
        +loadSource(at: URL) String
        +decode(data: Data) String
    }
    class OutlineItem {
        +level: Int
        +text: String
        +id: String
    }

    AppState o-- FileNode : rootNode
    AppState --> FileTreeLoader : 枚举
    AppState --> FolderWatcher : 监听
    AppState --> BookmarkStore : 持久化
    AppState --> OutlineItem : outline
    ReaderCoordinator --> MarkdownRenderer : 组装
    ReaderCoordinator ..> DocumentLoader
    FileTreeLoader ..> FileNode : 创建
```

`FileNode` 的相等 / 哈希只基于 `url`——树刷新后节点对象可以替换，SwiftUI 行按 URL 保持身份，选中与展开不会丢。

---

## 6. 流程一：启动恢复与打开目录

```mermaid
sequenceDiagram
    autonumber
    participant M as macOS / 用户
    participant App as MadReaderApp
    participant S as AppState
    participant B as BookmarkStore
    participant T as FileTreeLoader
    participant R as ReaderCoordinator
    participant W as WKWebView

    M->>App: 启动 / ⌘O / 拖放 / 外部打开
    App->>S: AppState.shared（单例 init）
    S->>B: lastFolderData() + recentDatas()
    B-->>S: security-scoped bookmark Data
    alt 目录可解析且存在
        S->>S: startAccessingSecurityScopedResource()
        S->>S: openRoot(url) → pendingAutoSelect = true
        S->>T: loadChildren(root)（后台）
        T-->>S: 子节点（主线程合并）
        S->>S: rebuildFlat() → 自动选中首个 .md
        S->>R: selectedFile 变化
        R->>R: requestLoadIfNeeded → generation += 1
        R->>W: loadHTMLString(后台渲染好的 HTML)
        W-->>R: didFinish
        R->>S: onOutline(标题列表)
    else 书签失效 / 目录被删除
        S->>S: 显示欢迎页（最近列表自动过滤失效项）
    end
```

要点：

- 启动恢复走 `init` 直接赋值 + `openRoot`，**不经过** `open(_:)` 的 `didSet` 语义（历史上 init 期间 didSet 被跳过导致恢复失效）。
- `open(_:)` 是唯一的"用户主动打开"入口：写书签 → 更新最近列表 → 持有安全作用域 → 应用到树。
- 自动选中只在根目录**首次装载完成后**发生（`pendingAutoSelect`），消除了"选中了但子节点不存在"的竞态；选中目标优先 README.md → index.md → 首个文档。

---

## 7. 流程二：文件树懒加载

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant Row as NodeRow（DisclosureGroup）
    participant S as AppState
    participant T as FileTreeLoader（后台）
    U->>Row: 展开文件夹
    Row->>S: expandedURLs.insert(url)
    Row->>S: loadChildren(node)
    S->>S: guard 未加载 且 不在 loadingURLs
    S->>T: async userInitiated 枚举单层
    T->>T: 过滤（.git / node_modules / 隐藏）<br/>预取 isDirectory，文件夹优先排序
    T-->>S: main.async 子节点列表
    S->>S: loadingURLs.remove
    alt 加载期间根目录被替换为同 URL 的新节点
        S->>S: 把结果投递给当前 rootNode
    end
    S->>S: 若仍展开 → rebuildFlat()
    S-->>Row: children 填充（@Published 触发重绘）
```

去重与竞态设计：

| 机制 | 解决的问题 |
|---|---|
| `loadingURLs` | 展开动作、行 `onAppear`、`onChange` 三处触发同一目录时只枚举一次 |
| `guard force \|\| !isLoaded` | ⌘R / FSEvents 之外不重复加载已缓存目录 |
| 同 URL 根节点替换投递 | 重开同一目录瞬间旧请求返回，不会写进孤儿节点 |
| 折叠期间返回 | 只缓存 children 不重建扁平列表，下次展开直接呈现 |

> 排序规则：文件夹在前、文件在后，各自按名称大小写不敏感升序。非 Markdown 文件在枚举层就被过滤，树里不存在"其他文件"。

---

## 8. 流程三：渲染管线

### 8.1 装载与竞态控制

```mermaid
sequenceDiagram
    autonumber
    participant V as WebViewHost.updateNSView
    participant C as ReaderCoordinator
    participant Q as 后台队列 userInitiated
    participant W as WKWebView
    V->>C: requestLoadIfNeeded(A, refresh) → gen=7
    Note over C: 同一 (url, refresh) 重复调用返回 nil<br/>避免 SwiftUI 每次重绘都重载页面
    V->>Q: async 读取 A + 双链改写 + 组装 HTML
    V->>C: 用户快速切换到 B → gen=8
    Q-->>C: A 完成（gen=7）
    C->>C: gen ≠ 8 → 丢弃
    V->>Q: async 读取 B
    Q-->>C: B 完成（gen=8）
    C->>W: setMermaidRuntimeInstalled(needsMermaid)<br/>loadHTMLString(B)
    W-->>C: didFinish → evaluateJavaScript 取大纲
```

三层防串台：**requestedURL/refresh 去重**（同文档不重载）→ **generation token**（乱序完成丢弃）→ **WKWebView 单例**（视图重建不重载）。另外 `webViewWebContentProcessDidTerminate` 会重放最后一次装载的 HTML/参数（3 秒节流，防止确定性崩溃的页面死循环），WebKit 内容进程被系统回收后阅读区自动恢复。

### 8.2 HTML 模板组装（进程内一次）

```mermaid
flowchart LR
    subgraph Bundle["App Bundle Resources"]
        Marked[marked.min.js]
        HLJS[highlight.min.js]
        Page[page.css]
        HLL[highlight-light.css]
        HLD[highlight-dark.css]
        MM[mermaid.min.js]
    end
    Marked --> T[HTML 模板<br/>静态部分一次性拼装]
    HLJS --> T
    Page --> T
    HLL --> T
    HLD --> T
    T -->|render source| HTML[完整 HTML<br/>+ __mdSource JSON payload]
    MM -.->|needsMermaid=true 时<br/>WKUserScript atDocumentStart| W[WKWebView]
    HTML --> W
```

### 8.3 页面内执行顺序

```mermaid
flowchart TB
    A[loadHTMLString] --> B[解析标记]
    B --> C[marked.parse]
    C --> D{window.mermaid?}
    D -- 注入且含图块 --> E[把 mermaid 代码块替换为 .mermaid 宿主<br/>data-src 保留源码]
    E --> F[mermaid.initialize + run]
    C --> G[hljs 高亮剩余代码块]
    F --> H[系统明暗切换 →<br/>从 data-src 复原并重绘]
    B --> I[采集 h1–h4 → __mrOutline]
    I --> J[原生 evaluateJavaScript 拉取]
```

安全与兜底：

- Markdown 以 **JSON 字符串字面量**注入，`</` 转义为 `<\/`、U+2028/2029 转义，杜绝 payload 逃逸出 `<script>`，且解码后字节级还原原文。
- `marked` 抛错 → 页面回退为纯文本显示，永不留白。
- mermaid 单个图语法错误 → 由 mermaid 渲染错误图占位，不影响其余内容。
- mermaid 未注入（资源缺失）→ 图块保持为普通代码块，优雅降级。
- 每次导航安装 user script 都会执行它，所以**普通文档绝不携带 3.4MB mermaid**：`needsMermaid` 用正则识别 fenced block（支持引用、缩进与列表标记），只有需要时安装。
- **网络加固**：`WKContentRuleList` 阻断所有 http(s) 子资源（远程图片 / 样式 / 脚本 / 字体 / 媒体），文档无法发起外联；点击外链仍经导航代理交给系统浏览器。"完全离线"从文案承诺变成运行时不变量。
- **相对资源**：页面 origin 为 `madres://`，由 `LocalFileSchemeHandler` 只服务当前文档目录（前缀校验）；这是 `loadHTMLString` 用 `file://` base 时无法授权相对子资源的替代方案。
- **阅读辅助**：内容脚本安装代码块复制按钮（`navigator.clipboard`，失败回退 `execCommand`）、图片 lightbox；进度条与 scrollspy 共用 rAF 节流。
- **阅读位置**：payload 注入 `__mrInitialScroll` / `__mrPageKey`；滚动 250ms 去抖上报 `mrScroll`；包含 mermaid 图的文档在 `mermaid.run` 结束后二次恢复，避免异步撑高导致偏移。
- **排版与元信息**：`ReaderAppearance.css` 注入 `<style id="mr-appearance">`（字号/版心/米黄调色板）；frontmatter 经 `window.__mrFrontmatter` 注入，由页面脚本渲染为可折叠「元信息」卡。

---

## 9. 流程四：FSEvents 自动刷新

```mermaid
sequenceDiagram
    autonumber
    participant E as FSEvents 回调（专用串行队列）
    participant W as FolderWatcher（MainActor）
    participant S as AppState
    participant T as FileTreeLoader（后台）
    participant R as ReaderCoordinator
    E->>W: 原始路径批次（async 圈主线程）
    W->>W: 过滤 .DS_Store，合并 pending，重置 0.5s 去抖
    W->>S: onQuiesce(batch)（安静 0.5s 后一次）
    S->>T: force 重枚举所有已加载目录
    T-->>S: 新节点（主线程合并）
    S->>S: rebuildFlat()（展开与选中保持）
    alt batch 命中当前选中文件
        S->>R: refreshToken += 1 → 重读当前文档
    else 与当前文件无关
        Note over S: 只刷新树，不重置阅读滚动
    end
```

`git checkout` / 编辑器保存会瞬间产生成百上千事件，去抖把整批合并成一次刷新；"只在命中当前文件时重读"避免了无关写入打断阅读位置。

---

## 10. 流程五：查找 / 大纲 / 缩放（JS Bridge）

```mermaid
sequenceDiagram
    autonumber
    participant F as FindBar（SwiftUI）
    participant R as ReaderCoordinator
    participant D as 页面 DOM
    F->>F: 输入 150ms 去抖
    F->>R: evaluateJavaScript __mrFind(query)
    R->>D: TreeWalker 遍历文本节点<br/>跳过 .mermaid 内部
    D-->>R: 包裹 mark.mr-find，返回 {count,index}
    R-->>F: n/N 计数
    F->>R: __mrFindStep(±1) / Enter
    D-->>F: 循环步进 + scrollIntoView
    F->>R: 关闭 / Esc → __mrClear
    Note over D: 查找只操作文本节点，不重解析 DOM——mermaid SVG 不受影响
```

- **目录**：页面加载后 JS 收集 h1–h4（赋 id），`ReaderCoordinator.emitOutline()` 拉取 JSON → `AppState.outline` → 左侧目录列；页面滚动时 JS 以 rAF 节流上报视口顶部章节，经 `mrActive` WKScriptMessageHandler 回传 → `AppState.activeOutlineID` 高亮；点击通过 `scrollIntoView` 定位。标题 ≤1 个或用户折叠时目录列隐藏（与 mad-for-web 的 toc-empty / toc-collapsed 规则一致）。
- **阅读位置**：每次装载把 `ReadingPositionStore` 中的位置注入页面（`__mrInitialScroll`），滚动停止后页面把 `{y, page}` 上报给 `mrScroll` 处理器；仅当 `page` 与当前 `loadedPage.key` 一致才落盘，快速切换文档时过期上报被丢弃。
- **快速打开**：⌘P 首次打开时后台构建目录索引（按 skip 规则剪枝）；命中项若位于当前根内则直接 `select`（不改根目录），否则走 `openFile` 的正常导航；⌘R / 切换目录后索引失效重建。
- **缩放**：⌘+ / ⌘- / ⌘0 调 `WKWebView.pageZoom`（0.7–2.5，一步 0.1），状态挂在 WebView 上，切文档不丢。

---

## 11. 并发模型与不变量

```mermaid
flowchart TB
    subgraph MAIN["主线程 · MainActor"]
        UI[SwiftUI 渲染]
        AS[AppState 全部 @Published 变更]
        RC[ReaderCoordinator 装载 / 缩放]
        FW[FolderWatcher 去抖回调]
    end
    subgraph BG["后台 GCD 队列"]
        TI[FileTreeLoader 枚举<br/>userInitiated]
        RD[DocumentLoader 读取 + HTML 组装<br/>userInitiated]
        MM[mermaid runtime 预热<br/>utility]
    end
    subgraph FSQ["FSEvents 串行队列"]
        ES[事件收集]
    end
    ES -->|DispatchQueue.main.async| FW
    TI -->|main.async 合并| AS
    RD -->|main.async loadHTMLString| RC
```

必须维持的不变量：

1. `AppState` / `ReaderCoordinator` 标注 `@MainActor`，所有 `@Published` 写入发生在主线程。
2. `FileNode.children` 只在主线程写；节点创建（后台）不触碰已发布状态。
3. `rootFolder` 只经 `open(_:)` 赋值；`openRoot` 只负责树与监听。
4. 同一文档装载由 `(url, refreshToken)` 去重；跨文档由 `generation` 令牌淘汰。
5. `expandedURLs` / `selectedFile` 是 UI 的恢复依据：树刷新通过"同 URL 节点复用"保持二者不丢。
6. 每次导航都会执行已安装的 user script——大体积脚本必须条件安装。
7. 所有选中/跳转必须经 `AppState.select` / `openFile` / `navigate` / `open`：历史栈与最近文件只在这一层记录；回放历史时 `isTimeTraveling` 抑制再次记录。
8. 位置上报必须带 `pageKey` 且与当前 `loadedPage` 匹配才落盘——快速切换文档时旧页面的过期上报被丢弃。
9. 页面 origin 必须是 `madres://`（`file://` 无法授权相对子资源）；scheme handler 的可读根目录在每次装载时更新。
10. 偏好（字号/版心/主题）变更通过自增 `refreshToken` 原地重载，滚动位置由 `ReadingPositionStore` 保持。
11. 判断"文件是否在当前根内"必须解析符号链接后比较（`/tmp` → `/private/tmp`），否则快速打开会误改根目录。

---

## 12. 目录持久化与恢复

```mermaid
stateDiagram-v2
    [*] --> 无目录: 首次启动（欢迎页）
    无目录 --> 已打开: ⌘O / 拖放 / 外部打开
    已打开 --> 已打开: 切换目录
    已打开 --> 已持久化: recordOpen() 写 bookmark + recents
    已持久化 --> 已打开: 下次启动 resolve(bookmark) 成功
    已持久化 --> 无目录: 目录被删 / 书签失效（自动过滤）
```

- 应用按本地自用设计：不签名沙盒，`startAccessingSecurityScopedResource()` 仅作为 no-op 兼容调用保留，书签本身承担"轻量持久化"职责。
- 持久化键：`MR.lastFolderBM` / `MR.recentBM`（bookmark Data）。旧版本路径键 `MR.lastFolder` / `MR.recentFolders` 在首次启动时尽力迁移。
- 最近列表最多 8 条，重复打开去重置顶；解析失败 / 目录不存在的条目直接丢弃。

---

## 13. 构建与发布管线

```mermaid
flowchart LR
    SRC[Swift 源码 22 个文件] -->|swiftc -target arm64-apple-macos14| BIN[build/MadReader]
    RES[Resources .js / .css] --> APP
    VER[Config/Version.xcconfig] -->|版本号单源| PLIST
    PLIST[Info.plist 占位符替换] --> APP
    ASSETS[Assets.xcassets<br/>AppIcon 全尺寸] -.->|actool --app-icon 可用时| APP
    BIN --> APP[build/MadReader.app]
    APP -->|hdiutil UDZO + ad-hoc 重签| DMG[MadReader.dmg<br/>本机备份 / 内测]
```

- 优先使用 CLT 的 macOS 15.2 SDK：CLT 新版 SDK 的 SwiftUI 宏属性包装器依赖 `SwiftUIMacros` 插件，而纯 CLT 环境不带该插件；完整 Xcode 环境自动走默认 SDK。
- 版本号单一来源：`Config/Version.xcconfig`。Makefile 读取后替换 Info.plist 占位符；XcodeGen 经 `configFiles` 共用同一文件。
- AppIcon 全部尺寸由 `Scripts/GenerateAppIcon.swift` 以矢量重绘（`make icon`，几何与 `MadLogo` 一致），构建时经 `actool --app-icon` 编入 `Assets.car`。
- `make gen`（XcodeGen）仅用于在 Xcode 中编辑，不参与产物构建。
- `.dmg` 目标在打包前做 ad-hoc 重签，规避 Apple Silicon 上未签名分发包"已损坏"的 Gatekeeper 提示；仅适合本机 / 内测。
- 项目按**个人本地使用**定位：上架（App Store）与对外分发（公证 / Release）流程已移除，历史实现可在 git 历史（≤ `4c1465d`）中找回。

---

## 14. 工程保障

| 设施 | 内容 |
|---|---|
| 单元测试 `make test` | 纯 `swiftc`：`Tests/TestHarness.swift` + 9 个套件（FileNode / FileTreeLoader / TreeNavigation / AppStores / Iteration2 / DocumentLoader / BookmarkStore / MarkdownRenderer / Wikilink），链接 13 个无 UI 依赖的源文件，151 项断言。覆盖：编码识别、路径与类型判定、目录枚举/过滤/排序、树扁平化与选择步进、README 优先选中、侧栏名字过滤、阅读位置存取、最近文件去重/上限、模糊匹配排序、frontmatter 解析、快速打开索引、偏好钳制/序列化/CSS、书签往返、mermaid 块识别、HTML payload 转义与页面模板契约、双链解析/代码块跳过/编码与索引重建 |
| 资产一致性 `make icon-check` | 重新生成 AppIcon，与仓库比对文件集、像素尺寸与 `Contents.json`（不比 PNG 字节，避免跨 macOS 版本抖动；本地字节级验证用 `make icon && git diff`） |
| CI `.github/workflows/ci.yml` | GitHub Actions（macOS runner，只读权限，push / PR / 手动触发）：`make build` → `make test` → `make icon-check` |
| 打包目标 `make dmg` | ad-hoc 签名的本地备份 / 内测分发包 |

---

## 15. 修改指南

- **新增渲染能力**：优先改 `MarkdownRenderer` 模板里的页面 JS；大体积库走"文档级条件注入"模式（参考 mermaid），不要内联进每个页面。
- **动 WebView 网络配置**：`WKContentRuleList` 必须保持阻断 http(s) 子资源——「完全离线」是产品承诺，外链只能经导航代理交给系统浏览器。
- **新增文件类型**：同步修改 `FileNode.isMarkdownPath`、`Info.plist` 的 UTType 声明、`FileTreeLoader` 的过滤逻辑。
- **动 `WebViewHost.updateNSView`**：保留 `(url, refresh)` 去重与 generation 校验，否则会出现滚动位置重置 / 快速切换串台。
- **动文件树**：任何新状态都要考虑 FSEvents 全量重枚举后的恢复（同 URL 节点复用、展开集合、选中项）。
- **动目录持久化**：目录访问统一经 `BookmarkStore` 解析（安全作用域调用在非沙盒下为 no-op），保持书签键与迁移逻辑稳定。
- **新增导航入口**：菜单/快捷键/链接/拖放都必须走 `AppState.select` / `openFile` / `navigate`——绕过它们会丢历史与最近文件。
- **动页面 origin**：相对资源依赖 `madres://` 与 `LocalFileSchemeHandler` 的目录白名单；不要把 base 改回 `file://`，否则图片与同目录链接全部失效。
- **动"当前根内"判断**：一律先 `standardizedFileURL.resolvingSymlinksInPath()` 再比较（快速打开、链接跳转都依赖它）。
- **新增/修改测试**：在 `Tests/<Module>Tests.swift` 中加套件，并在 `Tests/main.swift` 注册；断言统一走 `TestRunner`。
- **改动品牌图形**：跑 `make icon` 重新生成 AppIcon，再 `make icon-check` 确认无漂移。
- **提交前**：`make ci`（build + test）必须通过。