# 开发工作流

## 核心原则：模拟器闭环，真机只做最终验收

```
日常开发 → UT + 模拟器验证 → 多轮迭代到无问题 → 真机验收（仅一次）
```

**禁止：**

- ❌ 每次改动都用真机验证（太慢）
- ❌ UT 全绿就声称商用就绪（UT 不覆盖 UI 渲染/TTS 播放/锁屏）
- ❌ 跳过模拟器验证直接真机

**真机验收条件（全部满足才上真机）：**

1. ohosTest 全绿
2. 模拟器全流程通过（导入→搜索→阅读→TTS→翻页→锁屏→通知栏）
3. Oracle 审查 PASS
4. AI Slop 检查通过
5. 无已知 bug 待修

## 1. 方案设计

```
用户需求
  ↓
查 docs/module-features-matrix.md（业界方案调研）
  ↓
codegraph_explore("相关函数名")（查 blast radius + 测试覆盖）
  ↓
设计方案（纯函数提取 + 接口隔离 + 测试策略）
  ↓
用户确认
```

## 2. 编码

```
codegraph_explore("要改的函数")（确认当前实现 + 影响范围）
  ↓
提取纯函数到 common/（private 逻辑要测 → 提取为纯函数）
  ↓
修改 common/ 业务逻辑（不依赖 ArkUI）
  ↓
修改 pages/ UI（薄，委托给 common/）
  ↓
hilog 覆盖关键路径
```

## 3. 编译

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"

# main hap
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon

# ohosTest hap
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon
```

## 4. 测试（模拟器闭环）

```powershell
# 自动化测试
.\run-tests.ps1

# 手动设备端测试（SelfTest 61项）
# 设置页 → 自测 → 运行
```

**模拟器验证流程（hilog + UI 自动化）：**

```
1. 安装 hap → 启动 app → hilog 确认全子系统 init
2. 导入书源合集 → hilog 确认 Imported N from collection
3. 搜索 → hilog 确认 execute OK + resultLen > 0
4. 打开阅读器 → 布局 dump 确认页面填满
5. 点听书 → hilog 确认 TTS onComplete 双触发 + 推进
6. 锁屏 → hilog 确认 TTS 继续 + Background running
7. 解锁 → 布局 dump 确认无异常
```

## 5. 多轮迭代（直到无法优化）

```
迭代 1: 功能实现 → UT + 模拟器验证 → 发现问题 → 修复
迭代 2: 修复后 → UT + 模拟器验证 → 发现问题 → 修复
...
迭代 N: UT 全绿 + 模拟器全流程通过 + Oracle PASS + Slop 通过 → 商用就绪
```

## 6. 门禁（提交前必须全部通过）

```
┌─ 编译通过（main + ohosTest BUILD SUCCESSFUL）
├─ ohosTest 全绿（run-tests.ps1 退出码 0）
├─ 模拟器验证（hilog + 布局 dump，按改动类型）
├─ AI Slop 检查（9类，3+文件改动时执行）
├─ Oracle 审查（大改动后，目标验证 + 代码质量）
└─ 测试报告（每次完成任务必须附带）
```

## 7. 真机验收（仅一次，商用前）

真机验证项（模拟器无法覆盖的）：

- TTS 声音效果（聆小珊女声）
- 锁屏通知栏控制按钮显示
- 蓝牙耳机控制
- 真实网络延迟下的搜索性能
- 长时间后台播放稳定性
