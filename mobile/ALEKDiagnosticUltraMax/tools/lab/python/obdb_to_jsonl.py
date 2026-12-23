#!/usr/bin/env python3
"""OBDb-ის რეალური ჩანაწერები (tests/test_cases/<წელი>/commands/*.yaml) → JSONL.
გამოყენება: python3 -I obdb_to_jsonl.py <obdb-საქაღალდე> <გამომავალი.jsonl>"""
import json, os, re, sys
from multiprocessing import Pool
import yaml
L = getattr(yaml, 'CSafeLoader', yaml.SafeLoader)

def one(a):
    repo, year, path = a
    try:
        d = yaml.load(open(path, encoding='utf-8'), Loader=L)
    except Exception as e:
        return [json.dumps({'repo': repo, 'bad': str(e)[:80]})]
    out = []
    for t in (d or {}).get('test_cases') or []:
        ev = t.get('expected_values')
        out.append(json.dumps({'repo': repo, 'year': int(year), 'cmd': str(d.get('command_id')), 'rx': str(t.get('response') or ''), 'exp': ev if isinstance(ev, dict) else {}}, ensure_ascii=False, separators=(',', ':'), default=str))
    return out

def main():
    src, dst = sys.argv[1:3]
    jobs = []
    for repo in sorted(os.listdir(src)):
        b = os.path.join(src, repo, 'tests', 'test_cases')
        if not os.path.isdir(b): continue
        for y in sorted(os.listdir(b)):
            c = os.path.join(b, y, 'commands')
            if y.isdigit() and os.path.isdir(c):
                jobs += [(repo, y, os.path.join(c, f)) for f in sorted(os.listdir(c)) if f.endswith('.yaml')]
    n = 0
    with Pool() as p, open(dst, 'w', encoding='utf-8') as o:
        for r in p.imap(one, jobs, chunksize=200):
            for l in r: o.write(l + '\n'); n += 1
    print(len(jobs), 'files', n, 'cases')
main()
