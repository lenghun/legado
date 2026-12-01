import { APP_VERSION } from '../../../entry/src/main/ets/common/ui/StyleSpec';
import { shouldSearchButtonBeEnabled, getNoSourceHint, shouldShowEmptyChapterState, shouldShowReaderTopBar, shouldShowReaderActionButtons, shouldShowReaderBottomBar, shouldShowReaderOverlay } from '../../../entry/src/main/ets/common/ui/UiVisibility';
import { sanitizeChapterHtml } from '../../../modules/source-core/src/main/ets/HtmlSanitizer';
import { isValidImportUrl } from '../../../entry/src/main/ets/common/source/BookSourceManager';
import { parseSourceCode as parseSourceCodePure } from '../../../modules/source-core/src/main/ets/SourceParser';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('UrlValidationTest', () => {
    // isValidImportUrl: 合法http URL → 通过
    it('importFromUrl_valid_http', 0, () => {
      const result = isValidImportUrl('http://example.com/sources.json');
      expect(true).assertEqual(result.valid);
      expect('').assertEqual(result.error);
    });

    // isValidImportUrl: 合法https URL → 通过
    it('importFromUrl_valid_https', 0, () => {
      const result = isValidImportUrl('https://example.com/sources.json');
      expect(true).assertEqual(result.valid);
      expect('').assertEqual(result.error);
    });

    // isValidImportUrl: 空字符串 → 拒绝
    it('importFromUrl_invalid_empty', 0, () => {
      const result = isValidImportUrl('');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: 纯空格 → 拒绝
    it('importFromUrl_invalid_whitespaceOnly', 0, () => {
      const result = isValidImportUrl('   ');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: 非http协议 → 拒绝
    it('importFromUrl_invalid_ftp', 0, () => {
      const result = isValidImportUrl('ftp://example.com/sources.json');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: 本地路径 → 拒绝
    it('importFromUrl_invalid_localPath', 0, () => {
      const result = isValidImportUrl('/data/local/tmp/sources.json');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: 纯文本 → 拒绝
    it('importFromUrl_invalid_plainText', 0, () => {
      const result = isValidImportUrl('hello world');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: 仅协议无域名 → 拒绝
    it('importFromUrl_invalid_schemeOnly', 0, () => {
      const result = isValidImportUrl('https://');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // isValidImportUrl: javascript协议 → 拒绝
    it('importFromUrl_invalid_javascript', 0, () => {
      const result = isValidImportUrl('javascript:alert(1)');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // url_validation: 随机JSON字符串 → 拒绝
    it('url_validation_randomJson_rejected', 0, () => {
      const result = isValidImportUrl('{"url":"http://test.com"}');
      expect(false).assertEqual(result.valid);
      expect(true).assertEqual(result.error.length > 0);
    });

    // 非书源内容防护: 普通网页HTML → parseSourceCode返回null（拒绝）
    it('importFromUrl_invalid_content_webPageHtml', 0, () => {
      const html = '<!DOCTYPE html><html><head><title>百度</title></head><body><h1>Hello</h1></body></html>';
      const parsed = parseSourceCodePure(html);
      expect(null).assertEqual(parsed);
    });

    // 非书源内容防护: 随机JSON → parseSourceCode返回null（拒绝）
    it('importFromUrl_invalid_content_randomJson', 0, () => {
      const json = '{"name":"Alice","age":30,"city":"Beijing"}';
      const parsed = parseSourceCodePure(json);
      expect(null).assertEqual(parsed);
    });

    // 非书源内容防护: 空内容 → parseSourceCode返回null（拒绝）
    it('importFromUrl_invalid_content_empty', 0, () => {
      const parsed = parseSourceCodePure('');
      expect(null).assertEqual(parsed);
    });

    // 非书源内容防护: 纯文本无标签 → parseSourceCode返回null（拒绝）
    it('importFromUrl_invalid_content_plainText', 0, () => {
      const parsed = parseSourceCodePure('这是一段普通文本，不是书源');
      expect(null).assertEqual(parsed);
    });

    // 合法书源内容: Legado JSON → parseSourceCode成功
    it('importFromUrl_valid_content_legadoJson', 0, () => {
      const src = JSON.stringify({
        bookSourceName: '测试源',
        bookSourceUrl: 'https://test.example.com',
        enabled: true,
      });
      const parsed = parseSourceCodePure(src);
      expect(true).assertEqual(parsed !== null);
      expect('测试源').assertEqual(parsed?.name);
      expect('https://test.example.com').assertEqual(parsed?.url);
    });

    // 合法书源内容: Tauri JS格式 → parseSourceCode成功
    it('importFromUrl_valid_content_tauriJs', 0, () => {
      const code = '// @name 测试Tauri\n// @url https://tauri.test\nfunction search(){}';
      const parsed = parseSourceCodePure(code);
      expect(true).assertEqual(parsed !== null);
      expect('测试Tauri').assertEqual(parsed?.name);
      expect('https://tauri.test').assertEqual(parsed?.url);
    });

    // 非书源内容防护: JSON有url无name → 拒绝
    it('importFromUrl_invalid_content_jsonUrlNoName', 0, () => {
      const json = JSON.stringify({ bookSourceUrl: 'https://test.com', enabled: true });
      const parsed = parseSourceCodePure(json);
      expect(null).assertEqual(parsed);
    });

    // 非书源内容防护: JSON有name无url → 拒绝
    it('importFromUrl_invalid_content_jsonNameNoUrl', 0, () => {
      const json = JSON.stringify({ bookSourceName: '测试源', enabled: true });
      const parsed = parseSourceCodePure(json);
      expect(null).assertEqual(parsed);
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('HtmlSanitizerTest', () => {
    // cleanHtml: <br>标签 → 换行
    it('cleanHtml_brTag_toNewline', 0, () => {
      const result = sanitizeChapterHtml('第一段<br>第二段');
      expect('第一段\n第二段').assertEqual(result);
    });

    // cleanHtml: <br/>自闭合标签 → 换行
    it('cleanHtml_brSelfClosing_toNewline', 0, () => {
      const result = sanitizeChapterHtml('第一段<br/>第二段');
      expect('第一段\n第二段').assertEqual(result);
    });

    // cleanHtml: <p>标签 → 移除标签</p>补换行
    it('cleanHtml_pTags_removed', 0, () => {
      const result = sanitizeChapterHtml('<p>第一段</p><p>第二段</p>');
      expect('第一段\n第二段\n').assertEqual(result);
    });

    // cleanHtml: 任意HTML标签 → 移除
    it('cleanHtml_arbitraryTags_stripped', 0, () => {
      const result = sanitizeChapterHtml('<div><span>内容</span></div>');
      expect('内容').assertEqual(result);
    });

    // cleanHtml: &nbsp; → 空格
    it('cleanHtml_nbsp_toSpace', 0, () => {
      const result = sanitizeChapterHtml('a&nbsp;b');
      expect('a b').assertEqual(result);
    });

    // cleanHtml: &amp; → &
    it('cleanHtml_amp_toAmpersand', 0, () => {
      const result = sanitizeChapterHtml('a&amp;b');
      expect('a&b').assertEqual(result);
    });

    // cleanHtml: &lt; → <
    it('cleanHtml_lt_toLessThan', 0, () => {
      const result = sanitizeChapterHtml('a&lt;b');
      expect('a<b').assertEqual(result);
    });

    // cleanHtml: &gt; → >
    it('cleanHtml_gt_toGreaterThan', 0, () => {
      const result = sanitizeChapterHtml('a&gt;b');
      expect('a>b').assertEqual(result);
    });

    // cleanHtml: &quot; → "
    it('cleanHtml_quot_toQuote', 0, () => {
      const result = sanitizeChapterHtml('a&quot;b');
      expect('a"b').assertEqual(result);
    });

    // cleanHtml: 数字实体 &#123; → 移除
    it('cleanHtml_numericEntity_removed', 0, () => {
      const result = sanitizeChapterHtml('a&#123;b');
      expect('ab').assertEqual(result);
    });

    // cleanHtml: 十六进制实体 &#x1F; → 移除
    it('cleanHtml_hexEntity_removed', 0, () => {
      const result = sanitizeChapterHtml('a&#x1F;b');
      expect('ab').assertEqual(result);
    });

    // cleanHtml: 页码水印 (第N/M页) → 移除
    it('cleanHtml_pageWatermark_removed', 0, () => {
      const result = sanitizeChapterHtml('内容(第1/3页)更多');
      expect('内容更多').assertEqual(result);
    });

    // cleanHtml: script标签 → 移除
    it('cleanHtml_scriptTag_removed', 0, () => {
      const result = sanitizeChapterHtml('内容<script>alert(1)</script>尾部');
      expect('内容尾部').assertEqual(result);
    });

    // cleanHtml: 完整HTML页面 → 纯文本
    it('cleanHtml_fullHtmlPage_toPlainText', 0, () => {
      const html = '<html><body><p>第一章</p><p>正文内容</p></body></html>';
      const result = sanitizeChapterHtml(html);
      expect('第一章\n正文内容\n').assertEqual(result);
    });

    // cleanHtml: 空字符串 → 空字符串
    it('cleanHtml_emptyString_returnsEmpty', 0, () => {
      const result = sanitizeChapterHtml('');
      expect('').assertEqual(result);
    });

    // cleanHtml: 无HTML的纯文本 → 原样返回
    it('cleanHtml_plainText_unchanged', 0, () => {
      const result = sanitizeChapterHtml('普通文本内容');
      expect('普通文本内容').assertEqual(result);
    });

    // cleanHtml: Unicode空格 U+00A0 → 半角空格
    it('cleanHtml_unicodeNbsp_toHalfWidthSpace', 0, () => {
      const result = sanitizeChapterHtml('a\u00a0b');
      expect('a b').assertEqual(result);
    });

    // stripTags: 组合HTML实体和标签
    it('stripTags_combinedEntitiesAndTags', 0, () => {
      const html = '<p>第一段&nbsp;&amp;&nbsp;第二段</p><br><p>第三段</p>';
      const result = sanitizeChapterHtml(html);
      // <p>移除, </p>→\n, <br>→\n, &nbsp;→空格, &amp;→&
      expect(true).assertEqual(result.includes('第一段') && result.includes('第二段'));
      expect(true).assertEqual(result.includes('&'));
      expect(true).assertEqual(!result.includes('<') && !result.includes('>'));
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('UiVisibilityTest', () => {
    // 核心要求：无书源时搜索按钮保持可点击
    it('searchButton_enabled_whenNoSources_notSearching', 0, () => {
      // 用户要求：无书源时搜索按钮保持可点击（可点击后提示"请先导入书源"），不能禁用
      const enabled = shouldSearchButtonBeEnabled(false, 0);
      expect(true).assertEqual(enabled);
    });

    it('searchButton_enabled_whenHasSources_notSearching', 0, () => {
      const enabled = shouldSearchButtonBeEnabled(false, 5);
      expect(true).assertEqual(enabled);
    });

    it('searchButton_disabled_whenSearching', 0, () => {
      // 搜索中禁用防止重复点击 — 这是合理的，不违反框架固定原则
      const enabledNoSource = shouldSearchButtonBeEnabled(true, 0);
      const enabledHasSource = shouldSearchButtonBeEnabled(true, 5);
      expect(false).assertEqual(enabledNoSource);
      expect(false).assertEqual(enabledHasSource);
    });

    // 无书源提示
    it('noSourceHint_returnsMessage_whenZeroSources', 0, () => {
      const hint = getNoSourceHint(0);
      expect(true).assertEqual(hint.includes('请先导入书源'));
    });

    it('noSourceHint_returnsEmpty_whenHasSources', 0, () => {
      const hint = getNoSourceHint(3);
      expect('').assertEqual(hint);
    });

    // 空章节状态 — 框架保持，内容区域显示"暂无章节"
    it('emptyChapterState_true_whenZeroChapters_noContent_notLoading', 0, () => {
      const show = shouldShowEmptyChapterState(0, '', false, false, '');
      expect(true).assertEqual(show);
    });

    it('emptyChapterState_false_whenHasChapters', 0, () => {
      const show = shouldShowEmptyChapterState(10, '', false, false, '');
      expect(false).assertEqual(show);
    });

    it('emptyChapterState_false_whenLoading', 0, () => {
      const show = shouldShowEmptyChapterState(0, '', true, false, '');
      expect(false).assertEqual(show);
    });

    it('emptyChapterState_false_whenListLoading', 0, () => {
      const show = shouldShowEmptyChapterState(0, '', false, true, '');
      expect(false).assertEqual(show);
    });

    it('emptyChapterState_false_whenHasContent', 0, () => {
      // 有内容时不显示空状态，即使 totalChapters===0（本地书无目录但有内容）
      const show = shouldShowEmptyChapterState(0, '内容', false, false, '');
      expect(false).assertEqual(show);
    });

    // 阅读页覆盖层（加载/空态/错误占位）——原为 ReaderPage 内联的 5 项或运算
    it('readerOverlay_shown_whenListLoading', 0, () => {
      expect(true).assertEqual(shouldShowReaderOverlay(false, true, '', ''));
    });

    it('readerOverlay_shown_whenNoContentNotLoading', 0, () => {
      expect(true).assertEqual(shouldShowReaderOverlay(false, false, '', ''));
    });

    it('readerOverlay_shown_whenError', 0, () => {
      expect(true).assertEqual(shouldShowReaderOverlay(false, false, '', '加载失败'));
    });

    it('readerOverlay_hidden_whenContentReady', 0, () => {
      expect(false).assertEqual(shouldShowReaderOverlay(false, false, '正文', ''));
    });

    it('readerOverlay_hidden_duringAutoSkip_evenIfListingOrError', 0, () => {
      // 自动跳空章期间必须整层不渲染：否则每跳一章闪一次（真机 5.6s 闪 63 次）
      expect(false).assertEqual(shouldShowReaderOverlay(true, true, '', ''));
      expect(false).assertEqual(shouldShowReaderOverlay(true, false, '', '加载失败'));
      expect(false).assertEqual(shouldShowReaderOverlay(true, false, '', ''));
    });

    it('readerOverlay_matchesLegacyExpression_allCombinations', 0, () => {
      // 收敛依据：loading&&!content、totalChapters===0&&!content、totalChapters>0&&!content&&!loading
      // 三项都被 !content 覆盖，故 !autoSkip && (listLoading || !content || errorMsg) 等价于旧 5 项式。
      let mismatches = 0;
      for (const autoSkip of [false, true]) {
        for (const listLoading of [false, true]) {
          for (const loading of [false, true]) {
            for (const hasContent of [false, true]) {
              for (const errMsg of ['', '加载失败']) {
                for (const totalChapters of [0, 3]) {
                  const content = hasContent ? '正文' : '';
                  const legacy = !autoSkip && (listLoading || (loading && !content) ||
                    (totalChapters === 0 && !content) ||
                    (totalChapters > 0 && !content && !loading) || !!errMsg);
                  if (legacy !== shouldShowReaderOverlay(autoSkip, listLoading, content, errMsg)) {
                    mismatches++;
                  }
                }
              }
            }
          }
        }
      }
      expect(0).assertEqual(mismatches);
    });

    // 顶部菜单栏 — 框架固定：showControls 时始终显示
    it('topBar_visible_whenShowControls_true', 0, () => {
      const visible = shouldShowReaderTopBar(true, false, false, '');
      expect(true).assertEqual(visible);
    });

    it('topBar_visible_whenListLoading_evenIfNoControls', 0, () => {
      const visible = shouldShowReaderTopBar(false, true, false, '');
      expect(true).assertEqual(visible);
    });

    it('topBar_visible_whenLoading_evenIfNoControls', 0, () => {
      const visible = shouldShowReaderTopBar(false, false, true, '');
      expect(true).assertEqual(visible);
    });

    it('topBar_visible_whenError_evenIfNoControls', 0, () => {
      const visible = shouldShowReaderTopBar(false, false, false, '出错');
      expect(true).assertEqual(visible);
    });

    it('topBar_hidden_whenNoControls_noLoading_noError', 0, () => {
      const visible = shouldShowReaderTopBar(false, false, false, '');
      expect(false).assertEqual(visible);
    });

    // 顶部栏操作按钮（目录/换源）— 非加载/错误时显示
    it('actionButtons_visible_whenNotLoading_noError', 0, () => {
      const visible = shouldShowReaderActionButtons(false, false, '');
      expect(true).assertEqual(visible);
    });

    it('actionButtons_hidden_whenListLoading', 0, () => {
      const visible = shouldShowReaderActionButtons(true, false, '');
      expect(false).assertEqual(visible);
    });

    it('actionButtons_hidden_whenLoading', 0, () => {
      const visible = shouldShowReaderActionButtons(false, true, '');
      expect(false).assertEqual(visible);
    });

    it('actionButtons_hidden_whenError', 0, () => {
      const visible = shouldShowReaderActionButtons(false, false, '出错');
      expect(false).assertEqual(visible);
    });

    // 底部播放控制栏 — 无内容时不显示（合理：没有可播放内容）
    it('bottomBar_hidden_whenNoContent_evenIfShowControls', 0, () => {
      // 框架固定：无章节时底部播放栏不显示是合理的（无内容可播放），
      // 但顶部菜单栏（返回等）始终可见
      const visible = shouldShowReaderBottomBar(true, '', false);
      expect(false).assertEqual(visible);
    });

    it('bottomBar_visible_whenShowControls_hasContent_notLoading', 0, () => {
      const visible = shouldShowReaderBottomBar(true, '内容', false);
      expect(true).assertEqual(visible);
    });

    it('bottomBar_hidden_whenLoading_evenIfHasContent', 0, () => {
      const visible = shouldShowReaderBottomBar(true, '内容', true);
      expect(false).assertEqual(visible);
    });

    it('bottomBar_hidden_whenNoControls_evenIfHasContent', 0, () => {
      const visible = shouldShowReaderBottomBar(false, '内容', false);
      expect(false).assertEqual(visible);
    });
  });

import { buildExportFileName, getLogFileName, formatExportResultMessage, getAvailableLogFiles } from '../../../entry/src/main/ets/common/platform/LogExporter';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('LogExporterTest', () => {
    // buildExportFileName: 标准日期 → app_YYYYMMDD.log
    it('buildExportFileName_normalDate_correctFormat', 0, () => {
      const d = new Date(2026, 0, 15); // 2026-01-15
      expect('app_20260115.log').assertEqual(buildExportFileName(d));
    });

    // buildExportFileName: 月份和日期补零
    it('buildExportFileName_singleDigitMonthDay_padded', 0, () => {
      const d = new Date(2026, 1, 5); // 2026-02-05 (month is 0-indexed)
      expect('app_20260205.log').assertEqual(buildExportFileName(d));
    });

    // buildExportFileName: 12月31日
    it('buildExportFileName_dec31_correct', 0, () => {
      const d = new Date(2025, 11, 31); // 2025-12-31
      expect('app_20251231.log').assertEqual(buildExportFileName(d));
    });

    // getLogFileName: 完整路径提取文件名
    it('getLogFileName_fullPath_returnsFileName', 0, () => {
      const path = '/data/app/files/app_20260115.log';
      expect('app_20260115.log').assertEqual(getLogFileName(path));
    });

    // getLogFileName: 无斜杠路径返回原字符串
    it('getLogFileName_noSlash_returnsOriginal', 0, () => {
      expect('app_20260115.log').assertEqual(getLogFileName('app_20260115.log'));
    });

    // getLogFileName: 尾部斜杠
    it('getLogFileName_trailingSlash_returnsEmpty', 0, () => {
      expect('').assertEqual(getLogFileName('/data/app/files/'));
    });

    // formatExportResultMessage: 成功 + 路径
    it('formatExportResultMessage_successWithPath_correct', 0, () => {
      const msg = formatExportResultMessage(true, '/Downloads/app_20260115.log', '');
      expect(true).assertEqual(msg.includes('日志已导出到'));
      expect(true).assertEqual(msg.includes('/Downloads/app_20260115.log'));
    });

    // formatExportResultMessage: 失败 + 错误信息
    it('formatExportResultMessage_failureWithError_correct', 0, () => {
      const msg = formatExportResultMessage(false, '', 'permission denied');
      expect(true).assertEqual(msg.includes('日志导出失败'));
      expect(true).assertEqual(msg.includes('permission denied'));
    });

    // formatExportResultMessage: 失败 + 无错误 → "暂无日志"
    it('formatExportResultMessage_failureNoError_noLogMessage', 0, () => {
      expect('暂无日志').assertEqual(formatExportResultMessage(false, '', ''));
    });

    // formatExportResultMessage: 成功但路径为空 → 回退到"暂无日志"
    it('formatExportResultMessage_successEmptyPath_fallbackNoLog', 0, () => {
      expect('暂无日志').assertEqual(formatExportResultMessage(true, '', ''));
    });

    // getAvailableLogFiles: 返回数组类型（可能为空）
    it('getAvailableLogFiles_returnsArray', 0, () => {
      const files = getAvailableLogFiles();
      expect(true).assertEqual(Array.isArray(files));
    });
  });

import { toggleSelection, selectAll, canBatchDelete } from '../../../entry/src/main/ets/common/bookshelf/BatchEdit';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('BatchEditTest', () => {
    it('toggleSelection_addUrl_whenCheckedAndNotExists', 0, () => {
      const result = toggleSelection([], 'https://src1.com', true);
      expect(1).assertEqual(result.length);
      expect(true).assertEqual(result.includes('https://src1.com'));
    });

    it('toggleSelection_removeUrl_whenUncheckedAndExists', 0, () => {
      const result = toggleSelection(['https://src1.com', 'https://src2.com'], 'https://src1.com', false);
      expect(1).assertEqual(result.length);
      expect(false).assertEqual(result.includes('https://src1.com'));
      expect(true).assertEqual(result.includes('https://src2.com'));
    });

    it('toggleSelection_noChange_whenCheckedAndAlreadyExists', 0, () => {
      const result = toggleSelection(['https://src1.com'], 'https://src1.com', true);
      expect(1).assertEqual(result.length);
    });

    it('toggleSelection_noChange_whenUncheckedAndNotExists', 0, () => {
      const result = toggleSelection(['https://src1.com'], 'https://src2.com', false);
      expect(1).assertEqual(result.length);
      expect(true).assertEqual(result.includes('https://src1.com'));
    });

    it('selectAll_true_returnsAllUrls', 0, () => {
      const urls = ['https://src1.com', 'https://src2.com', 'https://src3.com'];
      const result = selectAll(urls, true);
      expect(3).assertEqual(result.length);
    });

    it('selectAll_false_returnsEmptyArray', 0, () => {
      const urls = ['https://src1.com', 'https://src2.com'];
      const result = selectAll(urls, false);
      expect(0).assertEqual(result.length);
    });

    it('canBatchDelete_true_whenSelectedCountGreaterThanZero', 0, () => {
      expect(true).assertEqual(canBatchDelete(1));
      expect(true).assertEqual(canBatchDelete(5));
    });

    it('canBatchDelete_false_whenSelectedCountIsZero', 0, () => {
      expect(false).assertEqual(canBatchDelete(0));
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('VersionConstantTest', () => {
    it('APP_VERSION_isNotEmpty', 0, () => {
      expect(true).assertEqual(APP_VERSION.length > 0);
    });

    it('APP_VERSION_matchesSemverFormat', 0, () => {
      // 验证版本号符合 x.y.z 格式
      expect(true).assertEqual(/^\d+\.\d+\.\d+$/.test(APP_VERSION));
    });

    it('APP_VERSION_isCurrentVersion_2_3_20', 0, () => {
          expect('2.3.21').assertEqual(APP_VERSION);
    });
  });