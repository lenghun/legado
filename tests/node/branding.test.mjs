// 品牌契约：应用名统一为「澄阅」，在线设置页必须提供获取服务地址的引导。
// 2026-12-10 起只维护鸿蒙端：安卓复刻已从仓库移除，相关断言一并删掉（别再按 android/ 路径读文件）。
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const GUIDE = 'https://github.com/wangwangit/tts';

describe('branding', () => {
  it('harmony_app_name_is_chengyue', 0, () => {
    const app = JSON.parse(read('AppScope/resources/base/element/string.json'));
    const label = app.string.find((s) => s.name === 'app_name');
    expect(label.value).assertEqual('澄阅');
    const entry = read('entry/src/main/resources/base/element/string.json');
    expect(entry.includes('"value": "澄阅"')).assertTrue();
    expect(entry.includes('开源听书')).assertFalse();
  });

  it('bundle_id_unchanged', 0, () => {
    expect(read('AppScope/app.json5').includes('"bundleName": "net.coldsoul.legado"')).assertTrue();
  });

  it('harmony_online_page_has_service_guide', 0, () => {
    const src = read('entry/src/main/ets/pages/OnlineTtsSettingPage.ets');
    expect(src.includes(GUIDE)).assertTrue();
    expect(src.includes('openServiceGuide')).assertTrue();
    expect(src.includes('app.string.online_service_guide')).assertTrue();
    expect(read('entry/src/main/resources/base/element/string.json').includes('没有服务地址？点此查看部署教程')).assertTrue();
  });

  it('icon_assets_present', 0, () => {
    for (const p of [
      'app_icon_512.png',
      'AppScope/resources/base/media/foreground.png',
      'entry/src/main/resources/base/media/foreground.png',
    ]) {
      expect(fs.existsSync(path.join(root, p))).assertTrue();
      expect(fs.statSync(path.join(root, p)).size > 1000).assertTrue();
    }
  });

  it('splash_asset_present', 0, () => {
    for (const p of ['entry/src/main/resources/base/media/splash.png']) {
      expect(fs.existsSync(path.join(root, p))).assertTrue();
      expect(fs.statSync(path.join(root, p)).size > 10000).assertTrue();
    }
    expect(read('entry/src/main/ets/pages/MainPage.ets').includes('app.media.splash')).assertTrue();
  });
});
