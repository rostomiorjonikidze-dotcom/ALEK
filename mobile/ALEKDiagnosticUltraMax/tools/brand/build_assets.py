"""ლოგოს, ხატულების, გაშვების ეკრანისა და ილუსტრაციების აწყობა.
build_assets.py — საჭიროა fonttools, pillow, node+playwright. შრიფტი: Inter (SIL OFL 1.1), ტექსტი კონტურებად არის გადაყვანილი."""
import base64, json, os, shutil, subprocess, sys, tempfile
from PIL import Image
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
import make_logo as L, make_cars as C
R = os.path.abspath(os.path.join(os.path.dirname(__file__), '../..')); BR = R + '/Brand'; XC = R + '/App/Resources/Assets.xcassets'; T = tempfile.mkdtemp()
os.makedirs(BR, exist_ok=True); shutil.rmtree(XC, ignore_errors=True); os.makedirs(XC)
for k, v in L.out.items(): open(f'{BR}/{k}', 'w').write(v)
F = '/usr/share/fonts/opentype/inter/Inter-%s.otf'

def text(s, weight, size, x, y, fill, track=0):
    f = TTFont(F % weight); g = f.getGlyphSet(); cm = f.getBestCmap(); k = size / f['head'].unitsPerEm; o = ''
    for ch in s:
        n = cm[ord(ch)]; p = SVGPathPen(g); g[n].draw(p); o += f'<path transform="translate({x:.1f} {y}) scale({k:.5f} {-k:.5f})" d="{p.getCommands()}"/>'; x += g[n].width * k + track
    return f'<g fill="{fill}">{o}</g>', x

def lockup(dark):
    a, x = text('ALEK', 'ExtraBold', 250, 1010, 500, '#FFFFFF' if dark else '#14181C', 4); b, x2 = text('DIAGNOSTIC', 'Medium', 126, 1018, 672, '#7FD8FF' if dark else '#0A62C4', 14)
    w = int(max(x, x2)) + 60; d = L.G if dark else L.grad('b', L.BD) + L.grad('g', L.GD)
    m = L.mark('url(#b)', 'url(#g)', '#6B7C8C' if dark else '#8FA1B2', sc=1.12)
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="1024" viewBox="0 0 {w} 1024"><title>ALEK DIAGNOSTIC</title><defs>{d}</defs>{m}{a}{b}</svg>\n', w

jobs = []
def job(svg, png, w, h=None, alpha=False): jobs.append({'svg': svg, 'png': png, 'w': w, 'h': h or w, 'alpha': alpha})
for n in ('dark', 'light', 'tinted'): job(f'{BR}/icon-{n}.svg', f'{BR}/ALEK-icon-{n}-1024.png', 1024)
for n in ('dark', 'light'):
    s, w = lockup(n == 'dark'); open(f'{BR}/logo-for-{n}.svg', 'w').write(s); job(f'{BR}/logo-for-{n}.svg', f'{BR}/ALEK-logo-for-{n}.png', w, 1024, True)
    job(f'{BR}/mark-for-{n}.svg', f'{T}/mark-{n}.png', 660, alpha=True)
for k in C.B: open(f'{BR}/car-{k}.svg', 'w').write(C.car(k)); job(f'{BR}/car-{k}.svg', f'{T}/car-{k}.png', 1200, 480, True)
json.dump(jobs, open(T + '/j.json', 'w')); subprocess.check_call(['node', os.path.dirname(os.path.abspath(__file__)) + '/render.cjs', T + '/j.json'])
INFO = {'author': 'xcode', 'version': 1}
def contents(d, **k): os.makedirs(f'{XC}/{d}', exist_ok=True); json.dump({**k, 'info': INFO}, open(f'{XC}/{d}/Contents.json' if d else f'{XC}/Contents.json', 'w'), indent=1)
contents('')
rgb = lambda a, b: Image.open(a).convert('RGB').save(b, optimize=True)
for n in ('dark', 'light', 'tinted'): rgb(f'{BR}/ALEK-icon-{n}-1024.png', f'{BR}/ALEK-icon-{n}-1024.png')
AP = lambda v: [{'appearance': 'luminosity', 'value': v}]
def icon(name, any_):
    contents(name + '.appiconset', images=[{'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}, {'appearances': AP('dark'), 'filename': 'dark.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}, {'appearances': AP('tinted'), 'filename': 'tinted.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}])
    for f, s in (('icon', any_), ('dark', 'dark'), ('tinted', 'tinted')): shutil.copy(f'{BR}/ALEK-icon-{s}-1024.png', f'{XC}/{name}.appiconset/{f}.png')
icon('AppIcon', 'dark'); icon('AppIconLight', 'light')
def image(name, light, dark=None, pt=None):
    im = []
    for a, p in (('', light), ('-dark', dark)):
        if not p: continue
        i = Image.open(p).convert('RGBA'); os.makedirs(f'{XC}/{name}.imageset', exist_ok=True)
        for s in (2, 3):
            f = f'{name}{a}@{s}x.png'; j = i.resize((round(i.width * s / 3), round(i.height * s / 3)), Image.LANCZOS) if s != 3 else i
            j.quantize(255, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.FLOYDSTEINBERG).save(f'{XC}/{name}.imageset/{f}', optimize=True) if name.startswith('Car') else j.save(f'{XC}/{name}.imageset/{f}', optimize=True)
            im.append({'filename': f, 'idiom': 'universal', 'scale': f'{s}x', **({'appearances': AP('dark')} if a else {})})
    contents(name + '.imageset', images=im)
image('Mark', f'{T}/mark-light.png', f'{T}/mark-dark.png'); image('LaunchLogo', f'{T}/mark-light.png', f'{T}/mark-dark.png')
for k in C.B: image('Car' + k.capitalize(), f'{T}/car-{k}.png')
def color(name, light, dark):
    h = lambda c: {'color-space': 'srgb', 'components': {'red': f'0x{c[1:3]}', 'green': f'0x{c[3:5]}', 'blue': f'0x{c[5:7]}', 'alpha': '1.000'}}
    contents(name + '.colorset', colors=[{'color': h(light), 'idiom': 'universal'}, {'appearances': AP('dark'), 'color': h(dark), 'idiom': 'universal'}])
color('AccentColor', '#0A6FD6', '#4DB2FF'); color('LaunchBackground', '#F2F4F7', '#0E1114')
color('Page', '#F2F4F7', '#0E1114'); color('Card', '#FFFFFF', '#1A1F24'); color('CardRaised', '#EAEEF3', '#262C33')
color('HealthOK', '#1B9A5B', '#34D17F'); color('HealthWarning', '#C98700', '#FFC02E'); color('HealthFault', '#D3302F', '#FF5E57'); color('HealthUnknown', '#8A95A0', '#7C8792')
shutil.rmtree(T)
