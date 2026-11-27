/**
 * 按名称管理一组 setTimeout / setInterval：重复 arm 同名定时器会先取消旧实例，
 * cancelAll 用于页面销毁/服务关闭，避免漏 clear 造成回调打到已释放对象。
 */
export class TimerRegistry {
  private timeouts: Map<string, number> = new Map<string, number>();
  private intervals: Map<string, number> = new Map<string, number>();

  after(key: string, ms: number, fn: () => void): void {
    this.cancel(key);
    const id: number = setTimeout((): void => {
      this.timeouts.delete(key);
      fn();
    }, ms) as number;
    this.timeouts.set(key, id);
  }

  every(key: string, ms: number, fn: () => void): void {
    this.cancel(key);
    const id: number = setInterval((): void => { fn(); }, ms) as number;
    this.intervals.set(key, id);
  }

  cancel(key: string): void {
    const timeoutId: number | undefined = this.timeouts.get(key);
    if (timeoutId !== undefined) {
      clearTimeout(timeoutId);
      this.timeouts.delete(key);
    }
    const intervalId: number | undefined = this.intervals.get(key);
    if (intervalId !== undefined) {
      clearInterval(intervalId);
      this.intervals.delete(key);
    }
  }

  has(key: string): boolean {
    return this.timeouts.has(key) || this.intervals.has(key);
  }

  cancelAll(): void {
    this.timeouts.forEach((id: number): void => { clearTimeout(id); });
    this.intervals.forEach((id: number): void => { clearInterval(id); });
    this.timeouts.clear();
    this.intervals.clear();
  }
}
