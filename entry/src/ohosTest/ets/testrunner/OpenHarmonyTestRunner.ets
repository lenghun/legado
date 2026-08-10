import { hilog } from '@kit.PerformanceAnalysisKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { Want } from '@kit.AbilityKit';

const DOMAIN = 0x9901;
const TAG = 'TestRunner';

export default class OpenHarmonyTestRunner {
  constructor() {}

  onPrepare(): void {
    hilog.info(DOMAIN, TAG, 'onPrepare');
  }

  onRun(): void {
    hilog.info(DOMAIN, TAG, 'onRun — launching TestAbility for real UIAbilityContext');
    const abilityDelegator: abilityDelegatorRegistry.AbilityDelegator = abilityDelegatorRegistry.getAbilityDelegator();
    const want: Want = {
      bundleName: 'com.opensource.audiobook',
      abilityName: 'TestAbility',
      moduleName: 'entry_test'
    };
    abilityDelegator.startAbility(want).then(() => {
      hilog.info(DOMAIN, TAG, 'onRun — startAbility succeeded');
    }).catch((e: Error) => {
      hilog.error(DOMAIN, TAG, 'onRun — startAbility FAILED: %s', String(e));
    });
    hilog.info(DOMAIN, TAG, 'onRun — startAbility dispatched');
  }
}
