# 开发工作流

## 核心原则

```
模拟器闭环，真机只做最终验收
TDD 测试先行，红→绿→重构
脚本验证，不靠 AI 判断
```

**禁止：**

- ❌ 每次改动都用真机验证（太慢）
- ❌ UT 全绿就声称商用就绪（UT 不覆盖 UI 渲染/TTS 播放/锁屏）
- ❌ 跳过模拟器验证直接真机
- ❌ 先写实现再补测试（必须测试先行）
- ❌ 用 AI 判断代替脚本验证（编译/UT/模拟器等可脚本化的检查必须用脚本，见阶段 7）

**真机验收条件（全部满足才上真机）：**

1. ohosTest 全绿
2. 模拟器全流程通过（导入→搜索→阅读→TTS→翻页→锁屏→通知栏，每步须有 hilog/布局 dump 证据，见阶段 5.2）
3. Oracle 审查 PASS
4. AI Slop 检查通过
5. 无已知 bug 待修

---

## 阶段 1：需求分析

**交付物：需求清单（明确、可验证）**

```
用户需求
  ↓
拆解为可验证的子需求（每个子需求有明确的"完成"判定标准）
  ↓
查 docs/05-module-features-matrix.md（业界方案调研）；若涉及架构变更，查 docs/02-architecture-constraints.md
  ↓
codegraph_explore("相关函数名")（查 blast radius + 测试覆盖）
  ↓
输出：需求清单 + 每条需求的验证方式
```

**交付边界：**

- 需求清单必须包含每条需求的"如何验证完成"
- 不明确的需求必须追问到可验证
- 不产出代码

---

## 阶段 2：方案设计

**交付物：设计文档（架构 + 接口 + 测试策略）**

```
需求清单
  ↓
设计纯函数接口（输入→输出，无副作用）
  ↓
设计 Manager 接口（单例，依赖明确）
  ↓
设计 UI 组件接口（@State + @Prop，委托 Manager）
  ↓
设计测试策略（每个接口至少 1 个测试用例）
  ↓
用户确认
```

**交付边界：**

- 纯函数提取方案（哪些 private 逻辑提取为纯函数）
- 接口定义（函数签名，不写实现）
- 测试策略（测什么、怎么测、用什么常量）
- 不产出实现代码

---

## 阶段 3：编码（TDD 强制）

**交付物：实现代码 + 测试代码（测试先行）**

### TDD 流程（每个功能点必须遵循）

```
RED:   先写测试 → it('should xxx', ...) → 编译 → 看红（测试失败）
GREEN: 写最小实现 → 让测试通过 → 看绿
REFACTOR: 重构 → 测试保持绿色
```

**具体步骤：**

```
1. codegraph_explore("要改的函数")（确认当前实现 + 影响范围）
   ↓
2. RED: 在 Ability.test.ets 写测试
   - 测试必须调用实际代码（不能重新实现逻辑）
   - 测试常量必须用运行时真实值
   - 编译 ohosTest → 看到测试失败（RED）
   ↓
3. GREEN: 在 common/ 写最小实现
   - 纯函数提取到独立文件（private 逻辑要测 → 提取）
   - 业务逻辑在 Manager（不依赖 ArkUI）
   - UI 在 pages/（薄，委托给 common/）
   - hilog 覆盖关键路径
   - 编译 → 运行测试 → 看绿（GREEN）
   ↓
4. REFACTOR: 重构（可选）
   - 测试必须保持绿色
   - 不改变行为，只改善结构
```

**TDD 禁止：**

- ❌ 先写实现再补测试
- ❌ 写了测试但不先看红
- ❌ 测试不调用实际代码（重新实现逻辑）
- ❌ 测试常量编造（不用运行时真实值）
- ❌ 删除失败测试来"通过"

**TDD 豁免（不需要先写测试）：**

- 纯 UI 布局改动（颜色、间距、字体大小）
- 注释修改
- 配置文件修改（build-profile.json5 等）
- 资源文件修改（图标、字符串）

---

## 阶段 4：编译

**交付物：BUILD SUCCESSFUL（两个 hap）**

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"

# main hap
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon

