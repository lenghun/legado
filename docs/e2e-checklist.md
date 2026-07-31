# 端到端场景模拟 Checklist

> **AI Agent 执行守则**：每个 Phase 结束后，必须 spawn 子 Agent 验证该 Phase 的执行结果。  
> 子 Agent 验证通过才能进入下一 Phase。失败则停止，报告问题。  
> **禁止跳过验证、禁止假装执行、禁止积压到最后统一检查。**

---

## 执行框架

每个端到端用例拆为多个 Phase。每个 Phase 结构：

```
### Phase N: [阶段名]
执行: [具体 hdc 命令]
验证条件: [明确的通过条件]
子Agent验证: spawn task(subagent_type="explore", prompt="读取布局文件 X，检查 Y 是否存在")
通过: 子Agent返回 ✅ → 进入下一 Phase
失败: 子Agent返回 ❌ → 停止，报告失败原因
```

---

## 通用前置条件

```powershell
$hdc = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
# 确认设备连接
& $hdc list targets  # 必须返回设备ID
# 安装最新 HAP
& $hdc install -r "app\entry\build\default\outputs\default\entry-default-signed.hap"
# 强制重启
& $hdc shell "aa force-stop com.legadoTeam.app"
& $hdc shell "aa start -a EntryAbility -b com.legadoTeam.app"
```

---

## E01 首次使用

### Phase 1: 打开App，验证空书架

**执行**: `aa start -a EntryAbility`，等待 5s
**验证条件**: 书架 Tab 激活，显示"暂无书籍"或已有书架内容
**子Agent验证**: 

```
task(subagent_type="explore", prompt="读取设备布局文件，检查是否存在 '书架' 文本。返回 ✅ 或 ❌")
```

### Phase 2: 切到书源Tab，验证书源页

**执行**: 点击书源 Tab 位置
**验证条件**: 显示书源页，有"暂无书源"或已有书源列表
**子Agent验证**: spawn 检查 "书源" 或 "暂无书源" 文本

### Phase 3: 网络导入书源

**执行**: 点击 ⋮ → 网络导入 → 输入 URL → 导入
**验证条件**: 导入成功弹窗显示
**子Agent验证**: spawn 检查 "导入成功" 或书源数量文本

### Phase 4: 搜索小说

**执行**: 回书架 → 输入小说名 → 点搜索
**验证条件**: 搜索结果显示
**子Agent验证**: spawn 检查搜索结果列表非空

### Phase 5: 点击搜索结果 → 阅读页

**执行**: 点击搜索结果
**验证条件**: 进入章节列表 → 自动进入阅读页
**子Agent验证**: spawn 检查阅读页内容文本存在

### Phase 6: 点听书

**执行**: 点击中间显示控件 → 点听书
**验证条件**: 按钮变为"暂停"
**子Agent验证**: spawn 检查布局中存在 "暂停" 文本

---

## E02 日常听书

### Phase 1: 打开书架，验证有书

**执行**: 启动App
**验证条件**: 书架有书，显示"读到: 第X章"
**子Agent验证**: spawn 检查 "读到" 文本

### Phase 2: 打开书 → 阅读页

**执行**: 点击书架第一本书
**验证条件**: 进入阅读页
**子Agent验证**: spawn 检查页码 "N/M" 存在

### Phase 3: 听书 → 暂停 → 恢复

**执行**: 点听书 → 等3s → 点暂停 → 等2s → 点听书
**验证条件**: 听书→暂停→听书→暂停 正确切换
**子Agent验证**: spawn 检查当前按钮文本

### Phase 4: 速度切换不闪

**执行**: 连点速度3次
**验证条件**: 按钮始终为"暂停"，速度文本变化
**子Agent验证**: spawn 检查 "暂停" 仍存在 + 速度文本变化

### Phase 5: 翻页

**执行**: 左滑
**验证条件**: 页码变化，控件隐藏
**子Agent验证**: spawn 检查页码文本与Phase2不同

---

## E03 退出续播 + 位置记忆

### Phase 1: 阅读到特定位置

**执行**: 打开书 → 翻到第2页 → 记录页码
**验证条件**: 页码为 "2/N"
**子Agent验证**: spawn 检查页码文本

### Phase 2: 暂停 → 退出

**执行**: 点暂停 → 点返回 → force-stop
**验证条件**: App 停止
**子Agent验证**: spawn 检查 hilog 无 App 进程

### Phase 3: 重进 → 验证位置恢复

**执行**: 重新启动 → 点击同一本书
**验证条件**: 页码恢复为 Phase 1 记录的值
**子Agent验证**: spawn 检查页码文本 = Phase 1 值

### Phase 4: 点听书 → 验证续播

**执行**: 点听书
**验证条件**: TTS 开始播放，按钮变"暂停"
**子Agent验证**: spawn 检查 "暂停" + hilog 有 onStart

