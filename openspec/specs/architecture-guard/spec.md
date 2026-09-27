# 架构守卫 Spec（baseline，源自invariants.md+depcruiser现状）

## Purpose

架构守卫：不变量机器门禁（depcruiser/pre-commit）、文档优先、TDD、诚实纪律。


## Requirements

### Requirement: 架构不变量机器守护
系统 SHALL 以机器可执行的门禁守护架构不变量（docs/architecture/invariants.md）。

#### Scenario: UI层不依赖引擎（INV-01）
- **WHEN** pages/下任何非豁免文件import BookSourceEngine/HttpHelper/ContentCache/SourceParser
- **THEN** dependency-cruiser报error，pre-commit拒绝提交

#### Scenario: 无环依赖（INV-02）
- **WHEN** 模块import图出现环
- **THEN** depcruiser报warn

#### Scenario: 存量baseline
- **WHEN** 2026-09-27前已存在的10条INV-01违例
- **THEN** pathNot豁免7文件，收敛后逐个移除豁免；新代码零容忍

### Requirement: 文档优先
系统 SHALL 先改文档再编码（用例→分析→设计→编码→验证→同步）。

#### Scenario: 变更流程
- **WHEN** 新功能/行为变更
- **THEN** OpenSpec change提案（propose）→任务拆解→实施（apply）→验证（validate）→归档（archive）同步主spec

### Requirement: 测试先行
系统 SHALL TDD：先写测试复现（RED）→改代码修复（GREEN）→回归。

#### Scenario: bug修复门控
- **WHEN** 修任何bug
- **THEN** 必须先有失败的UT用例证明bug存在，修复后该用例转绿并全量回归

### Requirement: 诚实纪律
所有结论 SHALL 标注验证状态（[已验证]/[推断]/[不确定]）。

#### Scenario: 未知根因
- **WHEN** 根因未查清
- **THEN** 只加日志观察，禁止基于猜测出方案（禁止垃圾补丁）；方案必须通用，绝不针对某一本书/某个源定制
