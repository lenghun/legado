# 15_memfix: 内存审计P1+P2收尾（2026-10-26 审计报告拍板修复）

## 背景
子agent全面内存/框架审计（69文件逐类取证）发现 P1×2 + P2×4 可修项。用户总令"继续优化直到全部落地"。P0零泄漏（不动）。修复原则：保持简洁，不加新机制，能用现有结构就用现有结构。

## 改动清单

### A. [P1] LocalBookManager.chapterCache 加 LRU 上限
文件: entry/src/main/ets/common/LocalBookManager.ets
现状: :41 Map声明, :104,:125 set()只增不减（仅删书:144,:225-228清理）; :183-186 导入时整本书一次性灌入。
修法:
1. 导入路径(:183-186)不再把全文灌内存: 导入时只存章节索引元数据, 全文留在本地文件, 首次阅读时才加载进缓存（改为按需读）。
   - 若导入流程必须解析全文才能切章(核实:是txt按章节标记切分?), 则导入切章后**写盘持久化每章**, 内存Map只留当前阅读书的章节。
2. chapterCache 加 LRU 上限: 上限常量=最近读的8本书×全部章(每本书一个整体条目更简单)或总条目上限=200章, 超限淘汰最久未读的书的章节。
   - 设计自选, 以"实现最简、不引入新文件"为准; 淘汰触发点=set()时检查。
3. 换书阅读时, 释放非当前书的缓存条目(一个clearOtherBooks(bookKey)即可, 不用完整LRU)。
- 以上1/3取其一或组合, 2作兜底, 简洁优先, 不要三个全上堆机制。

### B. [P1] AVSessionManager 重连/停用路径补 destroy
文件: entry/src/main/ets/common/AVSessionManager.ets
- :380-382 心跳检测session死→this.session=null前, 先 try{ this.session.destroy(); }catch{} 
- deactivate()(:250-274) 末尾补 try{ this.session.destroy(); }catch{} + this.session=null（对照命令on/off配对已在:260-264, destroy放off之后）
- 注意: destroy后置null, 且重连路径init()会重建; destroy抛错要吞掉(会话可能已死)。

### C. [P2] TTSManager.shutdown() 补清预加载字段
文件: entry/src/main/ets/common/TTSManager.ets (:492-505)
- 对照 clear()(:481-489) 补: nextChunks=[]、nextChunkParaMap=[]、requestId=''
- targetChunk/chunkParaMap 已清(502-503, 前期体检P1已闭环), 不重复加。
- 14号刚改过此文件, 改前先读当前版本, shutdown方法体若已变以现状为准。

### D. [P2] 死字段/死模块清理
- TTSManager.ets:59 recoveryTimerId: 全仓无赋值点, 删字段+getRecoveryTimerId()访问器(若有测试引用一并删用例)。
- SourceRateLimiter.ets:9 inFlightUrls 生产零调用: 整个文件若无其他活代码, 删文件+删import+删SelfTestHelper引用; 若有限流活代码在用, 只删inFlightUrls。grep确认后再动。

## UT（TDD先RED后GREEN）
1. LocalBookManager: 换书→旧书缓存被清; 导入→内存Map不含全文(断言Map大小/条目结构)。
2. AVSessionManager: session死重连路径→旧对象destroy被调(fake session断言); deactivate→destroy被调。
3. TTSManager: shutdown后 nextChunks为空/requestId为''。
4. 全量回归零回退。

## 文档
- docs/design/ 若有缓存/AVSession相关设计文档, 同步改动(README索引核对)。

## 验收自检
1. grep: chapterCache有淘汰逻辑; AVSessionManager destroy≥2处调用点; recoveryTimerId零残留; SourceRateLimiter死代码零残留。
2. node tests全绿。
3. 版本号不动(装机前统一+0.01)。
