/**
 * BookSourceTypes — interfaces shared across book source modules.
 * Extracted from BookSourceEngine for single-responsibility, testable files.
 */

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
}

export interface PendingRequest {
  resolve: (result: string) => void;
  reject: (error: Error) => void;
}
