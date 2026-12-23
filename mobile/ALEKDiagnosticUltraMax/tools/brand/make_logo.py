"""ALEK DIAGNOSTIC-ის ლოგო: ერთი წყარო, ყველა ვერსია. make_logo.py <გამომავალი საქაღალდე>
მანქანის კონტური მიკროსქემის ბილიკივითაა დახაზული, ბორბლებს შორის კი დიაგნოსტიკური სიგნალი გადის."""
import os, sys
BLUE, GREEN = ('#7FD8FF', '#2E9BFF'), ('#3DF2A0', '#12C46F')
CAR = 'M190 664 H160 Q124 664 124 628 V572 Q124 536 158 526 L262 494 L366 388 Q388 366 420 366 H574 Q606 366 632 386 L764 490 L858 512 Q900 522 900 564 V628 Q900 664 864 664 H836'
PULSE = 'M404 664 H452 L494 548 L548 756 L586 664 H622'
WINDOW = 'M352 500 L410 442 H578 L646 500'
def mark(blue, green, accent, w=38, wheel=None, sc=1, ty=0):
    wheel = wheel or blue
    t = f'''<g fill="none" stroke-linecap="round" stroke-linejoin="round" stroke-width="{w}">
<path d="{CAR}" stroke="{blue}"/>
<circle cx="296" cy="664" r="68" stroke="{wheel}"/><circle cx="730" cy="664" r="68" stroke="{wheel}"/>
<path d="{PULSE}" stroke="{green}"/>
<path d="{WINDOW}" stroke="{accent}" stroke-width="{w*.6:.0f}"/>
<g stroke="{green}" stroke-width="{w*.6:.0f}"><circle cx="336" cy="516" r="21"/><circle cx="662" cy="516" r="21"/></g>
</g>'''
    return f'<g transform="translate({512-512*sc:.1f} {512-545*sc+ty:.1f}) scale({sc})">{t}</g>'
def svg(body, defs='', bg='', size=1024, h=None): return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{h or size}" viewBox="0 0 {size} {h or size}"><title>ALEK DIAGNOSTIC</title><defs>{defs}</defs>{bg}{body}</svg>\n'
def grad(i, c, u='userSpaceOnUse'): return f'<linearGradient id="{i}" gradientUnits="{u}" x1="150" y1="250" x2="878" y2="740"><stop stop-color="{c[0]}"/><stop offset="1" stop-color="{c[1]}"/></linearGradient>'
G = grad('b', BLUE) + grad('g', GREEN)
DARKBG = '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#2A3037"/><stop offset="1" stop-color="#101316"/></linearGradient>'
LIGHTBG = '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#FFFFFF"/><stop offset="1" stop-color="#E6EBF0"/></linearGradient>'
RECT = '<rect width="1024" height="1024" fill="url(#bg)"/>'
BD, GD = ('#1E8FE8', '#0A62C4'), ('#0FB56A', '#07824A')
out = {
    'icon-dark.svg': svg(mark('url(#b)', 'url(#g)', '#5B6B7A', sc=1.02), G + DARKBG, RECT),
    'icon-light.svg': svg(mark('url(#b)', 'url(#g)', '#9FB0C0', sc=1.02), grad('b', BD) + grad('g', GD) + LIGHTBG, RECT),
    'icon-tinted.svg': svg(mark('#FFFFFF', '#BFBFBF', '#7A7A7A', sc=1.02), '', '<rect width="1024" height="1024" fill="#000"/>'),
    'mark-for-dark.svg': svg(mark('url(#b)', 'url(#g)', '#6B7C8C', sc=1.12), G),
    'mark-for-light.svg': svg(mark('url(#b)', 'url(#g)', '#8FA1B2', sc=1.12), grad('b', BD) + grad('g', GD)),
}
if __name__ == '__main__':
    o = sys.argv[1]; os.makedirs(o, exist_ok=True)
    for k, v in out.items(): open(os.path.join(o, k), 'w').write(v)
