/**
 * Legado Rule Engine — Node.js unit test
 * Tests the rule engine extracted from bridge.html
 * Run: node test/legado-engine.test.js
 */

// ===== Extract rule engine from bridge.html =====
// We load bridge.html and extract the _legadoEngine and _executeLegadoSource

const fs = require('fs');
const path = require('path');

// Read bridge.html
const html = fs.readFileSync(path.join(__dirname, '../app/entry/src/main/resources/rawfile/bridge.html'), 'utf8');

// Extract the script content
const scriptMatch = html.match(/<script>([\s\S]*?)<\/script>/);
const script = scriptMatch[1];

// Mock the legado API and DOM for Node.js
global.legado = {
  http: {
    get: async (url, headers) => {
      // Return mock HTML for testing
      if (url.includes('search')) {
        return '<div class="searchresult"><a href="/book/123">斗破苍穹</a><span class="author">天蚕土豆</span></div>';
      }
      if (url.includes('book/123')) {
        return '<html><head><meta property="og:novel:book_name" content="斗破苍穹"><meta property="og:novel:author" content="天蚕土豆"><meta property="og:novel:latest_chapter_name" content="第1600章"></head><body><div class="info"><li><a href="/chapter/1">第一章</a></li><li><a href="/chapter/2">第二章</a></li></div></body></html>';
      }
      if (url.includes('chapter/1')) {
        return '<div id="content">这是第一章的正文内容。</div>';
      }
      return '';
    },
    post: async (url, body, headers) => {
      return global.legado.http.get(url, headers);
    },
  },
  dom: {
    parse: (html) => {
      const { JSDOM } = require('jsdom');
      return new JSDOM(html).window.document;
    },
  },
};

// Mock document for DOMParser
if (typeof global.DOMParser === 'undefined') {
  try {
    const { JSDOM } = require('jsdom');
    global.DOMParser = class {
      parseFromString(html, type) {
        return new JSDOM(html).window.document;
      }
    };
    global.document = new JSDOM('<html><body></body></html>').window.document;
    global.NodeFilter = new JSDOM('<html></html>').window.NodeFilter;
    global.URL = require('url').URL;
    global.window = global;
  } catch (e) {
    console.log('jsdom not available, skipping DOM tests');
    console.log('Install: npm install jsdom');
    process.exit(0);
  }
}

// Eval the bridge.html script to get the engine
eval(script);

// Override legado.http AFTER eval (bridge.html sets _bridge which uses iframes)
window.legado.http = {
  get: async (url, headers) => {
    if (url.includes('search') || url.includes('api-search')) {
      return '<div class="searchresult"><a href="/book/123">斗破苍穹</a><span class="author">天蚕土豆</span><span class="lastchapter">第1600章</span></div>';
    }
    if (url.includes('book/123')) {
      return '<html><head><meta property="og:novel:book_name" content="斗破苍穹"><meta property="og:novel:author" content="天蚕土豆"><meta property="og:novel:latest_chapter_name" content="第1600章"></head><body><div class="info"><ul id="list"><li><a href="/chapter/1">第一章 陨落的天才</a></li><li><a href="/chapter/2">第二章 斗气大陆</a></li></ul></div></body></html>';
    }
    if (url.includes('chapter/1')) {
      return '<div id="content"><p>这是第一章的正文内容。萧炎坐在床上。</p><p>斗气大陆，西北。</p></div>';
    }
    return '';
  },
  post: async (url, body, headers) => {
    return window.legado.http.get(url, headers);
  },
};

// ===== Test Cases =====

const tests = [];
let passed = 0;
let failed = 0;

function test(name, fn) {
  tests.push({ name, fn });
}

function assert(condition, message) {
  if (!condition) throw new Error('Assert failed: ' + message);
}

// Test 1: Rule engine exists
test('Rule engine loaded', () => {
  assert(typeof window._legadoEngine === 'object', '_legadoEngine should exist');
  assert(typeof window._legadoEngine.applyRule === 'function', 'applyRule should be a function');
  assert(typeof window._legadoEngine.fullUrl === 'function', 'fullUrl should be a function');
});

// Test 2: fullUrl
test('fullUrl - relative to absolute', () => {
  const engine = window._legadoEngine;
  assert(engine.fullUrl('https://example.com', '/path') === 'https://example.com/path', '/path → absolute');
  assert(engine.fullUrl('https://example.com', 'https://other.com') === 'https://other.com', 'already absolute');
  assert(engine.fullUrl('https://example.com', '') === '', 'empty returns empty');
});

