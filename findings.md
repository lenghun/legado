# 体检发现的问题清单

> 日期: 2026-08-21
> 版本: v1.3.3 (versionCode 1000036)
> 体检范围: 端到端研发流程全面体检

---

## Phase 1: 会话开始钩子发现

### 健康度报告
- 代码文件 (.ets): 59
- 测试文件 (*test*.ets): 8
- 文档文件 (.md in docs/): 64
- 版本号: app.json5=v1.3.3, SettingsView='1.3.3' → ✅ 一致
- Git状态: ✅ clean (无未提交改动)
- RCA报告: 存在，覆盖BUG-001~012 + HIST-001~026，共38项全PASS

### Phase 1结论: ✅ 无新问题

---

## Phase 3: 文档优先门控检查发现

### 孤岛文档: 16个 (不在docs/README.md索引中)

**设计文档 (3个):**
- ❌ docs/design/18-统一日志框架.md
- ❌ docs/design/19-设计审计清单.md
- ❌ docs/design/DESIGN.md

**分析文档 (1个):**
- ❌ docs/analysis/06-TTS锁屏问题架构分析.md

**流程文档 (2个):**
- ❌ docs/workflow/12-SkillHub技能与代码审核流程.md
- ❌ docs/workflow/13-自动化检查与验证流程.md

**报告 (6个):**
- ❌ docs/reports/v1.3.2-RCA回溯报告.md (注:文件名是v1.3.2但内容是v1.3.3)
- ❌ docs/reports/v1.3.2-用例验证报告.md
- ❌ docs/reports/v1.3.3-风格审核报告.md
- ❌ docs/reports/上架修复清单.md
- ❌ docs/reports/代码与设计文档对应关系审核报告.md
- ❌ docs/reports/架构师审核报告-上架合规.md

**归档 (4个, 可豁免):**
- ⚠️ docs/archive/opencode-audio-focus.md
- ⚠️ docs/archive/opencode-setchapter-task.md
- ⚠️ docs/archive/opencode-ssot-task.md
- ⚠️ docs/archive/opencode-tasks.md

---

## Phase 4: 编译验证发现

### 编译结果: ✅ BUILD SUCCESS
- 编译时间: 8.6s
- 产物: entry-default-signed.hap (871KB)
- Deprecation警告: 无
- 编译日志: test-reports/build_hap_20260821_022920.log

### Phase 4结论: ✅ 无新问题

---

## Phase 5: 全量测试发现

### 测试结果: ✅ 741/741 PASS (100%)
- Total: 741, Pass: 741, Fail: 0, Error: 0, Ignore: 0
- 测试时间: 14.5s
- 比预期716+多了25个用例 (741 > 716)

### Phase 5结论: ✅ 无新问题

---

## Phase 6: RCA回溯发现

### RCA结果: ✅ 38/38 PASS
- BUG-001~012: 全PASS
- HIST-001~026: 全PASS
- 无FAIL项

### Phase 6结论: ✅ 无新问题

---

## Phase 7: 风格审核发现

### 原22项不一致: 仍存在21项 (ChapterListItems padding(10)已修复)
- 中严重度2项中: SourceView height(28)仍存在, ChapterListItems padding(10)已修复

### 🆕 新发现不一致项 (不在原22项列表中)

**硬编码 #ffffff 颜色: 20处**
- BookshelfView.ets: 3处 (L122, L137, L147)
- ChapterListPage.ets: 1处 (L95)
- MainPage.ets: 1处 (L73, TabBar选中态)
- ReaderPage.ets: 8处 (L371, L412, L415, L436, L439, L451, L456)
- SourceView.ets: 7处 (L68, L78, L86, L93, L118, L195, L220)

  问题: 按钮文字颜色统一使用硬编码 #ffffff，应提取为 StyleSpec 常量 TEXT_ON_BUTTON

**硬编码 #ef5350/#64b5f6 颜色: 4处**
- AlertDialogHelper.ets: 3处 (L21注释, L39, L73) — 红色/蓝色按钮文字色硬编码
- ProgressBar.ets: 1处 (L4注释)

  问题: 应提取为 $r('app.color.danger_red') 和 $r('app.color.accent_blue') (SourceView L203已用danger_red，说明资源已存在但未统一使用)

---

## Phase 8: 设备验证发现

### 设备验证结果: ✅ 应用正常启动
- 模拟器: 127.0.0.1:5555 已连接
- App安装: ✅ 成功 (bm dump确认)
- App启动: ✅ aa start成功, 进程运行中 (PID 5624)
- 无crash/fatal日志

### Phase 8结论: ✅ 无新运行时问题

---

## 流程问题（流程有漏洞或不顺畅）

