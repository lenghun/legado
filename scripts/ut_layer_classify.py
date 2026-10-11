import re

src = open('entry/src/ohosTest/ets/test/Ability.test.ets', encoding='utf-8').read()

# Hard device coupling: cannot run in Node without major mocking
markers_hard = ['TestContext', 'delegator', 'driver.', 'UiDriver', 'abilityDelegator',
                'featureAbility', 'AbilityContext', 'filesDir', 'fileIo', 'openSync',
                'ContentCache(', 'BookshelfManager(', 'BookSourceManager(', 'TTSManager(',
                'AVSessionManager(', 'LocalBookManager', 'BookSourceEngine(', 'SelfTest',
                'Storage(', 'Storage.get', 'Storage.set', 'LocalBookChapterStorage',
                'BookSourceE2E', 'http.createHttp', 'HttpClient', 'proxy']
# Soft coupling: hilog noise / await on pure async fns / singleton loggers — migratable after light stubbing
markers_soft = ['hilog', 'await ', 'FileLogger', 'on("']

idx = [(m.start(), m.group(1)) for m in re.finditer(r"describe\('(\w+)'", src)]
idx.append((len(src), 'END'))

pure, soft, hard = [], [], []
p = s = h = 0
for i in range(len(idx) - 1):
    name = idx[i][1]
    block = src[idx[i][0]:idx[i + 1][0]]
    its = len(re.findall(r"it\('", block))
    if any(m in block for m in markers_hard):
        hard.append((name, its)); h += its
    elif any(m in block for m in markers_soft):
        soft.append((name, its)); s += its
    else:
        pure.append((name, its)); p += its

total = p + s + h
print('PURE direct-migratable : %3d describes / %3d its (%.0f%%)' % (len(pure), p, 100.0 * p / total))
print('SOFT light-stub needed : %3d describes / %3d its (%.0f%%)' % (len(soft), s, 100.0 * s / total))
for n, c in soft: print('    ', n, c)
print('HARD device-coupled    : %3d describes / %3d its (%.0f%%)' % (len(hard), h, 100.0 * h / total))