// Test 3: applyRule - CSS selector
test('applyRule - CSS class selector', () => {
  const { JSDOM } = require('jsdom');
  const doc = new JSDOM('<div class="title">Hello</div>').window.document;
  const engine = window._legadoEngine;
  const result = engine.applyRule(doc, 'class.title@text');
  assert(result === 'Hello', 'class.title@text should return "Hello", got: ' + result);
});

// Test 4: applyRule - ||  OR operator
test('applyRule - OR operator ||', () => {
  const { JSDOM } = require('jsdom');
  const doc = new JSDOM('<div class="b">B value</div>').window.document;
  const engine = window._legadoEngine;
  const result = engine.applyRule(doc, 'class.a@text||class.b@text');
  assert(result === 'B value', 'OR should fallback to .b, got: ' + result);
});

// Test 5: applyRule - && AND operator
test('applyRule - AND operator &&', () => {
  const { JSDOM } = require('jsdom');
  const doc = new JSDOM('<div class="a">AAA</div><div class="b">BBB</div>').window.document;
  const engine = window._legadoEngine;
  const result = engine.applyRule(doc, 'class.a@text&&class.b@text');
  assert(result === 'AAA\nBBB', 'AND should concat with newline, got: ' + result);
});

// Test 6: applyRule - regex replacement ##
test('applyRule - regex replacement', () => {
  const { JSDOM } = require('jsdom');
  const doc = new JSDOM('<div class="title">第123章 标题</div>').window.document;
  const engine = window._legadoEngine;
  const result = engine.applyRule(doc, 'class.title@text##第\\d+章 ');
  assert(result === '标题', 'regex should remove prefix, got: ' + result);
});

// Test 7: applyRule - JSONPath
test('applyRule - JSONPath $.field', () => {
  const engine = window._legadoEngine;
  const obj = { data: { name: 'Test', author: 'Author' } };
  assert(engine.applyRule(obj, '$.data.name') === 'Test', '$.data.name');
  assert(engine.applyRule(obj, '$.data.author') === 'Author', '$.data.author');
});

// Test 8: parseSearchUrl
test('parseSearchUrl - POST with body', () => {
  const engine = window._legadoEngine;
  // Access internal function via execute context
  // We test via a mock source
  const source = {
    bookSourceUrl: 'https://example.com',
    searchUrl: '/search.php,{"method":"POST","body":"key={{key}}&page={{page}}"}',
    ruleSearch: {
      bookList: '.searchresult',
      name: 'a@text',
      author: '.author@text',
      bookUrl: 'a@href',
    },
    ruleBookInfo: {},
    ruleToc: {},
    ruleContent: {},
  };
  // Test the search flow
  return window._executeLegadoSource(JSON.stringify(source), 'search', JSON.stringify(['斗破苍穹', 1]))
    .then(result => {
      const books = JSON.parse(result);
      assert(books.length > 0, 'should find at least 1 book');
      assert(books[0].name === '斗破苍穹', 'book name should be 斗破苍穹');
    });
});

// Test 9: bookInfo
test('bookInfo - parse detail page', () => {
  const source = {
    bookSourceUrl: 'https://example.com',
    searchUrl: '',
    ruleSearch: {},
    ruleBookInfo: {
      name: '[property="og:novel:book_name"]@content',
      author: '[property="og:novel:author"]@content',
      lastChapter: '[property="og:novel:latest_chapter_name"]@content',
    },
    ruleToc: {},
    ruleContent: {},
  };
  return window._executeLegadoSource(JSON.stringify(source), 'bookInfo', JSON.stringify(['https://example.com/book/123']))
    .then(result => {
      const info = JSON.parse(result);
      assert(info.name === '斗破苍穹', 'name should be 斗破苍穹, got: ' + info.name);
      assert(info.author === '天蚕土豆', 'author should be 天蚕土豆, got: ' + info.author);
    });
});

// Test 10: chapterContent
test('chapterContent - extract text', () => {
  const source = {
    bookSourceUrl: 'https://example.com',
    searchUrl: '',
    ruleSearch: {},
    ruleBookInfo: {},
    ruleToc: {},
    ruleContent: { content: '#content@text' },
  };
  return window._executeLegadoSource(JSON.stringify(source), 'chapterContent', JSON.stringify(['https://example.com/chapter/1']))
    .then(result => {
      const content = JSON.parse(result);
      assert(content.includes('第一章的正文内容'), 'should contain chapter text, got: ' + content);
    });
});

// Run tests
async function run() {
  console.log('=== Legado Rule Engine Tests ===\n');
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  ✓ ${t.name}`);
      passed++;
    } catch (e) {
      console.log(`  ✗ ${t.name}`);
      console.log(`    ${e.message}`);
      failed++;
    }
  }
  console.log(`\n=== Results: ${passed} passed, ${failed} failed ===`);
  process.exit(failed > 0 ? 1 : 0);
}

run();
