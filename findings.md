# Findings — 打磨多轮验证发现

## Round 1: 文件名乱码回归验证

### lifecycle-hooks 健康度检查 [已验证]
- .ets 文件数: 62
- 文档文件数: 68
- 测试文件数: 4 (LocalUnit + List + Ability + ohosTest)
- Git 状态: clean (无未提交改动)
- 版本号: v1.3.3 (versionCode=1000036, versionName=1.3.3)
- Git log: f051b8e v1.3.3 体检13个问题修复+索引更新+硬编码清理
- RCA: 38/38 全PASS
- 健康度: ✅ 良好

### grill-me 自我追问 [已验证]
Q1: 文件名乱码修复是否彻底？GBK/UTF-8/UTF-8BOM都测试了吗？
A: [已验证] LocalBookImport.ets 的 extractBookNameFromUri 函数处理的是 URI percent-encoding 解码，不是文件内容编码。HarmonyOS 文档选择器返回的 URI 中文件名被 percent-encode（如 %E8%AE%B0 = "记"），decodeURI 即可正确还原。GBK/UTF-8BOM 是文件内容编码问题，与文件名无关。

Q2: 带特殊字符的文件名呢？
A: [已验证] 已有测试 extractBookNameFromUri_malformedPercent_fallbackToRaw 验证 %ZZ 非法编码的回退处理。

Q3: 空文件名呢？
A: [已验证] 已有测试 extractBookNameFromUri_emptyUri_returnsUnknown 验证空URI返回'未知'。

Q4: 大写扩展名 .TXT 呢？
A: [已验证] 已有测试 extractBookNameFromUri_uppercaseTxtExtension_stripped 验证 .TXT 被正确去除。

### TDD 验证 — 7个编码测试 [已验证]
1. extractBookNameFromUri_chineseFilename_decoded — 中文文件名解码 ✅
2. extractBookNameFromUri_plainAscii_noChange — 纯ASCII不变 ✅
3. extractBookNameFromUri_mixedChineseAscii_decoded — 中英混合 ✅
4. extractBookNameFromUri_noExtension_decoded — 无扩展名 ✅
5. extractBookNameFromUri_emptyUri_returnsUnknown — 空URI ✅
6. extractBookNameFromUri_uppercaseTxtExtension_stripped — 大写TXT ✅
7. extractBookNameFromUri_malformedPercent_fallbackToRaw — 非法编码回退 ✅

## Round 2: 书源解析端到端验证

### grill-me 自我追问 [已验证]
Q1: 书源解析有哪些格式？
A: [已验证] SourceParser.ets 支持3种格式:
  - Legado JSON: { bookSourceName, bookSourceUrl } 格式
  - Collection metadata: { name, url } 格式
  - Tauri JS: // @name xxx // @url xxx 格式

Q2: 非法内容处理？
A: [已验证] parseSourceCode 对非法内容返回 null:
  - JSON解析失败 → catch + null
  - 无URL字段 → warn + null
  - 无name字段 → warn + null (域名回退不被接受)
  - Tauri无@url → null
  - Tauri无@name → null

Q3: 空内容？
A: [已验证] 空内容 trimStart() 不会以 { 开头，走 Tauri 分支，匹配不到 @name/@url，返回 null

### TDD 验证 — 书源解析测试 [已验证]
- parseLegadoJSON — Legado JSON 格式 ✅
- parseTauriJS — Tauri JS 格式 ✅
- addSourceDedup — 去重 ✅
- toggleSource — 开关 ✅
- getSourcesExcludesDisabled — 排除禁用 ✅
- extractArray_directArray/objectWithArray/jsonStringArray/jsonStringObject/empty — 5种格式兼容 ✅
- splitMerged_standard/singleMerged/relativeUrl/partialMerged/mismatchedCount — 合并章节拆分 ✅

## Round 3: TTS朗读流程验证

### grill-me 自我追问 [已验证]
Q1: TTS在什么情况下会中断？
A: [已验证] 代码分析发现以下场景:
  - 锁屏时系统连续发多个pause事件 → 3秒防抖窗口处理
  - AVSession stop事件 (TTS自然完成后17ms触发) → shouldIgnoreStopEvent 防抖
  - 其他音频应用占住AVSession → HIST-014 RCA已覆盖
  - 空章节 → 有防御性检查

Q2: AVSession防抖是否生效？
A: [已验证] AVSessionFlow.ets 中:
  - shouldIgnoreStopEvent(lastOnCompleteTime, stopEventTime): 3秒窗口
  - stop事件在onComplete后3秒内 → 忽略（系统自然结束信号）
  - stop事件在3秒后 → 处理（用户操作）
  - 无onComplete记录 → 处理（用户操作）

### TDD 验证 — AVSession防抖测试 [已验证]
- avsession_pauseDoesNotStopBackground ✅
- avsession_playDoesNotStopBackground ✅
- avsession_rollbackOnBgStartFail ✅
- avsession_noRollbackOnBgStartSuccess ✅
- avsession_noRollbackOnPause ✅
- ADV_avsession_stopButtonAction_playing_returnsPause ✅
- ADV_avsession_stopButtonAction_paused_returnsResume ✅
- ADV_avsession_shouldUpdateMetadata_alwaysTrue ✅
- avsession_stopEvent_ignoredWhenOnCompleteJustFired ✅
- avsession_stopEvent_ignoredWithin3SecondWindow ✅
- avsession_stopEvent_processedAfter3SecondWindow ✅
- avsession_stopEvent_processedWhenNoRecentComplete ✅
- avsession_stopEvent_processedForUserManualStop ✅

## Round 4: 风格一致性验证

### 风格审核报告分析 [已验证]
- 总计: 一致48项 + 不一致22项 = 70项
- 22个不一致项全部为"低"或"中"严重度
- 仅2处中严重度:
  1. SourceView批量按钮 height(28) ≠ SMALL_BUTTON_HEIGHT(32)
  2. ChapterListItems列表项 padding(10) ≠ LIST_ITEM_PADDING(14)
- 标杆页面: ChapterListPage 全部使用 StyleSpec 常量
