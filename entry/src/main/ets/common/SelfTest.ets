import { TestResult, check, runTTSTests, runLocalBookTests, runLogAndSortTests, logSummary } from './SelfTestHelper';
import { runSourceTests, runBookshelfTests, runCacheTests } from './SelfTestHelper2';

export { TestResult } from './SelfTestHelper';

export class SelfTest {
  static async run(): Promise<TestResult[]> {
    const results: TestResult[] = [];
    runSourceTests(results);
    runBookshelfTests(results);
    runCacheTests(results);
    runTTSTests(results);
    await runLocalBookTests(results);
    runLogAndSortTests(results);
    logSummary(results);
    return results;
  }

  static check(name: string, condition: boolean, message: string): TestResult {
    return check(name, condition, message);
  }
}
