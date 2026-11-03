# 开源听书 — 鸿蒙应用安全合规审查报告

> **审查日期**: 2026-08-11
> **审查范围**: E:\workspace\read-listen 全部源码
> **Bundle Name**: com.legadoTeam.app
> **平台**: HarmonyOS NEXT API 24
> **审查员**: AI 安全合规审核专家

---

## 审查摘要

| 严重程度 | 数量 | 说明 |
|----------|------|------|
| 🔴 严重 | 0 | 无致命安全问题 |
| 🟡 中等 | 3 | 需修复的安全隐患 |
| 🟢 低 | 3 | 建议优化项 |
| ✅ 通过 | 7 | 合规项 |

**总体评价**: 项目安全合规状况良好。无硬编码真实书源链接、无用户数据上传、无遥测埋点、无第三方 SDK 依赖。主要风险点集中在 `BookSourceManager.fetchUrl` 缺少 URL 协议校验、bridge.html 中 eval 执行用户书源脚本（设计固有风险）、以及根目录临时文件管理。

---

## 一、硬编码 URL/链接审查

### ✅ 通过 — 无硬编码真实书源链接

**搜索方法**: `grep -rn "https\?://" --include="*.ets" entry/src/main/`

**发现**:

| 文件 | URL | 分类 | 结论 |
|------|-----|------|------|
| `HttpHelper.ets:15` | `startsWith('http://')` | URL协议校验 | ✅ 合规（安全检查） |
| `SelfTest.ets` (多处) | `https://test.example.com`, `https://tauri.test`, `https://src1.com` 等 | 测试用URL | ✅ 合规（非真实链接） |
| `Ability.test.ets` (多处) | `https://test.com`, `https://dedup-test.com` 等 | 单元测试URL | ✅ 合规 |
| `Ability.test.ets:1674` | `https://www.yckceo.com/legadotauri/shuyuan/json/id/36` | 测试中模拟扫码结果 | 🟢 低（见下） |

**main 源码中无任何硬编码真实书源 URL**。所有 URL 均出现在测试文件或协议校验代码中。书源 URL 由用户通过网络导入或二维码扫描输入，符合设计。

---

## 二、隐私合规

### ✅ 通过 — 无数据上传、无埋点、无遥测

**搜索方法**: `grep -rn "analytics|telemetry|tracking|reportEvent|logEvent|upload|sendData|beacon"`

**结果**: **零匹配**。项目不包含任何：
- 用户行为分析 SDK
- 遥测/埋点代码
- 数据上传逻辑
- 崩溃收集框架（如 Bugly、Sentry）

**PRIVACY.md** 声明：应用不收集、不上传、不共享任何用户个人数据，所有数据存储在本地。代码实现与隐私政策一致。

**网络请求仅发往用户自行导入的第三方书源服务器**，不经过任何中间服务器。

---

## 三、权限审查

### ✅ 通过 — 权限声明合理，无过度申请

**文件**: `entry/src/main/module.json5:37-62`

| 权限 | usedScene.when | 使用场景 | 对应代码 | 结论 |
|------|----------------|----------|----------|------|
| `ohos.permission.INTERNET` | always | 访问用户书源服务器 | `HttpHelper.ets`, `BookSourceManager.ets` | ✅ 合理 |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | always | 后台连续听书 | `module.json5:34` `backgroundModes: ["audioPlayback"]` | ✅ 合理 |
| `ohos.permission.CAMERA` | inuse | 扫码导入书源 | `SourceView.ets:307-325` `scanBarcode.startScanForResult` | ✅ 合理 |

**Camera 权限** 使用 `when: "inuse"`（仅使用时），且通过 `@kit.ScanKit` 调用系统扫码组件，非直接 Camera API，合规。

**backgroundModes** 仅声明 `audioPlayback`，与 TTS 后台播放功能匹配。

---

## 四、网络安全

### 🟡 中等 — BookSourceManager.fetchUrl 缺少 URL 协议校验

**文件**: `entry/src/main/ets/common/BookSourceManager.ets:212-231`

```typescript
private async fetchUrl(url: string): Promise<string> {
    const httpRequest = http.createHttp();
    try {
      const response = await httpRequest.request(url, { ... });  // ← 无协议校验
```

**问题描述**: `importFromUrl()` 接收用户输入的 URL 并调用 `fetchUrl()`，但 `fetchUrl` **没有像 `HttpHelper.httpFetch` 那样校验 URL 协议**（`startsWith('http')`）。对比 `HttpHelper.ets:15` 有此校验。

**风险**: 如果用户输入非 HTTP/HTTPS 协议的 URL（如 `file://`、`data:`），理论上可能触发意外行为。HarmonyOS `http.createHttp()` 通常会拒绝非 HTTP 协议，但不应依赖底层行为。

