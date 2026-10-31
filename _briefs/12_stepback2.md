# 12_stepback2: 回退11号错误补丁 + 删除userNavPending标志位机制（用户拍板 2026-10-25）

## 用户拍板语义（唯一正确语义，覆盖历史一切错误理解）
手动翻页 = 清空当前朗读 → 按新位置（新章/新页）从头读 → 读完自然翻章/翻页续读。
不需要任何特殊标记。历史"上翻跨章停末页"是agent错误理解，非用户拍板。

## 第一步：回退 11 号错误补丁
- 撤掉 TTSManager.ets 里 resumeAfterStepBack 及其在 stepBackToPrevChapter 尾部的调用
- 删除 11 号新增的 7 个续读相关测试用例
- 【保留】11 号里 shutdown() 补清 targetChunk/chunkParaMap 的小修（独立好改动，不连带回退）

## 第二步：根治 — 删除 userNavPending 机制 + 统一通道
### 删除点（全在 ReaderPage.ets）
1. `private userNavPending: boolean = false;` 字段
2. flipLeft() 两处 `this.userNavPending = true;`
3. flipRight() 如有同样赋值一并删
4. handlePageComplete() 开头的 shouldSkipAutoAdvance(this.userNavPending) 分支整段删
5. shouldSkipAutoAdvance 纯函数若已无其他调用方，从其所在模块删除+删其测试
### 统一通道
- flipLeft 跨章（含听书中上翻跨章）：清空朗读（stopOnly 已有）→ 加载上一章 → **定位末页** → flipToPage(末页文本) 从头读（现状已这样，删标记后行为不变，但读完该章自然走 handlePageComplete 的 ②分支自动翻下一章续读——不再被标记拦截）
- stepBack 跨章（退后台重定位）：handleNeedPrevChapter 现状 → stepBackToPrevChapter 设 targetChunk=末段。**改动**：不引入新续读通道，而是让它走与手动翻页同一条路——加载上一章内容后，直接用 flipToPage(上一章末页文本)（flipToPage 自带：换 chunks、targetChunk=0、settle 协议、读 chunk0），替换掉现在"只设 targetChunk 指针"的暗门。这样旧段读完结事件不再与新指针撞车（chunks 已整体换成上一章末页，旧 onComplete 落在 STOPPING 被状态机吸收）
- 注意：flipToPage 会把 isListening 置 true——若用户本来是暂停状态（isListening=false）进来翻页，保持不播：flipToPage 前先判 wasListening，未在听时用 setPage+flipToPage?  不行，flipToPage 就会播。正确做法：flipToPage 保留，但 stepBack 场景只在 isListening=true 时才调 flipToPage；isListening=false 时只更新页内容不播（与手动翻页暂停态行为一致）
## 预期行为（验收标准）
| 场景 | 行为 |
|------|------|
| 手动翻到上一章（在听）| 清空 → 上章末页从头读 → 读完自动翻下一章续读 |
| 手动翻到上一章（暂停）| 清空 → 不播（保持暂停）|
| 退后台/锁屏（在听）| 重定位上章末页 → 续读 → 读完正常翻章 |
| 睡眠定时 | 照旧停止（无关改动不动）|

## 验证要求
1. node tests：删 userNavPending/shouldSkipAutoAdvance 旧用例+11号7用例，新增：手动上翻跨章→读完翻章续读 / 退后台跨章→续读→翻章 / 暂停态翻页→不播。目标全绿（约 506±新删差）
2. grep 自查：userNavPending 0 残留 / shouldSkipAutoAdvance 0 残留（若删）/ resumeAfterStepBack 0 残留
3. 版本号不动（装机前统一 +0.01）
4. 不碰：换源/搜书/缓存等本轮其他改动；git 不操作
