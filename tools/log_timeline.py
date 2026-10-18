#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""log_timeline.py — 真机日志→播放状态时间线分析(锁屏停顿定位工具)

用法: python log_timeline.py app_YYYYMMDD.log [--report out.md]
解析 [ST]/[EV] 结构化事件行 + 兜底识别旧格式散文行(心跳/REPLAY/foreground)。
输出: 状态时间线表 + 异常检测(冻结窗/悬空暂停/心跳缺口)。
"""
import io, re, sys, argparse
from datetime import datetime, timedelta

TS_RE = re.compile(r'^(\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?)')
ST_RE = re.compile(
    r'\[ST\]\s*(\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?)\s*\|\s*(\w+|\?)\s*→\s*(\w+)\s*\|\s*'
    r'src=(\w+)\s+cause=([\w.]+)\s*\|\s*(.*)$')
EV_RE = re.compile(r'\[EV\]\s*(\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?)\s*\|\s*([\w.]+)\s*\|\s*(.*)$')

# 旧格式兜底(结构化落地前的日志也能出时间线)
# 心跳=checkSessionAlive周期行(15s一拍); [STATE]为既有状态标记,同时纳入ST时间线
LEGACY = {
    'heartbeat': re.compile(r'checkSessionAlive'),
    'state': re.compile(r'\[STATE\]\s*(\w+)→(\w+)'),
    'replay': re.compile(r'REPLAY_interrupted'),
    'fg': re.compile(r'onForeground'),
    'bg': re.compile(r'onBackground'),
    'duck': re.compile(r'hintType=4|interrupt DUCK|audioInterrupt DUCK', re.I),
    'unduck': re.compile(r'hintType=5|interrupt UNDUCK|audioInterrupt UNDUCK', re.I),
    'focus_pause': re.compile(r'hintType=[123]|interrupt PAUSE', re.I),
    'suspend': re.compile(r'continuousTaskSuspend.*reason|taskSuspend', re.I),
    'mem': re.compile(r'\[mem\] rss=(\d+)KB'),
}

def parse_ts(s):
    s = s[:8] if len(s) >= 8 else s
    for fmt in ('%H:%M:%S.%f', '%H:%M:%S'):
        try:
            return datetime.strptime(s, fmt)
        except ValueError:
            continue
    return None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('logfile')
    ap.add_argument('--report')
    ap.add_argument('--freeze-gap', type=float, default=18.0,
                    help='心跳缺口秒数阈值(默认18s: 心跳周期15s,>18s判冻结窗)')
    args = ap.parse_args()

    lines = io.open(args.logfile, encoding='utf-8', errors='replace').read().splitlines()
    events = []          # (ts, kind, detail)
    st_rows = []         # 结构化ST
    last_heartbeat = None
    freezes = []         # (start_ts, gap_s)

    for ln in lines:
        m = ST_RE.search(ln)
        if m:
            ts = parse_ts(m.group(1))
            st_rows.append((m.group(1), m.group(2), m.group(3), m.group(4), m.group(5), m.group(6)))
            if ts: events.append((ts, 'ST', ln.strip()[:150]))
            continue
        m = EV_RE.search(ln)
        if m:
            ts = parse_ts(m.group(1))
            if m.group(2) == 'heartbeat':
                if ts and last_heartbeat:
                    gap = (ts - last_heartbeat).total_seconds()
                    if gap > args.freeze_gap:
                        freezes.append((last_heartbeat.strftime('%H:%M:%S'), gap, 'heartbeat_gap'))
                if ts: last_heartbeat = ts
            if ts: events.append((ts, 'EV', ln.strip()[:150]))
            continue
        # 旧格式兜底
        tm = TS_RE.match(ln)
        ts = parse_ts(tm.group(1)) if tm else None
        # [STATE]行→ST时间线(既有格式复用)
        sm = LEGACY['state'].search(ln)
        if sm and ts:
            events.append((ts, 'ST', '[STATE] %s→%s %s' % (sm.group(1), sm.group(2), ln.strip()[-60:])))
        for kind, rx in LEGACY.items():
            if kind == 'state':
                continue
            if rx.search(ln):
                if kind == 'heartbeat':
                    if ts:
                        if last_heartbeat:
                            gap = (ts - last_heartbeat).total_seconds()
                            if gap > args.freeze_gap:
                                freezes.append((last_heartbeat.strftime('%H:%M:%S'), gap, 'legacy_heartbeat'))
                        last_heartbeat = ts
                if ts: events.append((ts, kind, ln.strip()[:150]))
                break

    events.sort(key=lambda e: e[0])
    out = []
    out.append('# 状态时间线报告: %s' % args.logfile)
    out.append('')
    out.append('## 概览')
    out.append('- 结构化ST事件: %d' % len(st_rows))
    out.append('- EV事件: %d' % sum(1 for e in events if e[1] == 'EV'))
    out.append('- 检出疑似冻结窗: %d' % len(freezes))
    out.append('')
    if st_rows:
        out.append('## 状态变迁表 (ST)')
        out.append('| 时间 | from→to | src | cause | 上下文 |')
        out.append('|---|---|---|---|---|')
        for t, f, to, src, cause, ctx in st_rows:
            out.append('| %s | %s→%s | %s | %s | %s |' % (t, f, to, src, cause, ctx[:80]))
        out.append('')
    if freezes:
        out.append('## ⚠️ 疑似冻结窗 (心跳缺口>%.0fs)' % args.freeze_gap)
        out.append('| 缺口起点 | 缺口时长 | 类型 |')
        out.append('|---|---|---|')
        for start, gap, kind in freezes:
            out.append('| %s | %.1fs | %s |' % (start, gap, kind))
        out.append('')
        out.append('冻结窗前后事件上下文:')
        for start, gap, kind in freezes:
            out.append('- **%s 起 %.0fs 缺口**:' % (start, gap))
            t0 = parse_ts(start) or datetime.min
            for ts, kind_, detail in events:
                if abs((ts - t0).total_seconds()) <= gap + 5:
                    out.append('  - `%s` %s' % (ts.strftime('%H:%M:%S'), detail))
        out.append('')
    # 悬空检测: PAUSED/SUSPENDED后无恢复
    out.append('## 悬空检测')
    dangling = []
    prev_to = None
    prev_t = None
    for t, f, to, src, cause, ctx in st_rows:
        if prev_to in ('PAUSED_USER', 'PAUSED_SYSTEM', 'SUSPENDED') and to not in ('PLAYING', 'DUCKED', 'IDLE'):
            dangling.append((prev_t, prev_to))
        prev_to, prev_t = to, t
    if dangling:
        for t, st in dangling:
            out.append('- ⚠️ %s 进入%s后未见恢复事件' % (t, st))
    else:
        out.append('- 无悬空(所有暂停/挂起均有对应恢复或结束)')
    out.append('')

    report = '\n'.join(out)
    print(report)
    if args.report:
        io.open(args.report, 'w', encoding='utf-8').write(report)
        print('[已存] %s' % args.report)

if __name__ == '__main__':
    main()
