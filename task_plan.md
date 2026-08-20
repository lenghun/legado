# 端到端研发流程体检计划

> 版本: v1.3.3 (versionCode 1000036)
> 日期: 2026-08-21
> 目标: 用完整流程体系对开源听书App做全面体检，发现新问题

## Goal
用lifecycle-hooks → planning-with-files → 文档优先门控 → 编译 → 测试 → RCA → 风格审核 → 设备验证的完整流程，发现流程漏洞、代码问题、文档问题和测试问题。

## Phases

### Phase 1: 会话开始钩子（lifecycle-hooks） ✅ Status: complete
- [x] 检测项目健康度：代码59/文档64/测试8
- [x] 检查app.json5(v1.3.3)和SettingsView(v1.3.3)版本号一致
- [x] 检查是否有未提交的代码改动 → clean
- [x] 检查RCA报告完整 → 38项全PASS

### Phase 2: 计划持久化（planning-with-files） ✅ Status: complete
- [x] 创建task_plan.md, findings.md, progress.md

### Phase 3: 文档优先门控检查 ✅ Status: complete
- [x] docs/usecases/ 10个文件全覆盖10个功能模块 ✅
- [x] docs/design/ 21个文件，README只索引18个 → 3个孤岛
- [x] docs/analysis/ 6个文件，README只索引5个 → 1个孤岛
- [x] docs/workflow/ 13个文件，README只索引11个 → 2个孤岛
- [x] docs/reports/ 9个文件，README只索引3个 → 6个孤岛
- [x] 孤岛文档总计: 16个(12非归档+4归档)

### Phase 4: 编译验证 ✅ Status: complete
- [x] build.ps1 -Mode hap → BUILD SUCCESS (8.6s)
- [x] 无deprecation警告

### Phase 5: 全量测试 ✅ Status: complete
- [x] run-all-tests.ps1 → 741/741 PASS (100%)
- [x] 无失败用例

### Phase 6: RCA回溯 ✅ Status: complete
- [x] rca-check.py → 38/38 PASS
- [x] 无FAIL项

### Phase 7: 风格审核 ✅ Status: complete
- [x] 原22项不一致: 21项仍存在(1项已修复: ChapterListItems padding)
- [x] 新发现: 20处硬编码#ffffff + 4处#ef5350/#64b5f6
- [x] SourceView height(28)中严重度问题仍存在

### Phase 8: 设备验证 ✅ Status: complete
- [x] 模拟器127.0.0.1:5555已连接
- [x] App安装成功
- [x] App启动成功(PID 5624)
- [x] 无crash/fatal

### Phase 9: 记录发现的新问题 ✅ Status: complete
- [x] 流程问题2个: P1(README索引滞后), P2(RCA文件名不一致)
- [x] 代码问题4个: C1(#ffffff硬编码20处), C2(AlertDialogHelper颜色), C3(SourceView h28), C4(签名密码硬编码)
- [x] 文档问题5个: D1-D5(孤岛文档和索引缺失)
- [x] 测试问题2个: T1(6项PASS有保留), T2(测试数文档过时)

### Phase 10: 归档 🔄 Status: in_progress
- [ ] git commit + push

## Next Step
Phase 10: git add -A && git commit && git push
