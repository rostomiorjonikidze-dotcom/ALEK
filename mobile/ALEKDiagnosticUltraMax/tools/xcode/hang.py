#!/usr/bin/env python3
"""რას აკეთებს აპის მთავარი ნაკადი სიმულატორში: ყოველ წამს იღებს ნიმუშს და ბეჭდავს, როცა ის დაკავებულია.
hang.py <წამი>"""
import os, re, subprocess, sys, tempfile, time

limit = float(sys.argv[1]) if len(sys.argv) > 1 else 180
idle = ('mach_msg2_trap', 'mach_msg_trap', '__CFRunLoopServiceMachPort')
start, last = time.time(), None
f = tempfile.mktemp()
def pid():
    r = subprocess.run(['pgrep', '-f', r'CoreSimulator/Devices/.*ALEKDiagnostic\.app/ALEKDiagnostic'], capture_output=True, text=True).stdout.split()
    return r[0] if r else None
while time.time() - start < limit * 6:
    p = pid()
    if not p: time.sleep(0.5); continue
    if last is None: last = time.time(); print('HANG აპი გაეშვა', p, flush=True)
    if time.time() - last > limit: break
    t = time.time()
    subprocess.run(['sudo', 'sample', p, '1', '10', '-mayDie', '-file', f], capture_output=True)
    try: text = open(f, encoding='utf-8', errors='replace').read()
    except OSError: continue
    chain, depth, on = [], -1, False
    for l in text.splitlines():
        if not on:
            if 'com.apple.main-thread' in l: on = True
            continue
        m = re.match(r'^([ +!:|]*)(\d+) (.+?)(?:  \(in (.+?)\).*)?$', l)
        if not m or len(m[1]) <= depth: break
        depth = len(m[1]); chain.append((int(m[2]), m[3][:110], m[4] or ''))
    stamp = f'{time.strftime("%H:%M:%S")} +{time.time() - last:.0f}წმ, ნიმუში {time.time() - t:.1f}წმ, დატვირთვა {os.getloadavg()[0]:.1f}'
    if not chain: print('HANG', stamp, 'ნაკადი ვერ მოიძებნა', len(text), flush=True)
    elif any(x in chain[-1][1] for x in idle): print('HANG', stamp, 'თავისუფალია', chain[-1][0], '/', chain[0][0], flush=True)
    else:
        print('HANG', stamp, 'დაკავებულია', chain[-1][0], '/', chain[0][0], flush=True)
        for c in chain[-34:]: print('HANG    ', c[0], c[1], '|', c[2], flush=True)
