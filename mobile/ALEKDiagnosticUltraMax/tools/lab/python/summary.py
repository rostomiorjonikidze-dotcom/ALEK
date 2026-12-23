import json, sys, collections
g = collections.defaultdict(lambda: [0, 0]); bad = []; cmds = inj = mods = 0; makes = set(); models = set(); skipped = 0
for l in sys.stdin:
    o = json.loads(l)
    if 'გამოტოვებული' in o['group'] or not o['group'].startswith('დასკვნ') and o['passed'] and o['faults'] and o['commands'] == 0 and o['group'] != 'უარყოფითი კონტროლი': skipped += 1; continue   # შესამოწმებელი არაფერი იყო: გავლილად არ ითვლება
    g[o['group']][0] += o['passed']; g[o['group']][1] += 1; cmds += o['commands']; inj += o['injected']; mods += o['modules']; makes.add(o['make']); models.add((o['make'], o['model']))
    if not o['passed']: bad.append(o)
for k, v in sorted(g.items()): print(f'{k}: {v[0]}/{v[1]}')
print('სულ', sum(v[1] for v in g.values()), 'გავიდა', sum(v[0] for v in g.values()), 'მარკა', len(makes), 'მოდელი', len(models), 'ELM ბრძანება', cmds, 'ჩანერგილი ხარვეზი', inj, 'გამოტოვებული', skipped)
seen = collections.Counter()
for o in bad:
    if seen[o['group']] < 6:
        seen[o['group']] += 1; print('✗', o['id'], '|', o['adapter'], '|', o['proto'], '|', ' ;; '.join(o['problems'][:3])[:330])
json.dump({'groups': {k: {'passed': v[0], 'total': v[1]} for k, v in g.items()}, 'makes': len(makes), 'models': len(models), 'commands': cmds, 'injectedFaults': inj, 'modules': mods, 'skipped': skipped, 'failures': bad[:500]}, open(sys.argv[1], 'w'), ensure_ascii=False, indent=1)
