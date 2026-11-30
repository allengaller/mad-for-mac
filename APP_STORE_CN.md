# MadReader 上架中国区 App Store · 实操手册

> 本仓库专属的上架流程、命令与注意事项。工程架构见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。
> 最后更新：2026-11-30

## 0. 总览

```mermaid
flowchart LR
    A[注册开发者账号<br/>1-3 天] --> B[主体备案 → APP 备案<br/>1-4 周]
    B --> C[证书 + 描述文件<br/>30 分钟]
    C --> D[make mas → .pkg]
    D --> E[Transporter 上传]
    E --> F[ASC 元数据 + 备案号]
    F --> G[提审<br/>1-3 天]
```

| 项目 | 状态 | 周期 | 费用 |
|---|---|---|---|
| 沙盒改造 / 打包（`make mas`） | ✅ 已就绪 | — | — |
| 开发者账号 | ⬜ 待注册 | 1-3 天 | ¥688/年 |
| ICP 备案（域名 + 服务器） | ⬜ 待办理 | **1-4 周** | ≈¥300/年 |
| 证书 / 签名 / 打包 | 依赖账号 | 半天 | — |
| 审核 | ⬜ | 1-3 天 | — |

备案是长板：**先启动备案**，其余事项与之并行。

## 1. 注册 Apple Developer Program（1-3 天）

1. https://developer.apple.com/programs → 注册
2. **个人账号**（推荐，最快）：身份证实名 + 人脸识别；**公司账号**需 D-U-N-S 编号（免费申请，1-2 周）+ 对公打款验证
3. 年费 ¥688，支持支付宝 / 微信

## 2. ICP 备案（关键路径，1-4 周）

自 2023 年起，在中国大陆上架的 App 必须在 App Store Connect 填写备案号。

1. **准备**：身份证、一个域名、一台国内服务器 / 虚拟主机（阿里云 / 腾讯云，约 ¥300/年）
2. **主体备案**：在云服务商备案平台提交（个人主体即可）
3. **APP 备案**：主体通过后提交 App 信息
   - 名称：MadReader
   - **Bundle ID：`com.madreader.app`（必须完全一致）**
   - 平台生成的公钥 + 签名 MD5（用正式签名的包校验）
4. 管局审核 1-4 周
5. 备注：MadReader 完全离线（渲染器阻断 http(s) 子资源），可主张豁免，但实操中新 App 基本都要求备案号，建议直接办理；备案域名同时用于托管隐私政策页面（见第 5 节）

## 3. 证书与描述文件（30 分钟）

在 https://developer.apple.com/account → Certificates：

1. 创建 **Apple Distribution** 证书（Mac）→ 下载 `.cer` → 双击导入钥匙串
2. 创建 **3rd Party Mac Developer Installer** 证书 → 同上
3. Identifiers：确认 / 新建 `com.madreader.app`
4. Profiles → 新建 **Mac App Store** profile（绑定 App ID + Distribution 证书）→ 下载存为仓库根目录 `MadReader.provisionprofile`

> 查看证书全名：`security find-identity -v -p codesigning`

## 4. 打包与上传

```bash
make mas \
  DIST_SIGN="Apple Distribution: 你的名字 (TEAMID)" \
  INST_SIGN="3rd Party Mac Developer Installer: 你的名字 (TEAMID)"
# 产物：build/MadReader-mas.pkg
```

上传：App Store Connect 下载 **Transporter** → 拖入 `.pkg` → 交付（命令行可用 `iTMSTransporter`）。

> MAS 上传的是**已签名 .pkg**，不需要公证（notarization 只用于 Developer ID 直发）。

## 5. App Store Connect 元数据（1 小时）

1. https://appstoreconnect.apple.com → 我的 App → 新建
   - 名称：MadReader（中国区抢注严重，**尽早占名**）；Bundle ID `com.madreader.app`；SKU `madreader`；语言：简体中文
2. 必填项
   - 截图 ≥1 张 1280×800 或 1440×900（建议：阅读页（含左侧文章目录）、查找条、欢迎页、拖放）
   - 描述 / 关键词 / 分类=效率 / 年龄分级 4+
   - **隐私政策 URL**（放备案域名；本 App 不收集任何数据）
   - App 隐私标签：**不收集数据**
   - 出口合规：`Info.plist` 已含 `ITSAppUsesNonExemptEncryption=false`，自动跳过
   - 价格：免费；发布范围 ≥ 中国大陆
