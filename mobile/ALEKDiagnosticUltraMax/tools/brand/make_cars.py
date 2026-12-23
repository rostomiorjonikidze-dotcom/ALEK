"""აპის საკუთარი ავტომობილის ილუსტრაციები (გვერდხედი, კუზოვის ტიპის მიხედვით). კონკრეტული მწარმოებლის დიზაინს არ იმეორებს."""
import math, os, sys
W, H, G = 1000, 400, 356   # მასშტაბი ≈196 პიქსელი მეტრზე: სიგრძე, სიმაღლე და ბორბალი ნამდვილ პროპორციებშია
#        L   R   x1  x2  r  belt roof xr  xr2 xf2 xf  hood  კარის ხაზები
B = {
 'sedan': (40, 960, 228, 790, 67, 182, 76, 150, 345, 560, 730, 214, (450, 612)),
 'hatch': (88, 912, 240, 750, 67, 180, 70, 116, 236, 545, 704, 212, (430, 590)),
 'wagon': (45, 955, 230, 784, 67, 180, 70, 74, 150, 560, 728, 214, (445, 608)),
 'suv':   (70, 930, 242, 762, 73, 156, 46, 100, 196, 572, 728, 184, (445, 606)),
 'coupe': (50, 950, 236, 784, 69, 194, 102, 108, 400, 556, 738, 222, (585,)),
 'city':  (190, 810, 296, 702, 64, 174, 62, 212, 300, 556, 694, 206, (572,)),
 'van':   (50, 950, 212, 786, 65, 170, 28, 80, 88, 700, 838, 208, (475, 668)),
}
def body(k):
    L, R, x1, x2, r, b, t, xr, xr2, xf2, xf, h, _ = B[k]; ra = r + 11; s = G - 30
    return (f'M{L+16} {s} Q{L} {s} {L} {s-22} L{L+2} {b+34} Q{L+4} {b+8} {L+26} {b+2} L{xr} {b-6} C{xr+(xr2-xr)*.42:.0f} {b-(b-t)*.62:.0f} {xr2-(xr2-xr)*.38:.0f} {t+4} {xr2} {t} '
            f'C{xr2+(xf2-xr2)*.33:.0f} {t-9} {xf2-(xf2-xr2)*.33:.0f} {t-9} {xf2} {t} C{xf2+(xf-xf2)*.42:.0f} {t+6} {xf-(xf-xf2)*.3:.0f} {b-(b-t)*.4:.0f} {xf} {b-2} '
            f'C{xf+(R-xf)*.4:.0f} {b+2} {R-44} {h-14} {R-22} {h+8} Q{R-2} {h+22} {R} {h+54} L{R} {s-20} Q{R} {s} {R-20} {s} '
            f'L{x2+ra} {s} A{ra} {ra} 0 0 0 {x2-ra} {s} L{x1+ra} {s} A{ra} {ra} 0 0 0 {x1-ra} {s} Z')
def glass(k):
    L, R, x1, x2, r, b, t, xr, xr2, xf2, xf, h, _ = B[k]; q = b - 8; u = t + 15; xr, xr2 = (478, 478) if k == 'van' else (xr, xr2); a = 26 if xr2 - xr > 60 else 14
    return (f'M{xr+a+ (18 if xr2-xr>120 else 0)} {q} C{xr+a+(xr2-xr)*.42:.0f} {q-(q-u)*.62:.0f} {xr2-(xr2-xr)*.2+8:.0f} {u+2} {xr2+14} {u} C{xr2+(xf2-xr2)*.33:.0f} {u-7} {xf2-(xf2-xr2)*.33:.0f} {u-7} {xf2-8} {u} '
            f'C{xf2+(xf-xf2)*.36:.0f} {u+6} {xf-(xf-xf2)*.42:.0f} {q-(q-u)*.4:.0f} {xf-26} {q} Z')
def wheel(x, r):
    y = G - r; sp = ''.join(f'<path d="M{x+math.cos(a)*r*.16:.1f} {y+math.sin(a)*r*.16:.1f} L{x+math.cos(a)*r*.6:.1f} {y+math.sin(a)*r*.6:.1f}"/>' for a in [math.pi*2*i/10 - math.pi/2 for i in range(10)])
    return (f'<circle cx="{x}" cy="{y}" r="{r}" fill="#15181B"/><circle cx="{x}" cy="{y}" r="{r*.7:.1f}" fill="#2A2F35"/><circle cx="{x}" cy="{y}" r="{r*.64:.1f}" fill="none" stroke="#C9D2DA" stroke-width="5"/>'
            f'<g stroke="#C9D2DA" stroke-width="7" stroke-linecap="round">{sp}</g><circle cx="{x}" cy="{y}" r="{r*.17:.1f}" fill="#E8EDF1"/>')
