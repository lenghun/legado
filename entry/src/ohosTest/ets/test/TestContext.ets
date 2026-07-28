import { common } from '@kit.AbilityKit';

/** Module-level context storage — strict-mode-safe alternative to getContext(this). */
export class TestContext {
  private static ctx: common.UIAbilityContext | null = null;

  static set(context: common.UIAbilityContext): void {
    TestContext.ctx = context;
  }

  static get(): common.UIAbilityContext {
    if (!TestContext.ctx) {
      throw new Error('TestContext not initialized — TestAbility.onCreate must run first');
    }
    return TestContext.ctx;
  }
}