**修复建议**:
```typescript
private async fetchUrl(url: string): Promise<string> {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      hilog.warn(DOMAIN, TAG, 'fetchUrl blocked: non-http protocol');
      return '';
    }
    // ... existing code
```

### ✅ 通过 — HttpHelper 有完善的协议校验

**文件**: `entry/src/main/ets/common/HttpHelper.ets:15`

```typescript
if (!url.startsWith('http://') && !url.startsWith('https://')) {
    hilog.warn(DOMAIN, TAG, 'httpFetch blocked: non-http protocol, url=%s', url.substring(0, 30));
    return '';
}
```

HttpHelper（WebView bridge 使用的网络层）有 URL 协议白名单校验，正确阻止非 HTTP/HTTPS 请求。

### ✅ 通过 — HTTP 明文请求处理合理

HttpHelper 允许 `http://` 明文请求（`HttpHelper.ets:15`）。这是合理的——许多书源服务器仅支持 HTTP。此为用户书源的固有特性，非应用自身安全问题。

### 🟡 低 — 无证书校验自定义

**文件**: `HttpHelper.ets`, `BookSourceManager.ets`

两处 HTTP 请求均使用 HarmonyOS 默认证书校验，未自定义 `caPath`/`certVerify`。这是合理的默认行为，但意味着依赖系统默认的 CA 信任链。

**建议**: 保持现状即可。如果未来需要支持自签名证书的书源，应通过用户明确确认的方式处理。

---

## 五、WebView 安全

### ✅ 通过 — WebView 沙箱配置安全

**文件**: `entry/src/main/ets/pages/MainPage.ets:69-77`

```typescript
Web({ src: $rawfile('bridge.html'), controller: this.webController })
    .width('1px')
    .height('1px')
    .onUrlLoadIntercept((e) => {
        if (!e) { return false; }
        return this.engine.handleUrl(typeof e.data === 'string' ? e.data : '');
    })
```

**安全措施**:
1. **1x1 像素隐藏 WebView** — 仅用于执行书源 JS，不作为 UI 展示
2. **加载本地资源** — `src: $rawfile('bridge.html')`，不加载外部网页
3. **URL 拦截** — `onUrlLoadIntercept` 拦截所有 URL 加载，仅放行 `bridge://` 协议
4. **无 javaScriptProxy** — 通过 URL 拦截通信，不直接暴露 ArkTS 对象
5. **网络请求代理** — WebView 内 JS 无法直接发起网络请求，必须通过 `bridge://req` → ArkTS `httpFetch` 代理，后者有协议校验

### 🟡 中等 — bridge.html 中使用 eval 执行用户书源脚本

**文件**: `entry/src/main/resources/rawfile/bridge.html:83, 139, 328`

```javascript
// 第83行 — 执行 Tauri 格式书源
(0, eval)(sourceCode);

// 第139行 — 执行 Legado 规则中的 @js: 前缀
result = (function() { return eval(selector.substring(4)); })();

// 第328行 — 解析 @js: 头部
return JSON.parse(eval(headerStr.substring(4)));
```

**问题描述**: bridge.html 使用 `eval()` 执行用户导入的书源 JavaScript 代码。这是书源引擎的核心设计——书源本身就是 JS 代码，需要 eval 执行。

**风险评估**:
- ✅ **风险已通过沙箱隔离**：eval 在 1x1 隐藏 WebView 内执行，无法访问 ArkTS 层、文件系统、用户数据
- ✅ **网络请求被代理**：JS 只能通过 bridge 调用 ArkTS 的 httpFetch（有协议校验）
- ✅ **无 DOM 展示**：WebView 不可见，无 XSS 攻击面
- ⚠️ **残余风险**：恶意书源理论上可在 WebView 内执行任意 JS（如修改 bridge 对象、消耗资源）

**结论**: eval 使用是**设计固有需求**，已通过多层沙箱隔离。此为已知风险接受项，非缺陷。

**建议**:
1. 文档中明确说明"导入的书源脚本在沙箱内执行，但用户应仅导入可信书源"
2. 考虑在导入书源时增加风险提示 UI

### ✅ 通过 — 无 javaScriptProxy 暴露

使用 URL 拦截通信（`bridge://` 协议），而非 `javaScriptProxy` 直接暴露 ArkTS 对象到 WebView。攻击面更小。

---

## 六、存储安全

### ✅ 通过 — 无敏感信息明文存储

**文件**: `entry/src/main/ets/common/Storage.ets`

**存储内容审查**:

| 存储项 | 存储方式 | 内容 | 敏感性 | 结论 |
|--------|----------|------|--------|------|
| 书源配置 | 文件 (`sources.json`) | 书源 URL + JS 代码 | 非敏感（用户导入） | ✅ |
| 书架数据 | preferences (`listenbook`) | 书名、作者、阅读位置 | 非敏感 | ✅ |
| 章节缓存 | 文件 (`cache_chapters.json`) | 章节正文 | 非敏感（来自书源） | ✅ |
| TTS 设置 | preferences | 倍速、语音ID | 非敏感 | ✅ |

