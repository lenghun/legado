import { scanBarcode, scanCore } from '@kit.ScanKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { BookSourceManager, BookSource } from '../common/source/BookSourceManager';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';

const TAG = 'SourceActions';

export async function doNetworkImport(
  url: string,
  setImporting: (v: boolean) => void,
  setImportStatus: (s: string) => void,
  refreshSources: () => void,
  srcMgr: BookSourceManager,
): Promise<void> {
  if (!url) return;
  setImporting(true);
  setImportStatus('正在获取合集...');
  try {
    srcMgr.onImportProgress((current: number, total: number) => {
      setImportStatus(`导入中 ${current}/${total}`);
    });
    const result = await srcMgr.importFromUrl(url);
    refreshSources();
    setImporting(false);
    if (result.sources.length > 0) {
      setImportStatus(`正在校验 ${result.sources.length} 个书源...`);
      srcMgr.checkAllSources().then(() => {
        refreshSources();
        setImportStatus('');
        // result.sources 与管理器内 sources 同对象引用，checkSourceNoSave 原地改
        // available；无效源已由 worker 检测时即时删除（removeSource 落盘）。
        const availableCount = result.sources.filter((s: BookSource) => s.available).length;
        const removedCount = result.sources.length - availableCount;
        showAlert('导入成功', `已导入 ${result.sources.length} 个\n自动清除无效 ${removedCount} 个\n剩余 ${availableCount} 个`, '知道了', () => {});
      }).catch((e: Error) => {
        setImportStatus('');
        showAlert('导入失败', '部分书源检测出错: ' + e.message, '知道了', () => {});
      });
    } else {
      setImportStatus('');
      showAlert('导入失败', result.error || '未知错误，请检查URL是否正确', '知道了', () => {});
    }
  } catch (e) {
    setImporting(false);
    setImportStatus('');
    showAlert('导入失败', (e as Error).message, '知道了', () => {});
  }
}

export async function scanQRCode(
  setUrl: (url: string) => void,
  setImporting: (v: boolean) => void,
  setImportStatus: (s: string) => void,
  refreshSources: () => void,
  srcMgr: BookSourceManager,
  context: Context,
): Promise<void> {
  try {
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.ALL],
      enableMultiMode: false,
      enableAlbum: true,
    };
    const result = await scanBarcode.startScanForResult(context, options);
    const url = result.originalValue;
    if (!url) {
      showAlert('扫描结果', '未识别到内容', '知道了', () => {});
      return;
    }
    setUrl(url);
    doNetworkImport(url, setImporting, setImportStatus, refreshSources, srcMgr);
  } catch (e) {
    hilog.error(0x9901, TAG, 'scanQRCode failed: %s', (e as Error).message);
    showAlert('扫描失败', (e as Error).message, '知道了', () => {});
  }
}

/** 文件导入：选择本地 .json/.txt 书源文件（可多选），读文本后走与网络导入同一套解析与校验 */
export async function doFileImport(
  setImporting: (v: boolean) => void,
  setImportStatus: (s: string) => void,
  refreshSources: () => void,
  srcMgr: BookSourceManager,
  onProgress: ((done: number, total: number) => void) | null = null,
): Promise<void> {
  try {
    const pickerOpt = new picker.DocumentSelectOptions();
    pickerOpt.maxSelectNumber = 5;
    pickerOpt.fileSuffixFilters = ['.json', '.txt'];
    const documentPicker = new picker.DocumentViewPicker();
    const uris: string[] = await documentPicker.select(pickerOpt);
    if (!uris || uris.length === 0) { return; }
    setImporting(true);
    let importedTotal = 0;
    const importedUrls: string[] = [];
    for (const uri of uris) {
      setImportStatus(`读取文件 ${uri.split('/').pop() || ''} ...`);
      const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      let text = '';
      try {
        const stat = fileIo.statSync(file.fd);
        const buf = new ArrayBuffer(stat.size);
        fileIo.readSync(file.fd, buf);
        text = new util.TextDecoder('utf-8').decodeToString(new Uint8Array(buf));
      } finally {
        try { fileIo.closeSync(file); } catch (e) { hilog.error(0x9901, TAG, 'closeSync failed: %s', (e as Error).message); }
      }
      const result = await srcMgr.importFromText(text);
      if (result.sources.length > 0) {
        importedTotal += result.sources.length;
        for (const ss of result.sources) { importedUrls.push(ss.url); }
        setImportStatus(`已导入 ${importedTotal} 个，正在校验...`);
      }
    }
    refreshSources();
    setImporting(false);
    if (importedTotal === 0) {
      setImportStatus('');
      showAlert('导入失败', '文件里没有可解析的书源（需为 JSON 数组或 {sources:[...]}）', '知道了', () => {});
      return;
    }
    setImportStatus(`正在校验 ${importedTotal} 个书源...`);
    srcMgr.checkSources(importedUrls, (done: number, removed: number, total: number) => {
      setImportStatus(`正在校验，已清除 ${removed} 个`);
      if (onProgress) { onProgress(done, total); }
    }).then(() => {
      refreshSources();
      setImportStatus('');
      showAlert('导入成功', `已从文件导入 ${importedTotal} 个书源`, '知道了', () => {});
    }).catch((e: Error) => {
      setImportStatus('');
      showAlert('导入失败', '部分书源检测出错: ' + e.message, '知道了', () => {});
    });
  } catch (e) {
    setImporting(false);
    setImportStatus('');
    showAlert('导入失败', (e as Error).message, '知道了', () => {});
  }
}
