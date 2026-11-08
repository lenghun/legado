/**
 * LazyArray.ets — 通用 LazyForEach 数据源
 *
 * 为什么需要：OCR 内置 ArkTS 规则要求「大列表（>20 项）必须用 LazyForEach」。
 * 我们有两处会到几百上千项：书源列表（698 源）、章节目录（几千章）。
 * ForEach 会一次性构建全部子组件 → 首帧卡顿、内存翻倍。
 *
 * 用法：
 *   private ds: LazyArray<BookSource> = new LazyArray<BookSource>();
 *   // 数据变化时：this.ds.reset(newArray)（内部 notifyDataReload）
 *   LazyForEach(this.ds, (item: BookSource) => { ListItem() { ... } }, (item: BookSource) => item.url)
 */
export class LazyArray<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  constructor(items: T[] = []) {
    this.items = items;
  }

  /** 全量替换（筛选/搜索变化时用），触发整表重载 */
  reset(items: T[]): void {
    this.items = items;
    for (const l of this.listeners) {
      l.onDataReloaded();
    }
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }
}
