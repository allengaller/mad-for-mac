# MadReader 发布到 App Store（中国区）实操手册

> 本文档沉淀 MadReader 上架中国区 App Store 的完整流程、本仓库专属命令与注意事项。
> 最后更新：2026-09-14

---

## 0. 现状与总览

| 项目 | 状态 |
|---|---|
| 构建 | swiftc 直编（无需 Xcode），bundle id `com.madreader.app` |
| 沙盒 | ✅ 代码已就绪：`MadReader.entitlements` + 安全作用域书签（见下文"沙盒改造"） |
| 打包 | ✅ `make mas`（codesign + provisionprofile + productbuild） |
| 开发者账号 | ⬜ 需注册（¥688/年） |
| ICP 备案 | ⬜ 需办理（周期最长，1-4 周，尽早启动） |

**时间线**：备案是长板（1-4 周），其余合计 2-3 天。先启动备案，再并行做签名上架。

---

## 1. 注册 Apple Developer Program（1-3 天）

1. https://developer.apple.com/programs → 注册
2. **个人账号**（推荐，最快）：身份证实名认证 + 人脸识别
3. **公司账号**：需 D-U-N-S 编号（免费申请，1-2 周）+ 对公打款验证
4. 年费 ¥688，支持支付宝/微信付款

## 2. ICP 备案（中国区关键，1-4 周）

自 2023 年起工信部要求在中国大陆上架的 App 完成 **APP 备案**，App Store Connect 提交时必须填写备案号。

1. **准备材料**：身份证、一个域名、一台国内服务器/虚拟主机（阿里云/腾讯云均可，约 ¥300/年）
2. **主体备案**：在云服务商备案平台提交（个人主体即可）
3. **APP 备案**：主体备案通过后提交 App 信息：
   - App 名称：MadReader
   - **Bundle ID：`com.madreader.app`（必须与此完全一致）**
   - 平台生成的公钥、签名 MD5（备案平台提供校验工具，用正式签名后的包）
4. 管局审核 1-4 周
5. 备注：MadReader 完全离线，理论上可主张豁免联网备案，但 App Store 实操中新 App 基本都要求备案号，建议直接办理。备案域名同时用于托管隐私政策网页（第 5 步需要）

## 3. 证书与描述文件（30 分钟）

在 https://developer.apple.com/account → Certificates：

1. 创建 **Apple Distribution** 证书（Mac）→ 下载 .cer → 双击导入钥匙串
2. 创建 **3rd Party Mac Developer Installer** 证书 → 同上
3. Identifiers：确认/新建 `com.madreader.app`
4. Profiles → 新建 **Mac App Store** 类型 profile（绑定上面的 App ID + Distribution 证书）→ 下载，存为仓库根目录 `MadReader.provisionprofile`（已被 git 忽略则放安全位置）

> 查看钥匙串中证书全名：`security find-identity -v -p codesigning`

## 4. 打包与上传

```bash
# 签名 + 打 MAS 安装包（替换为证书全名，含 TEAMID）
make mas \
  DIST_SIGN="Apple Distribution: 你的名字 (TEAMID)" \
  INST_SIGN="3rd Party Mac Developer Installer: 你的名字 (TEAMID)"
# 产物：build/MadReader-mas.pkg
```

上传：Mac App Store 下载 **Transporter** → 拖入 .pkg → 交付。
（命令行替代：`iTMSTransporter`，无需 GUI。）

> ⚠️ MAS 上传的是**已签名的 .pkg**，**不需要**公证（notarization 是 Developer ID 直发流程才需要的）。

## 5. App Store Connect 元数据（1 小时）

1. https://appstoreconnect.apple.com → 我的 App → 新建
   - 名称：MadReader（中国区名称抢注严重，**尽早占名**）
   - Bundle ID：`com.madreader.app`；SKU：`madreader`；语言：简体中文
2. 必填项：
   - 截图 ≥1 张 1280×800 或 1440×900（建议：阅读页、大纲面板、查找条、欢迎页）
   - 描述 / 关键词 / 分类=效率 / 年龄分级 4+
   - **隐私政策 URL**（放在备案域名上；MadReader 不收集任何数据）
   - App 隐私标签：**不收集数据**
   - 出口合规：Info.plist 已含 `ITSAppUsesNonExemptEncryption=false`，会自动跳过问题
   - 价格：免费；发布范围 ≥ 中国大陆