def car(k):
    L, R, x1, x2, r, b, t, xr, xr2, xf2, xf, h, doors = B[k]; s = G - 30; bd, gl = body(k), glass(k)
    lines = ''.join(f'<path d="M{d} {t} V{s-16}"/>' for d in doors)
    hand = ''.join(f'<rect x="{d-62}" y="{b+20}" width="38" height="7" rx="3.5" fill="#1D4B7A" opacity=".75"/>' for d in list(doors) + ([doors[-1] + 118] if doors[-1] + 118 < xf else []))
    pillars = '' if k == 'van' else ''.join(f'<path d="M{d} {t} V{b}" stroke="#39434C" stroke-width="11"/>' for d in doors)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}"><defs>
<linearGradient id="p" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#A9D5FB"/><stop offset=".42" stop-color="#5FAEF2"/><stop offset=".6" stop-color="#3288DB"/><stop offset="1" stop-color="#1B568F"/></linearGradient>
<linearGradient id="w" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#4A5865"/><stop offset="1" stop-color="#1C2329"/></linearGradient>
<radialGradient id="s"><stop stop-color="#000" stop-opacity=".45"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient>
<clipPath id="c"><path d="{bd}"/></clipPath><clipPath id="k"><path d="{gl}"/></clipPath></defs>
<ellipse cx="{(L+R)/2}" cy="{G+4}" rx="{(R-L)*.53:.0f}" ry="17" fill="url(#s)"/>
<rect x="{x1-r-13}" y="{s-r-4}" width="{x2-x1+2*r+26}" height="{r+5}" fill="#14181C"/>
<path d="{bd}" fill="url(#p)"/>
<g clip-path="url(#c)"><rect x="0" y="{s-15}" width="{W}" height="20" fill="#39434C"/>
<path d="M{L} {b+44} C{L+200} {b+30} {R-260} {b+30} {R} {h+40}" fill="none" stroke="#fff" stroke-opacity=".4" stroke-width="4"/>
<g fill="none" stroke="#1D4B7A" stroke-opacity=".6" stroke-width="3">{lines}</g>
<path d="M{R-104} {h+16} L{R+4} {h+22} V{h+52} Q{R-50} {h+50} {R-104} {h+16}Z" fill="#EAF6FF" stroke="#1D4B7A" stroke-width="2.5"/>
<path d="M{L-4} {b+26} H{L+44} Q{L+50} {b+44} {L+34} {b+62} H{L-4}Z" fill="#E5484D"/></g>
<path d="{gl}" fill="url(#w)"/><g clip-path="url(#k)">{pillars}<path d="M{xf2-150} {t} L{xf2-230} {b} H{xf2-180} L{xf2-100} {t}Z" fill="#fff" opacity=".13"/></g>{hand}
<path d="M{xf-52} {b-6} q-26 -26 4 -28 q22 0 24 22 z" fill="#2C78C4"/>
{wheel(x1, r)}{wheel(x2, r)}</svg>
'''
def spots(k):
    """ბლოკების ნიშნულები სურათზე (0…1): კუზოვის ფორმიდან ითვლება, რომ არცერთი წერტილი მანქანას არ გასცდეს"""
    L, R, x1, x2, r, b, t, xr, xr2, xf2, xf, h, _ = B[k]; m = (x1 + x2) / 2; f = max(R - xf, 150)
    p = {'lights': (R - 26, h + 50), 'battery': (R - f * .38, h + 12), 'engine': (R - f * .7, h + 14), 'climate': (xf + 2, b + 38), 'steering': (xf - 62, b + 20), 'transmission': (x2 - r - 44, G - 84),
         'brakes': (x2, G - r), 'cluster': (xf - 84, b - 34), 'media': (xf - 122, b + 32), 'airbag': (xf2 - 36, (t + b) / 2 - 4), 'adas': (xf2 - 64, t + 4), 'body': (m - 6, G - 76), 'doors': (m - 62, b + 46),
         'suspension': (x1 + 4, G - 2 * r - 30), 'tires': (x1, G - r), 'other': (L + 40, G - 92)}
    if R - xf < 140: p.update(lights=(R - 24, h + 52), battery=(R - 57, h + 18), engine=(xf + 12, h + 6), climate=(xf - 26, b + 70))   # მოკლე კაპოტი
    q = list(p.items())
    for i, (a, u) in enumerate(q):
        assert L < u[0] < R and t - 10 < u[1] < G, (k, a)
        for c, v in q[:i]: assert math.dist(u, v) >= 42, (k, a, c, math.dist(u, v))   # წერტილები ერთმანეთს არ ფარავს
    return {z: (round(x / W, 3), round(y / H, 3)) for z, (x, y) in p.items()}
def swift():
    l = ',\n'.join(f"        .{k}: [" + ', '.join(f'"{z}": SIMD2({x}, {y})' for z, (x, y) in spots(k).items()) + ']' for k in B)
    return '// ეს ფაილი იქმნება: tools/brand/build_assets.py (make_cars.spots)\nextension BodyType {\n    /// ბლოკის ადგილი ილუსტრაციაზე, 0…1\n    public static let spots: [BodyType: [String: SIMD2<Double>]] = [\n' + l + '\n    ]\n}\n'
if __name__ == '__main__':
    o = sys.argv[1]; os.makedirs(o, exist_ok=True)
    for k in B: open(os.path.join(o, f'car-{k}.svg'), 'w').write(car(k))
