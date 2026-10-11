# 源搜索与聚合 Spec（baseline，源自v2.1.9代码现状）

## Purpose

源搜索与聚合：书架搜书（缓存秒开/聚合/排序/超时可见化）与换源面板（白名单制/严格匹配/单一探测管线/公告过滤）。


## Requirements

### Requirement: 书架搜书
系统 SHALL 提供跨书源搜索，输入关键词后聚合各源结果。

#### Scenario: 关键词缓存秒开
- **WHEN** 用户搜索曾搜过的关键词
- **THEN** 立即显示上次搜索的缓存快照（含章节数），同时后台全量重搜并随结果刷新覆盖

#### Scenario: 缓存容量上限
- **WHEN** 缓存关键词数超过30个
- **THEN** 按LRU淘汰最旧关键词的缓存

#### Scenario: 聚合规则
- **WHEN** 多个源返回同一本书（清洗书名后同名，空作者并入同组）
- **THEN** 合并为一条结果并标注 sourceCount；章节数取已探测的最大值

#### Scenario: 作者字段规范化聚合
- **WHEN** 书源返回的author含不可见字符/换行/作者:前缀/私用区字符（如U+E604图标）
- **THEN** 聚合前normalizeAuthor归一（Unicode空白/控制字符/私用区U+E000-F8FF清理+换行拆段丢弃分类词段+"作者:"前缀剥离），同书名同规范作者合并为一条，sourceCount累加

#### Scenario: 排序规则
- **WHEN** 结果列表渲染
- **THEN** matchType升序 → chapterCount降序(-1沉底) → sourceCount降序，稳定排序

#### Scenario: 无作者条目沉底
- **WHEN** 同一matchType与章节数档位内有无作者（空/全空白author）条目与有作者条目竞争
- **THEN** 有作者条目排在无作者条目之前（无作者沉底只在同级matchType内生效，不跨级改变matchType优先序）

#### Scenario: 探测失败可见
- **WHEN** 某结果探测章节数失败或超时
- **THEN** 该行右侧章节数位置显示灰字"探测失败"，不置顶不沉底不消失；已有章节数的书保留旧数据照常排

#### Scenario: 搜索超时可见
- **WHEN** 部分书源搜索超时
- **THEN** 完成文案显示"搜索完成，N源超时"

#### Scenario: 超时与并发
- **WHEN** 搜索执行
- **THEN** 搜书侧并发50/超时10s；换源侧并发8/超时10s（换源经串行WebView bridge，高并发只会排队超时）

### Requirement: 换源面板
系统 SHALL 为当前阅读的书提供书源切换。

#### Scenario: 缓存秒开
- **WHEN** 用户打开换源面板且有缓存快照
- **THEN** 立即显示缓存条目，后台全量刷新随到随更

#### Scenario: 白名单制（INV-04）
- **WHEN** 全量刷新中某源搜索超时/异常/探测失败
- **THEN** 该源保留原状绝不移除；唯一移除路径=judgeRefreshSearch判miss（有搜索结果但全非严格书名匹配）

#### Scenario: 严格匹配
- **WHEN** 判定搜索结果
- **THEN** 书名trim后全等才算hit；搜书模糊、换源严格（匹配双规）；换源面板点击MISS时行内提示“未找到”

#### Scenario: 当前源保护
- **WHEN** 任何刷新/清理逻辑执行
- **THEN** 当前阅读的源条目永不移除，只高亮不置顶

#### Scenario: 单一探测管线（INV-03）
- **WHEN** 面板打开
- **THEN** 已关联源的探测统一走refreshAllSources（池化+10s超时），禁止为同一职责开启第二条并发管线

#### Scenario: 公告末章过滤
- **WHEN** 源的末章名含上架/公告/订阅/vip/活动/限免/通知/鸣谢关键词
- **THEN** 界面不显示该末章文字，章节数照常保留（纯显示层，数据不动——isNoticeChapter）；书架搜索结果列表同样生效（SearchResultsList）

#### Scenario: 左右布局
- **WHEN** 源列表渲染
- **THEN** 左侧书名+作者，右侧章节数+末章名右对齐；章节数降序、-1沉底