### P1: docs/README.md索引严重滞后
- **严重度: 中**
- **问题**: README索引只覆盖到 design/17, workflow/11, reports/03, analysis/05，但实际文档已扩展到 design/19, workflow/13, analysis/06, reports有9个文件。12个非归档文档未在索引中登记，违反了docs/README.md自身声明的"无孤岛原则"。
- **影响**: 新开发者或AI agent按README索引找文档会遗漏最新设计文档和报告
- **修复建议**: 更新docs/README.md索引，补登所有新文档

### P2: RCA报告文件名与内容版本不一致
- **严重度: 低**
- **问题**: 文件名为 `v1.3.2-RCA回溯报告.md`，但内容标题为 `# v1.3.3 完整RCA回溯报告`，版本1.3.3
- **影响**: 按文件名搜索会找错版本
- **修复建议**: 重命名为 `v1.3.3-RCA回溯报告.md`

---

## 代码问题（BUG、回归风险、技术债）

### C1: 硬编码颜色 #ffffff 未提取为常量 (20处)
- **严重度: 低**
- **问题**: 7个UI文件中20处 `fontColor('#ffffff')` 硬编码，阶段1修复了颜色硬编码但遗漏了白色文字
- **影响**: 如果设计要改按钮文字色，需改20处
- **修复建议**: 在StyleSpec中新增 `TEXT_ON_BUTTON = '#ffffff'` 或用资源引用 `$r('app.color.text_on_button')`

### C2: AlertDialogHelper 颜色硬编码 (3处)
- **严重度: 中**
- **问题**: `#ef5350`(红色)和`#64b5f6`(蓝色)硬编码，SourceView已用`$r('app.color.danger_red')`说明资源存在但未统一
- **影响**: 弹窗按钮颜色与页面按钮颜色可能不一致
- **修复建议**: AlertDialogHelper改用资源引用

### C3: SourceView批量按钮height(28) ≠ StyleSpec.SMALL_BUTTON_HEIGHT(32) (3处)
- **严重度: 中**
- **问题**: SourceView L194/L202/L219 三处 height(28)，应改用 SMALL_BUTTON_HEIGHT(32)
- **影响**: 与其他页面小按钮高度不一致
- **修复建议**: 替换为 StyleSpec.SMALL_BUTTON_HEIGHT

### C4: build-profile.json5 硬编码签名密码
- **严重度: 高(安全)**
- **问题**: build-profile.json5中4处密码以加密形式硬编码(storePassword/keyPassword)，明文存在于版本库
- **影响**: 虽然是加密形式，但密钥管理不规范，泄露风险
- **修复建议**: 使用环境变量或 signingConfigs 引用外部密钥文件

---

## 文档问题（缺失、过时、孤岛）

### D1: 12个非归档文档未在README索引登记 (孤岛文档)
- **严重度: 中**
- **问题**: 见Phase 3详细列表，违反docs/README.md声明的"无孤岛原则"
- **修复建议**: 更新README索引

### D2: docs/README.md中设计文档列表只到17，缺少18-19+DESIGN.md
- **严重度: 低**
- **问题**: design/目录有21个文件但README只索引18个(00-17)，缺18(统一日志框架)、19(设计审计清单)、DESIGN.md(Google DESIGN.md规范)
- **修复建议**: 在README的design/目录树中补登

### D3: docs/README.md中workflow列表只到11，缺少12-13
- **严重度: 低**
- **问题**: workflow/目录有13个文件但README只索引11个，缺12(SkillHub技能与代码审核流程)、13(自动化检查与验证流程)
- **修复建议**: 在README的workflow/目录树中补登

### D4: docs/README.md中reports列表只到03，缺少6个报告
- **严重度: 低**
- **问题**: reports/目录有9个文件但README只索引3个，缺6个版本报告和审核报告
- **修复建议**: 在README的reports/目录树中补登

### D5: docs/README.md中analysis列表只到05，缺少06
- **严重度: 低**
- **问题**: analysis/06-TTS锁屏问题架构分析.md未在索引中
- **修复建议**: 在README的analysis/目录树中补登

---

## 测试问题（覆盖率不足、假测试）

### T1: RCA报告中6项"PASS(有保留)"的UT防护受平台限制
- **严重度: 中**
- **问题**: BUG-002(状态栏重叠)、BUG-006(expandSafeArea)、HIST-003(ForEach)、HIST-005(状态栏硬编码)、HIST-010(子组件加载)、HIST-012(setPage)等项UT为硬编码布尔断言，无法真正防住回归
- **影响**: 这些BUG的回归只能靠设备验证发现，UT形同虚设
- **修复建议**: 探索ArkTS UT新方案，或加强设备验证频率

### T2: 测试用例数从716增至741但文档未更新
- **严重度: 低**
- **问题**: docs/design/17-测试体系与对抗式验证.md 提到"551项测试"，但实际已741项
- **修复建议**: 更新设计文档中的测试数量
