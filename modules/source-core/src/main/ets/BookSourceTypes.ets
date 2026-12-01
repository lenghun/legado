
export interface BookItem {
  name: string;
  author: string;
  bookUrl: string;
  coverUrl: string;
  intro: string;
  lastChapter: string;
  kind: string;
}

export interface BookInfo extends BookItem {
  tocUrl: string;
}

export interface ChapterItem {
  name: string;
  url: string;
}

export interface BookSource {
  name: string;
  url: string;
  code: string;
  enabled: boolean;
  available: boolean;
  lastCheckTime: number;
  respondTime: number;
  weight: number;
}

/** 搜索结果实际命中的书源标识。 */
export interface SourceInfo {
  code: string;
  name: string;
}

export interface PendingRequest {
  resolve: (result: string) => void;
  reject: (error: Error) => void;
}
