#!/usr/bin/env python3
"""ნაწილების გაერთიანება: python3 -I merge_recordings.py out.json part0.json part1.json …"""
import json, sys
o = {'total': {}, 'vehicles': {}, 'failures': {}}
for f in sys.argv[2:]:
    d = json.load(open(f))
    for k, v in d['total'].items(): o['total'][k] = o['total'].get(k, 0) + v
    o['vehicles'].update(d['vehicles'])
    for k, v in d['failures'].items(): o['failures'].setdefault(k, []).extend(v)
json.dump(o, open(sys.argv[1], 'w'), ensure_ascii=False, indent=1, sort_keys=True)
t = o['total']; print(t); print('გავიდა %.4f%%' % (100 * t['passed'] / t['values']))
for k, v in o['failures'].items():
    print('##', k, len(v)); seen = set()
    for x in v:
        s = ' '.join(x.split(' ')[0:4:3]) + x.split(' ')[2]
        if s in seen: continue
        seen.add(s); print('  ', x[:330])
        if len(seen) > 24: break