3. 中国区专属字段：**ICP 备案号**（第 2 步产物，格式如 `京ICP备XXXXXXXX号-X`）

## 6. 提审与审核

- 选构建版本 → 提交审核（一般 1-3 天；春节等长假变慢）
- 常见拒审点（本项目的自查清单）：
  - [ ] 沙盒下完整走一遍：⌘O 开目录 → 看文档 → ↑↓ 切换 → ⌘F 查找 → 大纲 → ⌘R → 重启恢复目录 → 最近打开
  - [ ] 沙盒下 FSEvents 自动刷新正常（touch 一个文件验证）
  - [ ] 拖拽文件夹到 Dock 图标 / 欢迎页拖放
  - [ ] 截图与实际功能一致；无空占位功能
  - [ ] App 名称与备案名称一致

---

## 本仓库沙盒改造记录（已完成）

**原则**：同一二进制兼容沙盒（App Store）与非沙盒（直接分发）双形态 —— 沙盒由签名时的 entitlements 决定，编译产物不变。

1. **`MadReader.entitlements`**（新增）：
   - `com.apple.security.app-sandbox`
   - `com.apple.security.files.user-selected.read-only`（NSOpenPanel/拖放的目录访问）
   - `com.apple.security.files.bookmarks.app-scope`（跨启动记住目录）
2. **`BookmarkStore`**：`MR.lastFolder` / `MR.recentFolders`（路径字符串）→ `MR.lastFolderBM` / `MR.recentBM`（security-scoped bookmark Data）。首次启动自动从旧路径键迁移；不可访问/失效的条目自动丢弃
3. **`AppState`**：持有 `accessedURL`，打开目录时 `startAccessingSecurityScopedResource()`，切换/关闭时 `stop...`；非沙盒环境这些调用是安全的 no-op
4. **`Info.plist`**：
   - `public.folder` 加入 CFBundleDocumentTypes（沙盒下经 Launch Services 打开文件夹才被授予访问权）
   - `ITSAppUsesNonExemptEncryption=false`（出口合规自声明）
5. **`Makefile`**：新增 `make mas` 目标（缺 profile 时给出明确报错）

### 沙盒下已知的体验差异

- 首次从旧版本升级（App Store 版）会丢一次"恢复目录"（旧路径书签无法迁移访问权），需要重新选一次目录 —— 属预期行为
- "最近打开"只保留能重新获得访问权的条目（书签失效自动过滤）

### 本地沙盒冒烟测试（已通过 ✅ 2026-09-14）

不用等正式证书，ad-hoc 签名即可让沙盒生效做本地验证：

```bash
cp -R build/MadReader.app build/MadReader-sbx.app
codesign -f -s - --entitlements MadReader.entitlements build/MadReader-sbx.app
open build/MadReader-sbx.app
# 验证容器创建（= 沙盒已激活）：
ls -d ~/Library/Containers/com.madreader.app
```

实测结论：
- ✅ 沙盒激活（容器 `~/Library/Containers/com.madreader.app` 自动创建；首次启动会把旧 defaults 迁移进容器）
- ✅ 沙盒下经 Launch Services 打开文件夹（`open -a build/MadReader-sbx.app <目录>`，`public.folder` 已声明）→ 目录树正常加载，书签写入容器 defaults
- ✅ 窗口创建、渲染、无崩溃
- ⚠️ 测试后清理：退出 sbx 实例并 `rm -rf build/MadReader-sbx.app`；容器目录受 containermanagerd 保护删不掉，无害残留可忽略
- ⚠️ ad-hoc 签名的 app-scope 书签与正式签名不互通 —— 正式包首次使用仍需 ⌘O 重选一次目录（预期）

正式提审前，用**正式 Distribution 证书签名**的包把 `第 6 节自查清单` 完整过一遍。

---

## 成本与时间线汇总

| 项目 | 周期 | 费用 |
|---|---|---|
| 开发者账号 | 1-3 天 | ¥688/年 |
| 沙盒改造（已完成） | — | — |
| 证书/签名/打包 | 半天 | — |
| ICP 备案（域名+服务器） | **1-4 周** | ≈¥300/年 |
| 审核 | 1-3 天 | — |
