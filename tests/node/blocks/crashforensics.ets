// 21号崩溃取证三件套UT（_briefs/21_crashforensics.md）
// 全部纯函数/字符串断言，不依赖设备；源码断言沿用17/20号防复发模式。
// MemWatermark用it内require（缺失时该条FAIL不炸全runner，RED可见）。
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';

describe('CrashForensicsTest', () => {
  // UT1: 内存分布心跳行格式——mock hidebug三组输入，断言[memDetail]/[memVM]/[memLimit]行含全部字段名
  it('memWatermark_lines_containAllFields', 0, () => {
    const mod = require('../../../modules/shared-infra/src/main/ets/MemWatermark.ets');
    const detail = mod.formatMemDetailLine({ pss: 101, vss: 102, rss: 103, sharedDirty: 104, privateDirty: 105, sharedClean: 106, privateClean: 107 });
    expect(true).assertEqual(detail.includes('[memDetail]'));
    expect(true).assertEqual(detail.includes('pss=101'));
    expect(true).assertEqual(detail.includes('vss=102'));
    expect(true).assertEqual(detail.includes('rss=103'));
    expect(true).assertEqual(detail.includes('sharedDirty=104'));
    expect(true).assertEqual(detail.includes('privateDirty=105'));
    expect(true).assertEqual(detail.includes('sharedClean=106'));
    expect(true).assertEqual(detail.includes('privateClean=107'));
    const vm = mod.formatMemVMLine({ totalHeap: 201, heapUsed: 202, allArraySize: 203 });
    expect(true).assertEqual(vm.includes('[memVM]'));
    expect(true).assertEqual(vm.includes('total=201'));
    expect(true).assertEqual(vm.includes('used=202'));
    expect(true).assertEqual(vm.includes('allArray=203'));
    const report = mod.buildMemLimitReport({ rssLimit: 301, vssLimit: 302, vmHeapLimit: 303, vmTotalHeapSize: 304 }, 100);
    expect(true).assertEqual(report.line.includes('[memLimit]'));
    expect(true).assertEqual(report.line.includes('rssLimit=301'));
    expect(true).assertEqual(report.line.includes('vssLimit=302'));
    expect(true).assertEqual(report.line.includes('vmHeapLimit=303'));
    expect(true).assertEqual(report.line.includes('vmTotalHeap=304'));
    expect(true).assertEqual(report.line.includes('rss=100'));
    const cpu = mod.formatCpuLine(12.5, 34.5);
    expect(true).assertEqual(cpu.includes('[cpu]'));
    expect(true).assertEqual(cpu.includes('app=12.5%'));
    expect(true).assertEqual(cpu.includes('system=34.5%'));
  });

  // UT2: rss超配额80% → CRITICAL通道（critical=true + 行内logCritical标记存在）
  it('memLimit_rssOver80pct_goesCritical', 0, () => {
    const mod = require('../../../modules/shared-infra/src/main/ets/MemWatermark.ets');
    const limit = { rssLimit: 100000, vssLimit: 0, vmHeapLimit: 0, vmTotalHeapSize: 0 };
    const over = mod.buildMemLimitReport(limit, 90000); // 90%超阈
    expect(true).assertEqual(over.critical);
    expect(true).assertEqual(over.line.includes('CRITICAL'));
    const under = mod.buildMemLimitReport(limit, 79000); // 79%未超
    expect(false).assertEqual(under.critical);
    expect(false).assertEqual(under.line.includes('CRITICAL'));
    expect(true).assertEqual(mod.isRssOverThreshold(80000, 100000)); // 恰好80%也算超——预警宁早勿晚
    expect(false).assertEqual(mod.isRssOverThreshold(79999, 100000));
    expect(false).assertEqual(mod.isRssOverThreshold(999999, 0)); // 配额无效不误报
    expect(false).assertEqual(mod.isRssOverThreshold(-1, 100000)); // 取值失败(-1)不误报
  });

  // UT3: EntryAbility.onCreate四路errorManager注册（防复发，同17/20号源码断言模式）
  it('entryAbility_errorManager_fourListenersRegistered', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const runDir = p.dirname(p.resolve(process.argv[1])); // run.mjs所在 = <repo>/tests/node
    const repoRoot = p.dirname(p.dirname(runDir));        // 再上两级 = <repo>
    const src = fs.readFileSync(p.join(repoRoot, 'entry', 'src', 'main', 'ets', 'entryability', 'EntryAbility.ets'), 'utf8');
    expect(true).assertEqual(src.includes("errorManager.on('error'"));
    expect(true).assertEqual(src.includes("errorManager.on('unhandledRejection'"));
    expect(true).assertEqual(src.includes("errorManager.on('loopObserver'"));
    expect(true).assertEqual(src.includes("errorManager.on('freeze'"));
  });

  // UT4: MyAbilityStage接onMemoryLevel——CRITICAL分支logCritical+flushNow死前留证
  it('myAbilityStage_onMemoryLevel_criticalLeavesEvidence', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const runDir = p.dirname(p.resolve(process.argv[1]));
    const repoRoot = p.dirname(p.dirname(runDir));
    const src = fs.readFileSync(p.join(repoRoot, 'entry', 'src', 'main', 'ets', 'abilitystage', 'MyAbilityStage.ets'), 'utf8');
    expect(true).assertEqual(src.includes('onMemoryLevel'));
    expect(true).assertEqual(src.includes('MEMORY_LEVEL_CRITICAL'));
    expect(true).assertEqual(src.includes('logCritical'));
    expect(true).assertEqual(src.includes('flushNow'));
  });

  // UT5: module.json5 srcEntry abilityStage配置存在
  it('moduleJson5_abilityStageSrcEntry_configured', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const runDir = p.dirname(p.resolve(process.argv[1]));
    const repoRoot = p.dirname(p.dirname(runDir));
    const src = fs.readFileSync(p.join(repoRoot, 'entry', 'src', 'main', 'module.json5'), 'utf8');
    expect(true).assertEqual(src.includes('"srcEntry"'));
    expect(true).assertEqual(src.includes('./ets/abilitystage/MyAbilityStage.ets'));
  });
});
