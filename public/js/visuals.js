// SVG ილუსტრაციები სლაიდებისა და სავარჯიშოებისთვის (ორიგინალი, კოდით დახატული)
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

export function apple(x, y, r = 22, color = "#D9443B", cls = "") {
  return `<g class="${cls}" transform="translate(${x},${y})"><path d="M0 ${-r * .75} C ${-r * 1.15} ${-r * 1.25}, ${-r * 1.3} ${r * .7}, 0 ${r * .95} C ${r * 1.3} ${r * .7}, ${r * 1.15} ${-r * 1.25}, 0 ${-r * .75}Z" fill="${color}"/><path d="M0 ${-r * .75} q 2 ${-r * .45} ${r * .12} ${-r * .55}" stroke="#6b3d1a" stroke-width="3" fill="none" stroke-linecap="round"/><path d="M${r * .1} ${-r * 1.05} q ${r * .55} ${-r * .35} ${r * .8} ${r * .02} q ${-r * .5} ${r * .2} ${-r * .8} 0z" fill="#5c9a3c"/><ellipse cx="${-r * .38}" cy="${-r * .2}" rx="${r * .16}" ry="${r * .3}" fill="#fff" opacity=".35"/></g>`;
}
function star(x, y, r, color) {
  let d = "";
  for (let i = 0; i < 10; i++) { const a = -Math.PI / 2 + i * Math.PI / 5; const rr = i % 2 ? r * .45 : r; d += (i ? "L" : "M") + (x + Math.cos(a) * rr).toFixed(1) + " " + (y + Math.sin(a) * rr).toFixed(1); }
  return `<path d="${d}Z" fill="${color}"/>`;
}
const OBJ = {
  apple: (x, y, r, c) => apple(x, y, r, c || "#D9443B"),
  pear: (x, y, r) => apple(x, y, r, "#B9C94A"),
  star: (x, y, r) => star(x, y, r, "#E6BE68"),
  ball: (x, y, r) => `<circle cx="${x}" cy="${y}" r="${r * .9}" fill="#3F66D8"/><path d="M${x - r * .9} ${y} q ${r * .9} ${-r * .5} ${r * 1.8} 0" stroke="#fff" stroke-width="3" fill="none"/>`,
  dot: (x, y, r, c) => `<circle cx="${x}" cy="${y}" r="${r * .8}" fill="${c || "#732D7E"}"/>`,
};

export function objectsRow(n, { kind = "apple", x0 = 0, y = 0, gap = 54, r = 22, color, perRow = 5, cls = "" } = {}) {
  let s = "";
  for (let i = 0; i < n; i++) {
    const col = i % perRow, row = Math.floor(i / perRow);
    s += `<g class="${cls}" style="animation-delay:${i * 80}ms">${OBJ[kind](x0 + col * gap, y + row * (r * 2.4), r, color)}</g>`;
  }
  return s;
}

function plate(x, y, w) {
  return `<ellipse cx="${x}" cy="${y}" rx="${w / 2}" ry="${w / 9}" fill="#fff" stroke="#E5DCC7" stroke-width="2"/><ellipse cx="${x}" cy="${y - 3}" rx="${w / 2 - 16}" ry="${w / 12}" fill="#FBF7EE"/>`;
}

