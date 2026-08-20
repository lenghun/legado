# 打磨计划 — v1.3.3 多轮验证

## Goal
用完整流程体系在已有功能上打磨5轮，确保每个skill都用上，输出打磨效果报告。

## Phases

### Phase 1: 文件名乱码回归验证
- **Status:** in_progress
- **Skills:** lifecycle-hooks, grill-me, planning-with-files, tiered-delegation, TDD, verification
- **Tasks:**
  - [x] lifecycle-hooks: 项目健康度检测（版本号、git状态、文档完整性）
  - [x] grill-me: 追问乱码修复是否彻底
  - [x] planning-with-files: 创建本计划文件
  - [x] TDD: 验证已有7个编码测试用例
  - [ ] tiered-delegation: 拆解模拟器验证任务
  - [ ] verification: 确认每个文件名正确显示

### Phase 2: 书源解析端到端验证
- **Status:** pending
- **Skills:** grill-me, systematic-debugging, TDD, requesting-code-review
- **Tasks:**
  - [ ] grill-me: 追问书源解析格式覆盖
  - [ ] systematic-debugging: 验证3种格式解析
  - [ ] TDD: 验证已有解析测试
  - [ ] requesting-code-review: 审查代码质量

### Phase 3: TTS朗读流程验证
- **Status:** pending
- **Skills:** grill-me, systematic-debugging, verification
- **Tasks:**
  - [ ] grill-me: 追问TTS中断场景
  - [ ] systematic-debugging: 验证AVSession防抖
  - [ ] verification: 确认朗读连续性

### Phase 4: 风格一致性最终验证
- **Status:** pending
- **Skills:** requesting-code-review, verification
- **Tasks:**
  - [ ] requesting-code-review: 审查UI文件风格
  - [ ] verification: 确认22个不一致项状态

### Phase 5: 全流程发布验证
- **Status:** pending
- **Skills:** lifecycle-hooks, session-handoff
- **Tasks:**
  - [ ] lifecycle-hooks: 发布前检查
  - [ ] release.ps1: 一键发布
  - [ ] session-handoff: 保存打磨结果
  - [ ] 输出打磨效果报告

## Next Step
执行Phase 1的模拟器验证部分
