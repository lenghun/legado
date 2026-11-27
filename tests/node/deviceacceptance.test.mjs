// 验收脚本的最低覆盖：设备恢复后必须能采集同样的证据，而不是只截一张首页
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const script = fs.readFileSync(path.join(here, '..', '..', 'scripts', 'device-acceptance.ps1'), 'utf8');

describe('DeviceAcceptanceHarnessTest', () => {
  it('device_acceptance_covers_journey_and_evidence', 0, () => {
    for (const needle of [
      'install.ps1', 'aa start', 'uitest screenCap -p', 'uitest dumpLayout -p',
      'uitest uiInput click', 'keyEvent HOME', 'hidumper --mem', 'hilog -x',
    ]) {
      expect(script.includes(needle)).assertTrue();
    }
  });
});
