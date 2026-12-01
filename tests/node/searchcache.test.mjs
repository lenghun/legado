import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const storeModule = loadEtsModule(fileURLToPath(new URL('../../entry/src/main/ets/common/search/SearchResultStore.ets', import.meta.url)));
const { SearchResultStore, filterResultsBySources } = storeModule;

const result = (name, sourceUrl, isLocal = false) => ({
  name, author: '', bookUrl: `book://${name}`, coverUrl: '', lastChapter: '',
  sourceCount: 1, isLocal, chapterCount: -1, sourceUrl,
});

describe('SearchResultStoreSourcePruneTest', () => {
  it('filter_keeps_only_enabled_sources_and_local_books', () => {
    const kept = filterResultsBySources([
      result('a', 'https://a'), result('b', 'https://b'), result('local.txt', undefined, true),
    ], ['https://a']);
    expect(2).assertEqual(kept.length);
    expect('a').assertEqual(kept[0].name);
    expect(true).assertEqual(kept[1].isLocal);
  });

  it('prune_removes_results_of_deleted_source', () => {
    const store = new SearchResultStore();
    store.put('kw', [result('a', 'https://a'), result('b', 'https://b'), result('local.txt', undefined, true)]);
    expect(1).assertEqual(store.pruneSources(['https://a']));
    const got = store.get('kw');
    expect(2).assertEqual(got.length);
    expect(false).assertEqual(got.some((r) => r.sourceUrl === 'https://b'));
  });

  it('prune_drops_keyword_when_all_results_become_stale', () => {
    const store = new SearchResultStore();
    store.put('only-b', [result('b', 'https://b')]);
    expect(1).assertEqual(store.pruneSources(['https://a']));
    expect(null).assertEqual(store.get('only-b'));
    expect(false).assertEqual(store.history().includes('only-b'));
  });

  it('prune_noop_when_all_sources_still_valid', () => {
    const store = new SearchResultStore();
    store.put('kw', [result('a', 'https://a')]);
    expect(0).assertEqual(store.pruneSources(['https://a']));
    expect(1).assertEqual(store.get('kw').length);
  });
});