3. 中国区专属：**ICP 备案号**（格式如 `京ICP备XXXXXXXX号-X`）

## 6. 提审与审核

提交后一般 1-3 天（春节等长假变慢）。提审前用**正式证书签名的包**过一遍自查：

- [ ] 沙盒下完整流程：⌘O 开目录 → 阅读 → ↑↓ 切换 → ⌘F 查找 → 大纲 → ⌘R → 重启恢复目录 → 最近打开
- [ ] 沙盒下 FSEvents 自动刷新（`touch` 一个文件验证）
- [ ] 拖拽文件夹到 Dock 图标 / 欢迎页拖放
- [ ] 截图与实际功能一致；无空占位功能
- [ ] App 名称与备案名称一致

## 7. 直发渠道：Developer ID 签名与公证（可选）

不走 App Store、从官网 / 网盘直接分发时，`make dmg` 的 ad-hoc 签名只够本机与内测——其他 Mac 首次打开会被 Gatekeeper 拦截。正式直发需要 Developer ID 证书 + 公证。

一次性准备：

1. https://developer.apple.com/account → Certificates 创建 **Developer ID Application** 证书并导入钥匙串
2. 在 appleid.apple.com 生成 App 专用密码后，把公证凭据存入钥匙串：

```bash
xcrun notarytool store-credentials madreader-notary \
  --apple-id "你的 Apple ID" --team-id "TEAMID" --password "App 专用密码"
```

打包与公证（App 与 dmg 均签名、公证并 staple）：

```bash
make notarize DEVID_SIGN="Developer ID Application: 你的名字 (TEAMID)"
# 产物：build/MadReader.dmg
```

> 公证要求 hardened runtime（`make notarize` 已带 `--options runtime`）；`notarytool --wait` 会自动轮询结果（通常几分钟）。

CI 侧 `.github/workflows/release.yml` 会在推送 `v*` tag 时构建并挂出 dmg——当前为 ad-hoc 版本，用于内部发行；对外发布前在本地跑 `make notarize`，或为 CI 配置证书 Secrets。

---

## 附：本仓库沙盒改造记录（已完成）

**原则**：同一二进制兼容两种形态——沙盒与否由签名时的 entitlements 决定，编译产物不变。

1. `MadReader.entitlements`：`app-sandbox`、`files.user-selected.read-only`、`files.bookmarks.app-scope`
2. `BookmarkStore`：路径字符串 → security-scoped bookmark Data（`MR.lastFolderBM` / `MR.recentBM`），首次启动自动迁移旧键，失效条目自动丢弃
3. `AppState`：打开目录持有 `startAccessingSecurityScopedResource()`，切换 / 关闭释放；非沙盒下为 no-op
4. `Info.plist`：声明 `public.folder`（沙盒下经 Launch Services 打开文件夹才被授权）+ `ITSAppUsesNonExemptEncryption=false`
5. `Makefile`：新增 `make mas`（缺 profile 时明确报错）

**沙盒下已知体验差异**

- 从旧版本升级（App Store 版）会丢一次"恢复目录"，需重新选择 —— 预期行为
- "最近打开"只保留能重新获得访问权的条目

### 本地沙盒冒烟（无需正式证书）

```bash
cp -R build/MadReader.app build/MadReader-sbx.app
codesign -f -s - --entitlements MadReader.entitlements build/MadReader-sbx.app
open build/MadReader-sbx.app
# 容器创建 = 沙盒已激活
ls -d ~/Library/Containers/com.madreader.app
```

实测结论（2026-09-14 通过）：容器创建成功；`open -a build/MadReader-sbx.app <目录>` 后目录树正常加载、书签写入容器 defaults；窗口 / 渲染 / 无崩溃。收尾：退出实例并 `rm -rf build/MadReader-sbx.app`（容器目录受保护删不掉，无害残留可忽略）。

> ad-hoc 签名的 app-scope 书签与正式签名不互通 —— 正式包首次仍需 ⌘O 重选一次目录（预期）。