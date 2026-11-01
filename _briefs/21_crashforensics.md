# 21号 崩溃取证三件套：内存分布 + 信号监听 + 死前留证

## 背景
2026-11-01 13:37 听书被突然中断。日志实锤：13:37:23 读 chunk6/7 正常 → 13:37:31 `EntryAbility.onCreate`（冷启动）。中间 8 秒空窗 = **进程被系统杀掉**（SIGKILL 时 onDestroy 未执行——日志中无 onDestroy 记录），App 侧零错误零异常，无法定凶。

## 调研结论（[已验证] SDK d.ts 实读）
- 现有内存心跳：AVSessionManager.startHeartbeat → startMemMonitor（15s），只记 rss/pss/vss 三个总量（hidebug.getAppNativeMemInfo）
- EntryAbility：无任何 error/memory 监听；onDestroy 有 logCritical+flushNow 但 SIGKILL 不走
- hidebug 可用 API：getAppNativeMemInfo（7 字段分布）、getAppVMMemoryInfo（JS 堆 3 字段）、getAppMemoryLimit（系统配额 4 字段）、getCpuUsage、getSystemMemInfo
- errorManager：on('error') JS 未捕获异常 / on('loopObserver', timeout) 主线程卡死 / on('freeze') 应用冻结 / on('unhandledRejection')
- AbilityStage.onMemoryLevel(level)：系统内存分级回调（LOW=0/CRITICAL=2 等），项目无 AbilityStage（module.json5 无 srcEntry abilityStage）
- 被杀后的事后取证（faultlogger /data/log/faultlog）应用侧读不了，属系统侧，需 hdc（写入手册不进代码）

## 改动方案（TDD，全部复用现有机制，不造新轮子）

### A. 内存分布心跳升级（AVSessionManager.logMemoryWatermark）
每跳在原 rss/pss/vss 一行外追加：
1. `[memDetail] native: pss/vss/rss/sharedDirty/privateDirty/sharedClean/privateClean`（getAppNativeMemInfo 全 7 字段，一次调用顺手取）
2. `[memVM] jsHeap: total/used/allArray`（getAppVMMemoryInfo，try-catch 包裹，失败不致命）
3. `[memLimit] rssLimit/vssLimit/vmHeapLimit/vmTotalHeap`（getAppMemoryLimit，**rssLimit 对比当前 rss，超 80% 打 CRITICAL 级日志**——这是低内存被杀的提前预警）
4. `[cpu] app=x% system=y%`（getCpuUsage/getSystemCpuUsage，CPU 尖刺也是被杀前兆）
频率不变（15s），FileLogger.log（普通级），超限的那条用 logCritical。

### B. 崩溃/冻结信号监听（EntryAbility.onCreate 内注册，需 import errorManager）
1. `errorManager.on('error')`：回调里 `FileLogger.logCritical('[crash] jsError name=... msg=... stack前800字')` + `flushNow()` —— JS 层异常死前留证
2. `errorManager.on('unhandledRejection')`：同上，标记 `[crash] unhandledRejection`
3. `errorManager.on('loopObserver', 3000)`：主线程事件循环卡 3 秒 → logCritical `[freeze] loop block 3s`（不 flushNow，防卡死时写盘雪上加霜，普通 flush 即可）
4. `errorManager.on('freeze')`：logCritical `[freeze] app freeze reason=...` + flushNow

### C. 系统内存分级预警（新建 AbilityStage）
1. module.json5 增加 `"srcEntry": "./ets/abilitystage/MyAbilityStage.ets"`（在 module 节点）
2. MyAbilityStage.onMemoryLevel(level)：
   - level>=CRITICAL → logCritical `[memLevel] CRITICAL rss=...` + flushNow（系统杀进程前会先分级预警，这是最接近死因的证词）
   - LOW → 普通 log
3. onDestroy 现有 logCritical+flushNow 保留

### D. 手册（docs/ 或技能，不进代码）
事后取证 SOP：`hdc shell` 查 `/data/log/faultlog/`（jserr/cppcrash）、`hilog -x | grep -iE "kill|lowmemory|oom"`、`bm dump`——下次中断后立即抓。

## UT（tests/node，全部纯函数/字符串断言，不依赖设备）
1. UT1：日志行格式——mock NativeMemInfo/VMMemoryInfo/MemoryLimit 输入，断言 `[memDetail]/[memVM]/[memLimit]` 行含全部字段名
2. UT2：rss 超 80% 配额 → 断言输出走 CRITICAL 通道（logCritical 标记存在）
3. UT3：EntryAbility 源码断言——含 `errorManager.on('error'`、`on('unhandledRejection'`、`on('loopObserver'`、`on('freeze'` 四个注册（防复发，同 17/20 号模式）
4. UT4：MyAbilityStage 源码断言——含 `onMemoryLevel` + CRITICAL 分支 logCritical+flushNow
5. UT5：module.json5 断言 srcEntry abilityStage 配置存在

## 边界与纪律
- 所有 hidebug 新 API 调用 try-catch 包裹，失败打一行 failed 不中断心跳
- loopObserver 注册必须在主线程空闲期（onCreate 即注册，官方允许）
- 不改 TTS/朗读链路任何逻辑；不动 14/15/17 号机制
- 遵守中文注释+大白话；版本号升 v2.3.11（+0.01）