---

## E04 后台播放 + 锁屏控制

### Phase 1: 开始播放

**执行**: 点听书
**验证条件**: 播放中
**子Agent验证**: spawn 检查 "暂停" 按钮

### Phase 2: 切后台

**执行**: 按 Home 键
**验证条件**: 后台继续播放
**子Agent验证**: spawn 检查 hilog 无 onStop

### Phase 3: 回到App

**执行**: 重新打开App
**验证条件**: 播放状态一致
**子Agent验证**: spawn 检查 "暂停" 按钮仍存在

---

## E05 自动连读

### Phase 1: 播放当前章

**执行**: 点听书，等待当前章播完
**验证条件**: TTS 日志有 onComplete
**子Agent验证**: spawn 检查 hilog "onComplete" + "onStart"（下一章）

### Phase 2: 最后一章

**执行**: 跳到最后一章 → 播放
**验证条件**: 播完后显示"本书已读完"
**子Agent验证**: spawn 检查布局中 "本书已读完" 文本

---

## E06 睡眠定时

### Phase 1: 定时循环

**执行**: 点定时按钮 6 次
**验证条件**: 30→60→90→120→本节后→关
**子Agent验证**: spawn 每次检查按钮文本

### Phase 2: 本节后停止

**执行**: 选"本节后" → 等当前章播完
**验证条件**: 停止，显示"本节已播完"
**子Agent验证**: spawn 检查 "本节已播完" + hilog onStop

---

## E07 换源

### Phase 1: 打开换源面板

**执行**: 阅读页 → 点中间 → 点换源
**验证条件**: 换源面板显示
**子Agent验证**: spawn 检查 "换源" 标题

### Phase 2: 自动搜索

**执行**: 等待
**验证条件**: 显示"已找到"或"未找到"
**子Agent验证**: spawn 检查 "已找到" 或 "未找到" 文本

### Phase 3: 切换源

**执行**: 点击已找到的源
**验证条件**: 面板关闭，内容重新加载
**子Agent验证**: spawn 检查回到阅读页 + 页码存在

---

## E08 本地 TXT 导入

### Phase 1: 导入本地

**执行**: 书架 ⋮ → 导入本地 → 选文件
**验证条件**: 弹窗"导入成功，共N章"
**子Agent验证**: spawn 检查 "导入成功" 文本

### Phase 2: 阅读 + TTS

**执行**: 点阅读 → 点听书
**验证条件**: 内容显示 + TTS播放
**子Agent验证**: spawn 检查页码 + "暂停" 按钮

---

## E10 翻页跨章

### Phase 1: 到末页

**执行**: 翻到当前章最后一页
**验证条件**: 页码 "N/N"
**子Agent验证**: spawn 检查页码

### Phase 2: 右滑到下一章

**执行**: 右滑
**验证条件**: 新章节，页码 "1/M"
**子Agent验证**: spawn 检查页码以 "1/" 开头

---

## 验证规则

1. **每个 Phase 必须有子 Agent 验证** — 不可跳过
2. **子 Agent 返回 ❌ 时停止** — 不可继续执行后续 Phase
3. **验证基于证据** — 布局 dump 文本 + hilog 日志，不可凭空判断
4. **失败时报告** — 哪个 Phase、什么验证条件、实际结果
5. **全部通过后才算用例通过** — 不可部分通过

---

## TTS 同步验证（每次修改 TTS 回调/高亮逻辑后必须执行）

### Phase 1: 启动 TTS

**执行**: 打开书 → 点听书
**验证**: hilog 有 `onStart` + 按钮显示"暂停"
**通过条件**: `onStart` 存在 + 布局 dump 包含"暂停"

### Phase 2: 高亮与音频同步

**执行**: 等待 TTS 读完第一段（3-5秒）
**验证**: 

- hilog 中 `onStart` 的 reqId 后缀 `-0`（第一段）
- 第二个 `onStart` 的后缀 `-1`（第二段）
- 两个 `onStart` 之间间隔 > 2 秒（说明等了播放完成）
  **通过条件**: `onStart` 序列是 0,1,2,3... + 间隔 > 2s
  **失败处理**: 如果间隔 < 1s，说明 `onComplete` 延迟没生效

### Phase 3: 自动翻页

**执行**: 等待当前页所有段落读完
**验证**: hilog 有 `handlePageComplete` + `Auto-flip to page N` + 后续 `onStart`
**通过条件**: 翻页后有新的 `onStart`（续读成功）

### Phase 4: 暂停→恢复

**执行**: 点暂停 → 等 2s → 点听书
**验证**: 

- 暂停后按钮变"听书" + hilog 有 `onStop`
- 恢复后按钮变"暂停" + hilog 有新的 `onStart`
  **通过条件**: 按钮正确切换 + `onStart` 存在
