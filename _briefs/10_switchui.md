# 10_switchui: 换源面板两处修复（用户拍板 2026-10-25）

## 用户拍板（原话）
1. 探测失败的源：没结果也没报错一直放着，重进才消失——要即时消失
2. 探测过程要有进度提示
3. 广告过滤**不做**（用户拍板：不要搞无所谓的东西，保持简洁）

## 改动清单

### A. entry/src/main/ets/pages/ReaderPage.ets —— 移除哑弹修复（根因实锤）
removeSwitchSource 只调 removeSourceOption 改数组内容，没有重新赋值 @State，UI 不重渲染。
```ts
private removeSwitchSource(url: string): void {
    SwitchSourceManager.removeSourceOption(this.sourceOptions, url);
}
```
改为：removeSourceOption 返回新数组（若现签名是 void/原地改，改为返回 SourceOption[]），然后
```ts
this.sourceOptions = SwitchSourceManager.removeSourceOption(this.sourceOptions, url);
```
- 同步修 SwitchSourceManager.removeSourceOption 签名：返回过滤后的新数组（不改入参）
- grep 全部调用方同步适配
- applySwitchUpdate 里若也有同类"改内容不赋值"问题一并修（更新行后需 this.sourceOptions = 新数组触发重渲染；注意现有代码可能已经重新赋值——先读再改，只修没赋值的路径）

### B. 探测总进度显示
1. SwitchSourceManager.refreshAllSources 的 onProgress 已有 (done, removed, total) 能力（checkAllSourcesWithPool 先例）——换源 refresh worker 同样在每个源判定完成后回调进度
2. ReaderPage 接进度回调 → @State switchProbeDone/switchProbeTotal
3. SwitchSourcePanel 加 @Prop probeDone/probeTotal，标题行或列表顶部显示"探测中 x/N"（N=总源数，x=已完成；全部完成显示"完成：命中 M / 移除 K"或直接隐藏进度行——取简单方案：完成即隐藏）
4. 缓存刷新路径同样接进度

### C. 不做
- 末章广告过滤（用户拍板砍掉）
- 其他一切无关改动

## 验收自检（grep）
1. removeSwitchSource 内有 `this.sourceOptions =` 重新赋值
2. removeSourceOption 返回新数组（签名含返回类型 SourceOption[]）
3. SwitchSourcePanel 有 probeDone/probeTotal @Prop 与进度显示
4. ReaderPage 有进度回调接线
5. node tests 全绿
6. 版本号不动（装机前统一处理）