**无密码、token、API key 等敏感信息存储**。

### ✅ 通过 — 路径遍历防护

**文件**: `Storage.ets:71, 85`

```typescript
putFile(filename: string, data: string): void {
    if (!this.ctx || filename.includes('..') || filename.includes('/')) return;  // ← 防护
    const path = this.ctx.filesDir + '/' + filename;
```

`putFile` 和 `getFile` 均检查 `..` 和 `/`，阻止路径遍历攻击。

---

## 七、代码注入风险

### ✅ 通过 — ArkTS 源码中无 eval/Function 构造器

**搜索方法**: `grep -rn "eval(|new Function(|dynamicImport" --include="*.ets" entry/src/main/`

**结果**: ArkTS 源码中**零匹配**。

### ✅ 通过（有条件）— bridge.html 中的 eval 为设计需求

见第五节"WebView 安全"中的分析。bridge.html 中的 eval 是执行书源脚本的核心机制，已在沙箱内隔离。

### ✅ 通过 — runJavaScript 调用安全

**文件**: `BookSourceEngine.ets:135-137, 189, 215`

`runJavaScript` 调用使用 `JSON.stringify()` 对参数转义：

```typescript
const safeResult = JSON.stringify(result);
const js = `window._resolveRequest(${id}, ${safeResult});`;
```

参数经过 JSON 序列化，无注入风险。

---

## 八、文件系统安全

### ✅ 通过 — 文件操作有路径遍历防护

**Storage.ets**: `putFile`/`getFile` 检查 `..` 和 `/`（见第六节）。

### 🟡 低 — LocalBookManager 文件路径未校验

**文件**: `entry/src/main/ets/common/LocalBookManager.ets:44-46`

```typescript
private bookFilePath(bookKey: string): string {
    return `${this.filesDir}/local_${bookKey}.json`;
}
```

**问题描述**: `bookKey` 直接拼接到文件路径，未检查是否包含 `..` 或 `/`。

**风险评估**: `bookKey` 由 `importBook` 内部生成（`local_${bookName.replace(/\s+/g, '_')}`），不接受外部直接输入，风险较低。但如果 `bookName` 包含特殊字符（如 `/`），可能导致路径异常。

**修复建议**:
```typescript
private bookFilePath(bookKey: string): string {
    const safeKey = bookKey.replace(/[^a-zA-Z0-9_]/g, '_');
    return `${this.filesDir}/local_${safeKey}.json`;
}
```

### ✅ 通过 — openSync 有 try/finally closeSync

所有文件操作（Storage.ets, LocalBookManager.ets, BookshelfView.ets）均使用 `try/finally` 确保 `closeSync` 被调用，防 fd 泄漏。

---

## 九、根目录文件审查

### ✅ 通过 — 无不该提交的文件

**根目录文件清单**:

| 文件 | Git状态 | 结论 |
|------|---------|------|
| `AGENTS.md` | 已跟踪 | ✅ 项目指令文档 |
| `CLAUDE.md` | 已跟踪 | ✅ 指向 AGENTS.md |
| `README.md` | 已跟踪 | ✅ 项目说明 |
| `PRIVACY.md` | 已跟踪 | ✅ 隐私政策（合规必需） |
| `PROGRESS.md` | 已删除（M0-D1） | 进度改看 `git log`，架构数字见 `docs/architecture/` |
| `build-profile.json5` | 已跟踪 | ✅ DevEco 配置 |
| `oh-package.json5` | 已跟踪 | ✅ 依赖管理 |
| `oh-package-lock.json5` | 已跟踪 | ✅ 锁文件 |
| `hvigorfile.ts` | 已跟踪 | ✅ 构建脚本 |
| `code-linter.json5` | 已跟踪 | ✅ 代码规范 |
| `run-all-tests.ps1` | 已跟踪 | ✅ 测试脚本 |
| `opencode-*.md` (4个) | **未跟踪** | ✅ 临时任务文件，已在 docs/archive/ 归档 |
| `sim_screen.jpeg` | **.gitignore 忽略** | ✅ 截图文件，未提交 |

**.gitignore 配置正确**，覆盖了 `oh_modules/`, `.hvigor/`, `.idea/`, `.codegraph/`, `.omo/`, `test-reports/`, `sim_screen.jpeg`, `*.hap` 等。

### 🟢 低 — opencode-*.md 临时文件存在于根目录

**问题**: 根目录有 4 个 `opencode-*.md` 文件（任务文件），虽然未被 git 跟踪，但存在于工作目录中。

