# MadReader — 精简 Mac Markdown 阅读器

## 已归档
旧项目（Susu / mad-reader）已通过 `git mv` 移到 `archive/susu-legacy/`，git 历史完整保留。工作目录现在是空的，全新开始。

## 技术决策（已确认）
- **技术栈**: Swift + SwiftUI（原生，启动最快、内存最低）
- **分发**: 直接分发 `.dmg`（无沙盒，可自由读取用户选择的目录，实现最简单）
- **渲染**: 正文用 `WKWebView` + 优秀 CSS（表格/代码高亮/图片支持最好，速度仍很快）

## 目标
> 给 Mac 的一键打开 Markdown 精简阅读工具：打开一个目录 → 左边树状结构 → 点击即读 → 尽可能快。

## 项目结构
```
mad-reader/
├── archive/susu-legacy/          # 旧项目（已归档，勿动）
├── MadReader/                    # 新项目源码
│   ├── App/
│   │   ├── MadReaderApp.swift          # @main 入口、菜单、窗口
│   │   └── AppState.swift             # 全局状态（当前根目录、当前文件）
│   ├── Models/
│   │   ├── FileNode.swift             # 树节点模型（异步加载）
│   │   └── BookmarkStore.swift        # UserDefaults 持久化上次打开目录
│   ├── Features/
│   │   ├── Sidebar/
│   │   │   ├── SidebarView.swift      # NSOutlineView 风格树（List + DisclosureGroup）
│   │   │   └── FileTreeLoader.swift   # 后台线程遍历目录（lazy + 取消）
│   │   ├── Reader/
│   │   │   ├── ReaderView.swift       # WKWebView 包装（NSViewRepresentable）
│   │   │   ├── MarkdownRenderer.swift # md→HTML、注入 CSS/代码高亮
│   │   │   └── Resources/page.css     # 精排 CSS（含暗色模式）
│   │   └── WelcomeScreen.swift        # 空状态：拖入目录 / 选择目录按钮
│   ├── Resources/
│   │   ├── Assets.xcassets            # AppIcon
│   │   └── highlight.min.js           # 本地代码高亮（可选，离线）
│   └── Info.plist
├── project.yml                    # XcodeGen 配置（若装了 xcodegen）
├── MadReader.xcodeproj            # 由 xcodegen 生成（或直接提供）
├── README.md                      # 新项目说明
├── .gitignore                     # Swift/Xcode 标准 ignore
└── Makefile                       # build / run / dmg 一键命令
```

## 关键设计（围绕"尽可能快"）

1. **启动直达** — App 启动时若 `BookmarkStore` 有上次目录，直接恢复打开（安全域书签可选，因为我们无沙盒，用 path 持久化即可）。否则显示 Welcome 屏拖入/选择目录。
2. **目录树延迟+后台加载** — `FileTreeLoader` 在后台 `DispatchQueue` 遍历目录，只展开根目录第一层；子目录在用户展开时才 lazy 加载，避免一次性扫几千文件卡 UI。支持 `Task` 取消。
3. **仅显示 .md** — 默认只列 `.md/.markdown` 文件与文件夹，过滤掉噪音。
4. **渲染流水线** — 点击文件 → 后台读 md → `MarkdownRenderer` 转 HTML（用 swift-markdown 或 cmark，纯字符串，极快）→ 注入 CSS + 高亮 → `WKWebView.loadHTMLString`。WebView 只做渲染，无网络。
5. **WKWebView 复用** — 单例 WebView，切换文件只重新 loadHTMLString，不重建。
6. **三栏布局** — `NavigationSplitView`：侧边栏（树）/ 详情（WebView）。原生分隔可调。

## 实施步骤

**Step 1 — 脚手架**
- 写 `project.yml`（XcodeGen）；若环境无 xcodegen，则我直接手写最小 `.xcodeproj`/`Package`。先检测工具链。
- `.gitignore`（Swift/Xcode 标准）、`README.md`（新项目说明）、`Makefile`（`build`/`run`/`dmg`）。

**Step 2 — App 骨架 + Welcome 屏**
- `MadReaderApp.swift`：窗口、菜单（File → Open Folder… ⌘O，Recent）。
- `WelcomeScreen.swift`：拖入目录 + 选择按钮 + 最近目录。
- `BookmarkStore.swift`：用 `UserDefaults` 存最近根目录路径与最近文件列表。

**Step 3 — 目录树**
- `FileNode.swift` + `FileTreeLoader.swift`：后台 lazy 遍历，只读 `.md`。
- `SidebarView.swift`：`NavigationSplitView` 侧栏，`List` + `DisclosureGroup`，图标用 SF Symbols（`folder`/`doc.text`）。

**Step 4 — 阅读器渲染**
- `MarkdownRenderer.swift`：MD→HTML（优先 cmark via Swift Package；回退正则简易转换）。
- `page.css`：优质排版（字体、行高、代码块、表格、引用、图片），含 `@media (prefers-color-scheme: dark)`。
- `ReaderView.swift`：`NSViewRepresentable` 包 WKWebView，复用实例，处理 `loadHTMLString` 与滚动位置记忆。

**Step 5 — 打磨**
- 键盘：↑↓ 切换文件、⌘F 页内查找、⌘↑回上级。
- 暗色模式跟随系统。
- AppIcon（可用 SF Symbol 兜底）。
- Makefile `dmg` 目标产出可分发包。

## 不做（保持精简）
- 不做编辑功能（纯阅读器）。
- 不做同步/云/数据库。
- 不做插件系统。
- 第一版不做全库全文搜索（可作为后续）。

## 验证方式
- `make build` 通过编译；`make run` 启动后：选择含若干 `.md` 的目录 → 左侧树正确展开/折叠 → 点击文件右侧秒开渲染 → 重启 App 自动恢复上次目录。

---
开始时我会先检测 Swift 工具链 / xcodegen 是否可用，再据此决定用 XcodeGen 还是直接给工程文件，然后按 Step 1→5 逐步实现。