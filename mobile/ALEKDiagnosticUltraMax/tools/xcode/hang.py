#!/usr/bin/env python3
"""რას აკეთებს აპის მთავარი ნაკადი სიმულატორში: იღებს ნიმუშებს და ბეჭდავს, როცა ის დაკავებულია.
hang.py <წამი>"""
import os, re, subprocess, sys, tempfile, time

IDLE = ('mach_msg2_trap', 'mach_msg_trap', '__CFRunLoopServiceMachPort')


def threads(text):
    """ნაკადი → ყველაზე ხშირი გამოძახებების ჯაჭვი [(რაოდენობა, ფუნქცია, ბიბლიოთეკა)]"""
    out, name, depth = [], None, -1
    for l in text.splitlines():
        if re.match(r'^\s+\d+ Thread_', l): name = l.strip(); out.append((name, [])); depth = -1; continue
        if name is None: continue
        if l.startswith('Total number in stack'): break
        m = re.match(r'^([ +!:|]*)(\d+) (.+?)(?:  \(in (.+?)\).*)?$', l)
        if not m or len(m[1]) <= depth: depth = 10 ** 6; continue
        depth = len(m[1]); out[-1][1].append((int(m[2]), m[3][:120], m[4] or ''))
    return out


def run(*a, t=60):
    try: r = subprocess.run(a, capture_output=True, text=True, errors='replace', timeout=t); return r.stdout, r.stderr
    except subprocess.TimeoutExpired: return '', 'ვადა გავიდა'


def main(limit):
    begin, first, n = time.time(), None, 0
    say = lambda *a: print('HANG', *a, flush=True)
    while time.time() - begin < 2400:
        p = run('pgrep', '-f', r'CoreSimulator/Devices/.*ALEKDiagnostic\.app/ALEKDiagnostic')[0].split()
        if not p: time.sleep(0.5); continue
        if first is None: first = time.time(); say('აპი გაეშვა', p)
        if time.time() - first > limit: break
        n += 1; f = f'{tempfile.gettempdir()}/alek-{os.getpid()}-{n}.txt'; t = time.time()
        o, e = run('sudo', '-n', 'sample', p[-1], '1', '10', '-mayDie', '-file', f)
        text = run('sudo', '-n', 'cat', f)[0]
        top = [x.split(None, 1) for x in run('ps', '-Aro', 'pcpu,comm')[0].splitlines()[1:6]]
        head = f'{time.strftime("%H:%M:%S")} +{time.time() - first:.0f}წმ ნიმუში {time.time() - t:.1f}წმ ' + ', '.join(f'{x[0]}% {os.path.basename(x[1])}' for x in top if len(x) == 2)
        l = threads(text); m = next((c for h, c in l if 'com.apple.main-thread' in h), [])
        if not m: say(head, 'ვერ წაიკითხა', len(text), (e or o)[-300:].replace('\n', ' ')); time.sleep(1); continue
        if any(x in m[-1][1] for x in IDLE): say(head, 'თავისუფალია', m[-1][0], '/', m[0][0]); continue
        say(head, 'დაკავებულია', m[-1][0], '/', m[0][0])
        for c in m[-40:]: print('HANG    ', c[0], c[1], '|', c[2], flush=True)
        for h, c in l:
            a = [x for x in c if 'ALEK' in x[2] or 'Alek' in x[2]]
            if 'main-thread' not in h and a: print('HANG  ~ ', h[:70], '|', a[-1][1][:90], '|', c[-1][1][:60], flush=True)


if __name__ == '__main__': main(float(sys.argv[1]) if len(sys.argv) > 1 else 180)