# ohosTest hap
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon
```

**交付边界：**

- 两个 hap 都必须 BUILD SUCCESSFUL
- 0 个 ArkTS 编译错误（warning 可接受如果是 pre-existing）
- 不接受"应该能编译"——必须实际运行看到 BUILD SUCCESSFUL

---

## 阶段 5：测试（模拟器闭环）

**交付物：测试报告（UT 全绿 + 模拟器验证通过）**

### 5.1 自动化测试

```powershell
.\run-tests.ps1
```

**通过条件：** 退出码 0 + `OHOS_REPORT_CODE: 0` + 0 Failure + 0 Error

### 5.2 模拟器验证（hilog + UI 自动化）

```
1. 安装 hap → 启动 app → hilog 确认全子系统 init
2. 导入书源合集 → hilog 确认 Imported N from collection
3. 搜索 → hilog 确认 execute OK + resultLen > 0
4. 打开阅读器 → 布局 dump 确认页面填满
5. 点听书 → hilog 确认 TTS onComplete 双触发 + 推进
6. 锁屏 → hilog 确认 TTS 继续 + Background running
7. 解锁 → 布局 dump 确认无异常
```

### 5.3 设备端自测

```
设置页 → 自测 → 运行（SelfTest 61项）
```

**交付边界：**

- UT 必须全绿（脚本判定，不靠 AI 判断）
- 模拟器验证必须有 hilog/布局 dump 证据
- 测试报告必须附带（模板见 docs/07-test-constraints.md）

### 功能验证矩阵

| 改动类型             | 编译  | ohosTest | 模拟器 | 完成条件                   |
| ---------------- | --- | -------- | --- | ---------------------- |
| 纯函数              | ✅   | ✅        | ❌   | 编译 + UT 全绿             |
| TTS 时序           | ✅   | ✅        | ✅   | hilog 确认 onComplete 间隔 |
| AVSession/锁屏     | ✅   | ✅        | ✅   | 锁屏继续播放 + 后台 running    |
| UI 布局            | ✅   | ✅        | ✅   | 布局 dump 确认填满           |
| 书源导入/搜索          | ✅   | ✅        | ✅   | 实际导入 + 搜索返回结果          |
| Storage/Cache IO | ✅   | ✅        | ✅   | flush → reload → 数据完整  |
| 资源文件             | ✅   | ❌        | ✅   | 设备上看到新图标/文字            |

---

## 阶段 6：多轮迭代

**交付物：无问题的迭代结果**

```
迭代 1: RED→GREEN→REFACTOR → UT + 模拟器 → 发现问题 → 修复
迭代 2: 修复 → UT + 模拟器 → 发现问题 → 修复
...
迭代 N: UT 全绿 + 模拟器全流程通过 + Oracle PASS + Slop 通过 → 商用就绪
```

**迭代结束条件（全部满足）：**

1. ohosTest 全绿
2. 模拟器全流程无异常
3. Oracle 审查 PASS
4. AI Slop 检查通过
5. 无已知 bug
6. 测试报告附带

---

## 阶段 7：门禁（提交前必须全部通过）

**交付物：可提交的代码（通过全部门禁）**

```
┌─ 编译通过（main + ohosTest BUILD SUCCESSFUL）
├─ ohosTest 全绿（run-tests.ps1 退出码 0）
├─ TDD 遵守（每个功能点有 RED→GREEN 证据）
├─ 模拟器验证（hilog + 布局 dump，按功能验证矩阵）
├─ AI Slop 检查（9类，3+文件改动时执行）
├─ Oracle 审查（大改动后，目标验证 + 代码质量）
└─ 测试报告（每次完成任务必须附带）
```

**可脚本化的门禁由脚本判定（不靠 AI 判断）；审查类门禁靠证据，不靠主观断言：**

- 编译 → hvigorw 退出码（脚本）
- UT → run-tests.ps1 退出码 + OHOS_REPORT_CODE（脚本）
- 模拟器 → hilog grep + 布局 dump JSON 解析（脚本）
- TDD 遵守 → RED→GREEN 证据（审查）
- AI Slop / Oracle → 审查结论（审查）
- 测试报告 → 每次完成任务必须附带（交付物，非判定）

---

## 阶段 8：真机验收（仅一次，商用前）

**交付物：真机验收报告**

**条件：模拟器闭环全部通过后，才上真机做最终验收。**

真机验证项（模拟器无法覆盖的）：

- TTS 声音效果（聆小珊女声）
- 锁屏通知栏控制按钮显示
- 蓝牙耳机控制
- 真实网络延迟下的搜索性能
- 长时间后台播放稳定性

---

## 阶段 9：运维（发布后）

**交付物：版本记录 + 已知问题清单**

- 版本号记录在 `AppScope/app.json5` 的 `versionCode`/`versionName`
- 已知问题记录在 `PROGRESS.md` 的"已知限制"节
- 用户反馈的 bug 记录在 `docs/04-mistake-notebook.md`