**建议**: 清理根目录的 opencode-*.md 文件，或移动到 `docs/archive/` 目录。这些文件不影响构建和发布，但影响目录整洁度。

---

## 十、第三方依赖安全

### ✅ 通过 — 无运行时第三方依赖

**文件**: `oh-package.json5`

```json5
{
  "dependencies": {},
  "devDependencies": {
    "@ohos/hypium": "1.0.25",
    "@ohos/hamock": "1.0.0"
  }
}
```

- **运行时依赖**: 0 个
- **开发依赖**: 2 个（均为华为官方测试框架）
- **无任何第三方 SDK**: 无广告 SDK、无统计 SDK、无推送 SDK

---

## 十一、文档中的链接审查

### 🟡 低 — 文档中包含真实书源 URL

**文件**: `docs/design/00-系统总览.md:178-180`, `docs/usecases/M01-导入搜索.md:21`

```
docs/design/00-系统总览.md:178:   - 3A小说：`https://www.yckceo.com/legadotauri/shuyuan/json/id/23`
docs/design/00-系统总览.md:179:   - 天悦小说：`https://www.yckceo.com/legadotauri/shuyuan/json/id/36`
docs/design/00-系统总览.md:180:   - 更多：https://www.yckceo.com/legadotauri/shuyuan/index.html
docs/usecases/M01-导入搜索.md:21: | **输入** | URL: `https://www.yckceo.com/legadotauri/shuyuan/json/id/23`（3A小说合集） |
```

**问题描述**: 文档中引用了 `yckceo.com` 作为示例书源地址。

**风险评估**: 这些 URL 仅出现在 `.md` 文档中，**不在编译产物中**，不影响应用运行。但文档中的真实 URL 可能被审核平台视为应用关联特定书源。

**修复建议**: 如果需要上架审核，建议将文档中的真实 URL 替换为 `https://example.com/shuyuan.json` 形式的示例 URL。测试代码中的 `yckceo.com`（`Ability.test.ets:1674`）同理，但测试代码不参与编译产物。

---

## 修复优先级

| 优先级 | 问题 | 文件 | 工作量 |
|--------|------|------|--------|
| P1 | BookSourceManager.fetchUrl 添加 URL 协议校验 | `BookSourceManager.ets:212` | 5分钟 |
| P2 | LocalBookManager.bookFilePath 路径字符过滤 | `LocalBookManager.ets:44` | 5分钟 |
| P3 | 清理根目录 opencode-*.md 临时文件 | 根目录 | 2分钟 |
| P4 | 文档中真实 URL 替换为示例 URL（上架审核时） | `docs/` 下多个文件 | 10分钟 |

---

## 结论

「开源听书」应用安全合规状况**良好**，满足以下关键合规要求：

1. ✅ **无硬编码真实书源链接** — 书源完全由用户输入
2. ✅ **无用户数据上传/埋点/遥测** — 纯本地应用
3. ✅ **权限使用合理** — 3 个权限均有明确使用场景
4. ✅ **WebView 沙箱隔离** — 1x1 隐藏、URL 拦截、网络代理
5. ✅ **无第三方 SDK 依赖** — 仅华为官方测试框架
6. ✅ **文件操作有路径遍历防护** — Storage 层已实现
7. ✅ **隐私政策完备** — PRIVACY.md 与代码实现一致

需修复的主要问题是 `BookSourceManager.fetchUrl` 缺少 URL 协议校验（与 `HttpHelper.httpFetch` 不一致），建议尽快补齐。

---

## 附：2026-11-03 密钥泄漏排查（T8 追加）

- **发现**：`docs/analysis/08-loopback被VPN驱动阻断.md` 的「附录：API Key归档」含 **2 处明文凭据**——DeepSeek API Key（`sk-753c****`）与火山引擎 AI Gateway Key（`177db942-****`），均由 commit `ea3d5ff`（2026-08-27）随「API key归档」写入。
- **泄漏面**：该 commit 已是 `origin/master` 祖先，**已推送到远端仓库**，自 `ea3d5ff` 起 132 个 commit 均携带该明文（路径唯一，未扩散到代码）。`entry/src/**` 业务代码零命中、无服务端使用点，故无需发版。
- **处置**：两处已于 2026-11-03 脱敏为 `****` 占位（全仓 `sk-[a-zA-Z0-9]{16,}` 现为 0）。**脱敏不回收凭证，两枚 key 必须轮换作废**（P0，待 Owner 执行）。
- **P2 遗留**：`build-profile.json5` 签名口令（DevEco 加密串）+ `decrypt_pwd_v2.js` 解密脚本同仓，建议迁出仓库。
- **详见**：`docs/reports/密钥泄漏排查-2026-11-03.md`（历史取证 / 轮换流程 / pre-commit 防复发规则）。
