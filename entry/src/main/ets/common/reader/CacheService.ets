import { ContentCache } from './ContentCache';
import { ChapterItem } from '@audiobook/source-core';

/**
 * 页面访问章节缓存的唯一入口（INV-01）。
 *
 * 为什么存在：`ContentCache` 是缓存实现，pages/ 直连它会让「缓存策略」和 UI 绑死，
 * 也无法在不改页面的前提下换实现（见 docs/architecture/dependencies.md §1）。
 * 页面只表达意图（读目录 / 清缓存 / 落盘），JSON 解析与单例获取留在这里。
 */
export class CacheService {
  /** 缓存占用（字节），设置页展示用 */
  static size(): number {
    return ContentCache.getInstance().getCacheSize();
  }

  /** 清空内存 + 持久化缓存（设置页「清缓存」） */
  static clearAll(): void {
    ContentCache.getInstance().clearAll();
  }

  /** 启动时从磁盘恢复（MainPage 生命周期） */
  static load(): void {
    ContentCache.getInstance().load();
  }

  /** 退出/后台时落盘（MainPage 生命周期） */
  static flush(): void {
    ContentCache.getInstance().flush();
  }

  /**
   * 读某本书的章节目录缓存；无缓存或内容损坏都返回 null。
   * 返回 null 而不是抛错：目录页拿不到缓存时应当走网络重拉，不是崩在 JSON.parse。
   */
  static getChapterList(bookKey: string): ChapterItem[] | null {
    if (!bookKey) { return null; }
    const raw: string | null = ContentCache.getInstance().getChapterList(bookKey);
    if (!raw) { return null; }
    try {
      const list = JSON.parse(raw) as ChapterItem[];
      return list.length > 0 ? list : null;
    } catch (e) {
      return null;
    }
  }
}
