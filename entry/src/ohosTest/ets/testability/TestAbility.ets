import { UIAbility, AbilityConstant, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Hypium } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import testsuite from '../test/List.test';
import { TestContext } from '../test/TestContext';

const DOMAIN = 0x9901;
const TAG = 'TestAbility';

export default class TestAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'onCreate — storing real UIAbilityContext + starting hypium');
    try {
      TestContext.set(this.context);
      const abilityDelegator: abilityDelegatorRegistry.AbilityDelegator = abilityDelegatorRegistry.getAbilityDelegator();
      const abilityDelegatorArguments: abilityDelegatorRegistry.AbilityDelegatorArgs = abilityDelegatorRegistry.getArguments();
      Hypium.hypiumTest(abilityDelegator, abilityDelegatorArguments, testsuite);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'onCreate FAILED: %s', String(e));
    }
  }
}
