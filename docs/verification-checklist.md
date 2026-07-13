# 子 Agent 校验约束

任何代码修改后，子 Agent 必须完成以下全部步骤才能声明完成。

## 0. 业界方案调研（修改BUG/增加特性前必须执行）

**规则**：任何修改 BUG 或增加特性前，必须先查 `docs/module-features-matrix.md` 确认业界方案。

流程：
1. 查 `module-features-matrix.md` 找到对应模块和特性
2. 如果标注"待调研"或业界方案与当前方案不同，先调研业界最佳实践
3. 调研方式：spawn librarian 子 Agent 搜索业界方案
4. 对比当前方案和业界方案，选择最优实现
5. 在 `module-features-matrix.md` 更新对比结果
6. 然后才开始修改代码

**禁止**：凭猜测实现、跳过调研直接编码、忽略业界已有方案。

**例外**：紧急 BUG 修复（线上崩溃）可先修复再补调研，但必须在修复后补齐调研。

## 1. 编译通过
```powershell
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```
- BUILD SUCCESSFUL 才算通过
- 任何 ArkTS 编译错误必须修复

## 2. SelfTest 全通过
在设备上运行 SelfTest（从设置页触发或 hilog 检查）：
```powershell
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" shell "hilog -x 2>/dev/null | grep 'A09901.*SelfTest' | tail -40"
```
- 0 failed 才算通过
- 新增测试用例必须全部通过

## 3. 受影响模块用例验证
查阅 `docs/test-cases.md`，找到本次修改涉及的模块：
- 该模块所有标记 ✅ SelfTest 的用例必须在 SelfTest 中通过
- 该模块标记 ❌ 需设备 的用例必须在设备上验证

## 4. 设备验证（布局 dump）
```powershell
# 安装
& $hdc install -r "app\entry\build\default\outputs\default\entry-default-signed.hap"
# 重启
& $hdc shell "aa force-stop com.legadoTeam.app"
& $hdc shell "aa start -a EntryAbility -b com.legadoTeam.app"
# 布局检查
& $hdc shell "uitest dumpLayout"
```
- 验证修改的页面布局正确
- 验证未修改的页面无回归

## 5. 回归场景检查
根据修改范围，至少验证以下场景之一：

### TTS 相关修改
- [ ] 播放 → 暂停 → 恢复（续播不从头）
- [ ] 播放中点速度 → 按钮保持暂停 → 声音变速
- [ ] 速度循环 1x→2x→3x→1x 不闪烁

### 布局相关修改
- [ ] MainPage 状态栏不重叠
- [ ] ReaderPage 文字不溢出/不截断
- [ ] 底栏贴屏幕底部

### 数据相关修改
- [ ] 书架增删正常
- [ ] 书源导入/删除正常
- [ ] 位置保存/恢复正常

## 6. 更新覆盖报告
修改 `docs/test-coverage.md`：
- 更新受影响模块的用例状态
- 更新 SelfTest 用例数
- 标注新增的回归测试

## 禁止事项
- ❌ 跳过任何步骤
- ❌ 在未验证的情况下声明"应该没问题"
- ❌ 删除失败测试来"通过"
- ❌ 只验证修改的路径，忽略兄弟路径