export const VISUALS = {
  // a + b ვაშლი ორ თეფშზე, show = "sum" ჯამის ჩვენებით
  apples({ a = 3, b = 2, show = "parts", kind = "apple" }) {
    const W = 520, H = 300;
    const left = objectsRow(a, { kind, x0: 70, y: 120, gap: 46, r: 19, perRow: 3, cls: "pop-in" });
    const right = objectsRow(b, { kind, x0: 330, y: 120, gap: 46, r: 19, perRow: 3, cls: "pop-in" });
    const label = show === "sum" ? `<text x="260" y="282" text-anchor="middle" font-size="40" font-family="var(--font-serif)" fill="#193b44">${a} + ${b} = ${a + b}</text>` : `<text x="260" y="282" text-anchor="middle" font-size="40" font-family="var(--font-serif)" fill="#925a1b">${a} + ${b} = ?</text>`;
    return `<svg viewBox="0 0 ${W} ${H}">${plate(118, 210, 210)}${plate(378, 210, 210)}${left}${right}<text x="248" y="170" font-size="54" fill="#925a1b" font-family="var(--font-serif)">+</text>${label}</svg>`;
  },
  // ერთად შეგროვება: ყველა ერთ კალათაში
  together({ a = 3, b = 2, kind = "apple" }) {
    const n = a + b;
    let s = "";
    for (let i = 0; i < n; i++) {
      const col = i % 5, row = Math.floor(i / 5);
      s += `<g class="pop-in" style="animation-delay:${i * 120}ms">${OBJ[kind](150 + col * 52, 120 + row * 52, 20, i < a ? "#D9443B" : "#E07A2E")}<text x="${150 + col * 52}" y="${160 + row * 52 + 4}" font-size="14" text-anchor="middle" fill="#656E78">${i + 1}</text></g>`;
    }
    return `<svg viewBox="0 0 520 300"><path d="M110 190 q 150 90 300 0 l -20 -100 h -260z" fill="#E9C994" opacity=".55"/><path d="M110 190 q 150 90 300 0" stroke="#B58B4E" stroke-width="4" fill="none"/>${s}<text x="260" y="282" text-anchor="middle" font-size="40" font-family="var(--font-serif)" fill="#193b44">სულ ${n}</text></svg>`;
  },
  expression({ a, op = "+", b, res = "?", note = "" }) {
    return `<svg viewBox="0 0 520 300"><g font-family="var(--font-serif)" text-anchor="middle"><text x="110" y="175" font-size="110" fill="#193b44">${esc(a)}</text><text x="200" y="170" font-size="80" fill="#925a1b">${esc(op)}</text><text x="290" y="175" font-size="110" fill="#193b44">${esc(b)}</text><text x="375" y="170" font-size="80" fill="#925a1b">=</text><text x="455" y="175" font-size="110" fill="${res === "?" ? "#146b6a" : "#193b44"}">${esc(res)}</text></g>${note ? `<text x="260" y="250" text-anchor="middle" font-size="20" fill="#4F5861">${esc(note)}</text>` : ""}</svg>`;
  },
  // რიცხვითი სხივი; from + hop (ხტომები)
  numberline({ max = 10, from = null, hop = 0, mark = null, animate = true }) {
    const x0 = 30, x1 = 490, y = 170, step = (x1 - x0) / max;
    let s = `<line x1="${x0 - 10}" y1="${y}" x2="${x1 + 14}" y2="${y}" stroke="#193b44" stroke-width="3"/><path d="M${x1 + 14} ${y - 7} l12 7 -12 7z" fill="#193b44"/>`;
    for (let i = 0; i <= max; i++) {
      const x = x0 + i * step;
      s += `<line x1="${x}" y1="${y - 10}" x2="${x}" y2="${y + 10}" stroke="#193b44" stroke-width="2"/><text x="${x}" y="${y + 38}" text-anchor="middle" font-size="${max > 12 ? 14 : 20}" fill="${i === mark ? "#146b6a" : "#193b44"}" font-weight="${i === mark ? 700 : 400}">${i}</text>`;
    }
    if (from !== null) {
      s += `<circle cx="${x0 + from * step}" cy="${y}" r="9" fill="#925a1b"/>`;
      for (let k = 0; k < Math.abs(hop); k++) {
        const a = from + (hop > 0 ? k : -k), b = a + (hop > 0 ? 1 : -1);
        const xa = x0 + a * step, xb = x0 + b * step, mx = (xa + xb) / 2;
        s += `<path class="${animate ? "draw-in" : ""}" style="--len:120;animation-delay:${k * 0.55}s" d="M${xa} ${y - 6} Q ${mx} ${y - 62} ${xb} ${y - 6}" stroke="#146b6a" stroke-width="3.5" fill="none" stroke-linecap="round"/><text class="${animate ? "pop-in" : ""}" style="animation-delay:${k * 0.55 + .4}s" x="${mx}" y="${y - 58}" text-anchor="middle" font-size="16" fill="#146b6a">${hop > 0 ? "+1" : "−1"}</text>`;
      }
      if (hop) s += `<circle class="${animate ? "pop-in" : ""}" style="animation-delay:${Math.abs(hop) * 0.55}s" cx="${x0 + (from + hop) * step}" cy="${y}" r="11" fill="#146b6a"/>`;
    }
    return `<svg viewBox="0 0 520 260">${s}</svg>`;
  },
  tenframe({ a = 7, b = 3 }) {
    let s = "";
    for (let i = 0; i < 10; i++) {
      const x = 80 + (i % 5) * 72, y = 70 + Math.floor(i / 5) * 72;
      s += `<rect x="${x}" y="${y}" width="68" height="68" rx="8" fill="#fff" stroke="#CEBFA4" stroke-width="2"/>`;
      if (i < a + b) s += `<circle class="pop-in" style="animation-delay:${i * 90}ms" cx="${x + 34}" cy="${y + 34}" r="24" fill="${i < a ? "#732D7E" : "#E6BE68"}"/>`;
    }
    return `<svg viewBox="0 0 520 260">${s}<text x="260" y="246" text-anchor="middle" font-size="26" font-family="var(--font-serif)" fill="#193b44">${a} + ${b} = ${a + b}</text></svg>`;
  },
  countobj({ n = 5, kind = "apple" }) {
    const per = n > 10 ? 7 : 5;
    const rows = Math.ceil(n / per);
    return `<svg viewBox="0 0 520 ${60 + rows * 62}">${objectsRow(n, { kind, x0: 260 - ((Math.min(n, per) - 1) * 62) / 2, y: 50, gap: 62, r: 22, perRow: per, cls: "pop-in" })}</svg>`;
  },
  letter({ ch, word = "", pic = "" }) {
    return `<svg viewBox="0 0 520 300"><circle cx="170" cy="150" r="118" fill="#fff" stroke="#E5DCC7" stroke-width="3"/><text x="170" y="200" text-anchor="middle" font-size="150" font-family="var(--font-serif)" fill="#732D7E">${esc(ch)}</text><text x="390" y="150" text-anchor="middle" font-size="96">${esc(pic)}</text><text x="390" y="230" text-anchor="middle" font-size="34" font-family="var(--font-serif)" fill="#193b44">${esc(word)}</text></svg>`;
  },
  word({ word, pic = "", sub = "" }) {
    return `<svg viewBox="0 0 520 300"><text x="260" y="140" text-anchor="middle" font-size="110">${esc(pic)}</text><text x="260" y="225" text-anchor="middle" font-size="46" font-family="var(--font-serif)" fill="#193b44">${esc(word)}</text><text x="260" y="268" text-anchor="middle" font-size="22" fill="#925a1b">${esc(sub)}</text></svg>`;
  },
  emoji({ items = [], caption = "" }) {
    const n = items.length, gap = Math.min(120, 460 / Math.max(1, n));
    const x0 = 260 - (gap * (n - 1)) / 2;
    return `<svg viewBox="0 0 520 300">${items.map((e, i) => `<text class="pop-in" style="animation-delay:${i * 120}ms" x="${x0 + i * gap}" y="165" text-anchor="middle" font-size="${n > 4 ? 64 : 88}">${esc(e)}</text>`).join("")}<text x="260" y="262" text-anchor="middle" font-size="26" font-family="var(--font-serif)" fill="#193b44">${esc(caption)}</text></svg>`;
  },
  colormix({ a = "#E53935", b = "#FDD835", res = "#FB8C00", la = "", lb = "", lr = "" }) {
    return `<svg viewBox="0 0 520 300"><g opacity=".92"><circle cx="190" cy="130" r="88" fill="${a}"/><circle cx="330" cy="130" r="88" fill="${b}" style="mix-blend-mode:multiply"/></g><circle class="pop-in" cx="260" cy="250" r="34" fill="${res}" stroke="#fff" stroke-width="4"/><text x="120" y="250" font-size="22" fill="#193b44">${esc(la)}</text><text x="400" y="250" font-size="22" fill="#193b44" text-anchor="end">${esc(lb)}</text><text x="260" y="297" text-anchor="middle" font-size="20" fill="#925a1b">${esc(lr)}</text></svg>`;
  },
  shapes({ list = ["circle", "square", "triangle", "rect"], labels = [] }) {
    const draw = { circle: (x) => `<circle cx="${x}" cy="130" r="48" fill="#E7ECFB" stroke="#3F66D8" stroke-width="4"/>`, square: (x) => `<rect x="${x - 46}" y="84" width="92" height="92" fill="#FBE9F0" stroke="#C4497A" stroke-width="4"/>`, triangle: (x) => `<path d="M${x} 78 L ${x + 54} 178 L ${x - 54} 178Z" fill="#E5F4EC" stroke="#1E7B4D" stroke-width="4"/>`, rect: (x) => `<rect x="${x - 58}" y="98" width="116" height="66" fill="#FFF4D6" stroke="#D98B0A" stroke-width="4"/>`, oval: (x) => `<ellipse cx="${x}" cy="130" rx="60" ry="40" fill="#F1EAFA" stroke="#8A55C4" stroke-width="4"/>` };
    const gap = 480 / list.length;
    return `<svg viewBox="0 0 520 260">${list.map((k, i) => draw[k](20 + gap * (i + .5)) + `<text x="${20 + gap * (i + .5)}" y="232" text-anchor="middle" font-size="20" fill="#193b44">${esc(labels[i] || "")}</text>`).join("")}</svg>`;
  },
  fraction({ num = 1, den = 4, label = "" }) {
    let s = "";
    const cx = 170, cy = 140, r = 100;
    for (let i = 0; i < den; i++) {
      const a0 = -Math.PI / 2 + (i * 2 * Math.PI) / den, a1 = a0 + (2 * Math.PI) / den;
      const p = `M${cx} ${cy} L ${cx + r * Math.cos(a0)} ${cy + r * Math.sin(a0)} A ${r} ${r} 0 ${den === 1 ? 1 : 0} 1 ${cx + r * Math.cos(a1)} ${cy + r * Math.sin(a1)} Z`;
      s += `<path d="${p}" fill="${i < num ? "#E6BE68" : "#fff"}" stroke="#925a1b" stroke-width="3"/>`;
    }
    return `<svg viewBox="0 0 520 280">${s}<g font-family="var(--font-serif)" text-anchor="middle" fill="#193b44"><text x="390" y="120" font-size="64">${num}</text><line x1="350" y1="140" x2="430" y2="140" stroke="#193b44" stroke-width="4"/><text x="390" y="200" font-size="64">${den}</text></g><text x="260" y="270" text-anchor="middle" font-size="20" fill="#4F5861">${esc(label)}</text></svg>`;
  },
  clock({ h = 3, m = 0 }) {
    let s = `<circle cx="260" cy="140" r="115" fill="#fff" stroke="#193b44" stroke-width="5"/>`;
    for (let i = 1; i <= 12; i++) { const a = (i / 12) * 2 * Math.PI - Math.PI / 2; s += `<text x="${260 + Math.cos(a) * 92}" y="${148 + Math.sin(a) * 92}" text-anchor="middle" font-size="22" fill="#193b44">${i}</text>`; }
    const am = (m / 60) * 2 * Math.PI - Math.PI / 2, ah = ((h % 12) / 12 + m / 720) * 2 * Math.PI - Math.PI / 2;
    s += `<line x1="260" y1="140" x2="${260 + Math.cos(ah) * 55}" y2="${140 + Math.sin(ah) * 55}" stroke="#925a1b" stroke-width="8" stroke-linecap="round"/><line x1="260" y1="140" x2="${260 + Math.cos(am) * 85}" y2="${140 + Math.sin(am) * 85}" stroke="#146b6a" stroke-width="5" stroke-linecap="round"/><circle cx="260" cy="140" r="7" fill="#193b44"/>`;
    return `<svg viewBox="0 0 520 280">${s}</svg>`;
  },
  water() {
    return `<svg viewBox="0 0 520 280"><g text-anchor="middle" font-size="20" fill="#193b44"><rect x="50" y="90" width="90" height="90" rx="10" fill="#D6ECF7" stroke="#7FB3D5" stroke-width="3"/><text x="95" y="215">ყინული</text><text x="95" y="240" font-size="16" fill="#656E78">მყარი</text><path d="M210 110 q 25 -40 50 0 q 15 30 -25 60 q -40 -30 -25 -60z" fill="#4FA3E0"/><text x="235" y="215">წყალი</text><text x="235" y="240" font-size="16" fill="#656E78">თხევადი</text><path d="M360 170 q -20 -25 0 -45 q 20 -20 0 -45 M395 170 q -20 -25 0 -45 q 20 -20 0 -45 M430 170 q -20 -25 0 -45 q 20 -20 0 -45" stroke="#9BB8C9" stroke-width="6" fill="none" stroke-linecap="round"/><text x="395" y="215">ორთქლი</text><text x="395" y="240" font-size="16" fill="#656E78">აირი</text></g><path d="M150 130 h40 m-10 -8 l10 8 -10 8 M300 130 h40 m-10 -8 l10 8 -10 8" stroke="#925a1b" stroke-width="3" fill="none"/></svg>`;
  },
  plant() {
    return `<svg viewBox="0 0 520 300"><g font-size="18" fill="#193b44"><path d="M40 210 h440" stroke="#8B5E34" stroke-width="4"/><rect x="40" y="210" width="440" height="80" fill="#C9A27A" opacity=".35"/><path d="M260 210 v-110" stroke="#3F7D3A" stroke-width="8"/><path d="M260 160 q -60 -10 -80 -50 q 50 0 80 40z M260 140 q 60 -10 80 -50 q -50 0 -80 40z" fill="#5c9a3c"/><circle cx="260" cy="80" r="26" fill="#F2B544"/><circle cx="260" cy="80" r="10" fill="#C4497A"/><path d="M260 210 q -20 30 -50 45 M260 210 q 5 35 -5 70 M260 210 q 25 30 55 40" stroke="#8B5E34" stroke-width="4" fill="none"/><text x="330" y="84">ყვავილი</text><text x="355" y="128">ფოთოლი</text><text x="275" y="190">ღერო</text><text x="330" y="262">ფესვი</text></g></svg>`;
  },
  sun() {
    return `<svg viewBox="0 0 520 280"><circle cx="260" cy="140" r="56" fill="#F2B544"/>${Array.from({ length: 12 }, (_, i) => { const a = (i * Math.PI) / 6; return `<line x1="${260 + Math.cos(a) * 72}" y1="${140 + Math.sin(a) * 72}" x2="${260 + Math.cos(a) * 100}" y2="${140 + Math.sin(a) * 100}" stroke="#F2B544" stroke-width="7" stroke-linecap="round"/>`; }).join("")}<ellipse cx="260" cy="140" rx="210" ry="120" stroke="#CEBFA4" stroke-dasharray="6 8" fill="none"/><circle cx="470" cy="140" r="20" fill="#3F66D8"/><path d="M462 132 q 6 4 12 -2 q 4 8 -4 14 q -8 0 -8 -12z" fill="#5c9a3c"/></svg>`;
  },
  table({ rows = [] }) {
    const h = 44, y0 = 20;
    return `<svg viewBox="0 0 520 ${y0 * 2 + rows.length * h}">${rows.map((r, i) => `<rect x="20" y="${y0 + i * h}" width="480" height="${h}" fill="${i % 2 ? "#FFFDF8" : "#F3EBDC"}"/>${r.map((c, j) => `<text x="${40 + j * (460 / r.length)}" y="${y0 + i * h + 29}" font-size="20" fill="#193b44" font-weight="${i === 0 ? 700 : 400}">${esc(c)}</text>`).join("")}`).join("")}</svg>`;
  },
  notes({ notes = ["do", "re", "mi"] }) {
    const ys = { do: 190, re: 180, mi: 170, fa: 160, sol: 150, la: 140, si: 130 };
    let s = "";
    for (let i = 0; i < 5; i++) s += `<line x1="40" y1="${110 + i * 20}" x2="480" y2="${110 + i * 20}" stroke="#193b44" stroke-width="2"/>`;
    notes.forEach((n, i) => { const x = 110 + i * (360 / notes.length); const y = ys[n] ?? 150; s += `<ellipse class="pop-in" style="animation-delay:${i * 150}ms" cx="${x}" cy="${y}" rx="13" ry="10" fill="#193b44" transform="rotate(-20 ${x} ${y})"/><line x1="${x + 12}" y1="${y}" x2="${x + 12}" y2="${y - 60}" stroke="#193b44" stroke-width="3"/>${y >= 190 ? `<line x1="${x - 22}" y1="${y}" x2="${x + 22}" y2="${y}" stroke="#193b44" stroke-width="2"/>` : ""}<text x="${x}" y="250" text-anchor="middle" font-size="18" fill="#925a1b">${n}</text>`; });
    return `<svg viewBox="0 0 520 270">${s}</svg>`;
  },
  text({ big = "", small = "" }) {
    return `<svg viewBox="0 0 520 280"><text x="260" y="150" text-anchor="middle" font-size="${big.length > 10 ? 44 : 72}" font-family="var(--font-serif)" fill="#732D7E">${esc(big)}</text><text x="260" y="215" text-anchor="middle" font-size="24" fill="#4F5861">${esc(small)}</text></svg>`;
  },
};

export function renderVisual(v) {
  if (!v) return "";
  const f = VISUALS[v.type];
  return f ? f(v) : "";
}
