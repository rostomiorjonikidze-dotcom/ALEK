"""stage/psa.json (PSA-RE, Apache-2.0) -> data/psa_diag.csv: კვანძის სტანდარტული დიაგნოსტიკური მისამართი არქიტექტურის მიხედვით.
არქიტექტურის ვარიანტი მშობლის კვანძებს იღებს და მხოლოდ შეცვლილს წერს თავიდან (PSA-RE README, „parent“)."""
import csv, json, os, sys


def chain(arch, a):
    out = []
    while a in arch and a not in out:
        out.append(a)
        p = arch[a]['parent']
        a = f"{a.split('.')[0]}.{p}" if p else None
    return out


if __name__ == '__main__':
    P = json.load(open(sys.argv[1], encoding='utf-8'))
    H = os.path.dirname(os.path.abspath(__file__)) + '/data/'
    n = 0
    with open(H + 'psa_diag.csv', 'w', encoding='utf-8', newline='') as f, open(H + 'psa_arch.csv', 'w', encoding='utf-8', newline='') as g:
        w, v = csv.writer(f, lineterminator='\n'), csv.writer(g, lineterminator='\n')
        w.writerow(['arch', 'node', 'req', 'resp', 'name'])
        v.writerow(['arch', 'ancestor'])
        for a in sorted(P['arch']):
            c, seen = chain(P['arch'], a), set()
            v.writerows((a, x) for x in c)
            for x in c:
                for node, d in sorted(P['nodes'].get(x, {}).items()):
                    if d.get('diag') and node not in seen:
                        seen.add(node)
                        w.writerow([a, node, f"{d['diag']['request_id']:X}", f"{d['diag']['response_id']:X}", d['name']])
                        n += 1
    print(n)
