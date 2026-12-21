// მასწავლებლის სცენა: 2.5D ფენოვანი მოდელი (ვიზემური ტუჩები, თვალის დახამხამება, სუნთქვა, თავის მოძრაობა)
// ან პორტრეტი + ემოციის სურათები მათთვის, ვისაც ფენოვანი მოდელი არ აქვს.
import { getTutor, tutorBase, STILLS } from "./tutors.js";

const imgCache = new Map();
function loadImg(src) {
  if (imgCache.has(src)) return imgCache.get(src);
  const p = new Promise((res, rej) => {
    const im = new Image();
    im.decoding = "async";
    im.onload = () => res(im);
    im.onerror = () => rej(new Error("სურათი ვერ ჩაიტვირთა: " + src));
    im.src = src;
  });
  imgCache.set(src, p);
  return p;
}

// ქართული ასო → ვიზემა (rig-ის პირის ფორმები: closed, aa, ee, ii, oo, uu)
const VOWEL_VISEME = { "ა": "aa", "ე": "ee", "ი": "ii", "ო": "oo", "უ": "uu",
  a: "aa", e: "ee", i: "ii", o: "oo", u: "uu", y: "ii", "é": "ee", "è": "ee", "ä": "ee", "ö": "oo", "ü": "uu" };
const LABIAL = new Set(["ბ", "პ", "მ", "ფ", "ვ", "b", "p", "m", "f", "v"]);

export function visemeAt(text, frac) {
  if (!text) return "closed";
  const i = Math.max(0, Math.min(text.length - 1, Math.floor(frac * text.length)));
  // ახლომდებარე ხმოვანი ±2 სიმბოლოში
  for (let d = 0; d <= 2; d++) {
    for (const j of [i + d, i - d]) {
      const ch = (text[j] || "").toLowerCase();
      if (VOWEL_VISEME[ch]) return VOWEL_VISEME[ch];
    }
  }
  const ch = (text[i] || "").toLowerCase();
  if (LABIAL.has(ch) || /[\s.,!?;:—-]/.test(ch)) return "closed";
  return "ee";
}

export class TutorStage {
  constructor({ canvas, poster, frame }) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.poster = poster;
    this.frame = frame;
    this.tutor = null;
    this.rig = null; // { layers: [...], landmarks, canvasW, canvasH, images: Map }
    this.mode = "still";
    this.viseme = "closed";
    this.mouthOpen = 0;
    this.speaking = false;
    this.emotion = "neutral";
    this.eyeVariant = "open";
    this.nextBlink = performance.now() + 2000;
    this.blinkUntil = 0;
    this.gaze = { x: 0, y: 0, tx: 0, ty: 0 };
    this.head = { yaw: 0, roll: 0, ty: 0, tyaw: 0, troll: 0 };
    this.t0 = performance.now();
    this.raf = 0;
    this.loop = this.loop.bind(this);
    this.raf = requestAnimationFrame(this.loop);
  }

  async setTutor(id) {
    const t = getTutor(id);
    this.tutor = t;
    const base = tutorBase(t.id);
    this.poster.src = `${base}/anchor.webp`;
    this.poster.alt = `მასწავლებელი ${t.name}`;
    this.rig = null;
    this.mode = "still";
    this.frame.classList.remove("has-rig");
    if (!t.rig) return;
    try {
      const puppet = await (await fetch(`${base}/rig25d/puppet.json`)).json();
      if (this.tutor !== t) return;
      const vp = puppet.rig_25d.viewpoints.front;
      const layers = Object.entries(vp.layers).map(([name, L]) => ({ name, ...L }));
      layers.sort((a, b) => a.z - b.z);
      const images = new Map();
      const srcs = new Set();
      for (const L of layers) {
        srcs.add(L.src);
        if (L.variants) Object.values(L.variants).forEach((s) => srcs.add(s));
      }
      await Promise.all([...srcs].map(async (s) => {
        try { images.set(s, await loadImg(`${base}/rig25d/${s}`)); } catch (e) { /* optional layer */ }
      }));
      if (this.tutor !== t) return;
      const byName = Object.fromEntries(layers.map((L) => [L.name, L]));
      this.rig = { layers, byName, landmarks: vp.landmarks, w: puppet.canvas.width, h: puppet.canvas.height, images, physics: puppet.rig_25d.physics || {} };
      this.canvas.width = 720;
      this.canvas.height = 1280;
      this.mode = "rig";
      this.frame.classList.add("has-rig");
    } catch (e) {
      console.warn("rig fallback", e);
    }
  }

  setEmotion(name) {
    this.emotion = name;
    if (this.mode === "rig") {
      this.eyeVariant = name === "praise" || name === "cheerful" ? "happy" : name === "caring" ? "caring" : "open";
      return;
    }
    const t = this.tutor;
    if (!t) return;
    const base = tutorBase(t.id);
    const src = STILLS.includes(name) ? `${base}/stills/${name}.webp` : `${base}/anchor.webp`;
    if (!this.poster.src.endsWith(src)) {
      this.poster.classList.add("is-swapping");
      loadImg(src).then(() => {
        this.poster.src = src;
        requestAnimationFrame(() => this.poster.classList.remove("is-swapping"));
      }).catch(() => this.poster.classList.remove("is-swapping"));
    }
  }

  lookAt(x, y) { this.gaze.tx = x; this.gaze.ty = y; }

  // გამოიძახება ხმის მოდულიდან ყოველ კადრზე
  setSpeech({ speaking, viseme, level }) {
    this.speaking = speaking;
    if (viseme) this.viseme = viseme;
    this.level = level ?? 0;
    this.frame.classList.toggle("is-speaking", !!speaking);
  }

  loop(now) {
    this.raf = requestAnimationFrame(this.loop);
    const t = (now - this.t0) / 1000;
    // ბლინკი
    if (now > this.nextBlink) {
      this.blinkUntil = now + 130;
      this.nextBlink = now + 2200 + Math.random() * 3200;
    }
    // თავის მიზნები
    if (Math.random() < 0.006) {
      this.head.tyaw = (Math.random() - 0.5) * (this.speaking ? 10 : 6);
      this.head.troll = (Math.random() - 0.5) * (this.speaking ? 5 : 3);
    }
    if (Math.random() < 0.004) this.lookAt((Math.random() - 0.5) * 1.2, (Math.random() - 0.5) * 0.6);
    this.head.yaw += (this.head.tyaw - this.head.yaw) * 0.04;
    this.head.roll += (this.head.troll - this.head.roll) * 0.04;
    this.gaze.x += (this.gaze.tx - this.gaze.x) * 0.12;
    this.gaze.y += (this.gaze.ty - this.gaze.y) * 0.12;
    const targetOpen = this.speaking ? Math.max(0.25, Math.min(1, (this.level || 0.5) * 1.6)) : 0;
    this.mouthOpen += (targetOpen - this.mouthOpen) * 0.35;

    if (this.mode === "rig" && this.rig) this.drawRig(t, now);
    else this.animateStill(t);
  }

  animateStill(t) {
    const breathe = 1 + Math.sin(t * 1.6) * 0.004;
    const talk = this.speaking ? Math.sin(t * 11) * 0.0035 * (0.4 + (this.level || 0.5)) : 0;
    const dy = Math.sin(t * 1.6) * 1.2 + (this.speaking ? Math.sin(t * 7.3) * 0.8 : 0);
    this.poster.style.transform = `translateY(${dy.toFixed(2)}px) scale(${(breathe + talk).toFixed(4)}) rotate(${(this.head.roll * 0.08).toFixed(3)}deg)`;
  }

  drawRig(t, now) {
    const { ctx, canvas } = this;
    const R = this.rig;
    const s = canvas.width / R.w;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.setTransform(s, 0, 0, s, 0, 0);

    const breath = Math.sin(t * 1.5);
    const hp = R.landmarks.head_pivot;
    const parallaxPx = (R.physics.parallax_px_per_30deg || 24) * (this.head.yaw / 30);
    const headDy = breath * 3 + (this.speaking ? Math.sin(t * 6.1) * 2.2 : 0);
    const rollRad = (this.head.roll * Math.PI) / 180;
    const blink = now < this.blinkUntil;

    const isHead = (L) => {
      let p = L.parent;
      let guard = 0;
      while (p && guard++ < 10) {
        if (p === "head") return true;
        p = R.byName[p]?.parent;
      }
      return false;
    };

    for (const L of R.layers) {
      let src = L.src;
      if (L.name === "mouth" && L.variants) {
        const v = this.speaking && this.mouthOpen > 0.18 ? this.viseme : "closed";
        src = L.variants[v] || L.variants.closed || L.src;
      }
      if ((L.name === "eyelid_l" || L.name === "eyelid_r") && L.variants) {
        const v = blink ? "closed" : this.eyeVariant;
        src = L.variants[v] || L.src;
      }
      const img = R.images.get(src);
      if (!img) continue;
      ctx.save();
      if (L.name === "background") {
        ctx.drawImage(img, 0, 0, R.w, R.h);
        ctx.restore();
        continue;
      }
      const [x, y, w, h] = L.bounds;
      if (isHead(L)) {
        ctx.translate(hp[0] + parallaxPx * (L.depth || 0) * 4, hp[1] + headDy);
        ctx.rotate(rollRad);
        ctx.translate(-hp[0], -hp[1]);
      } else {
        // სუნთქვა: სხეული ოდნავ იწევა
        const by = 1960;
        ctx.translate(0, by);
        ctx.scale(1, 1 + breath * 0.004);
        ctx.translate(0, -by);
      }
      let dx = 0, dy = 0;
      if (L.name.startsWith("pupil")) {
        const [mx, my] = R.physics.pupil_max_offset_px || [13, 8];
        dx = this.gaze.x * mx; dy = this.gaze.y * my;
        const sc = R.byName[L.clipTo];
        if (sc) {
          const [cx, cy, cw, ch] = sc.bounds;
          ctx.beginPath();
          ctx.ellipse(cx + cw / 2, cy + ch / 2, cw / 2, ch / 2 + 6, 0, 0, Math.PI * 2);
          ctx.clip();
        }
      }
      if (L.name.startsWith("brow")) dy = this.emotion === "curious" || this.emotion === "thinking" ? -6 : this.speaking ? -Math.max(0, Math.sin(t * 2.3)) * 3 : 0;
      ctx.drawImage(img, x + dx, y + dy, w, h);
      ctx.restore();
    }
  }

  snapshotTo(ctx, x, y, w, h) {
    // ვიდეოს ჩაწერისთვის: მიმდინარე კადრის გადატანა სხვა canvas-ზე
    if (this.mode === "rig" && this.rig) ctx.drawImage(this.canvas, x, y, w, h);
    else if (this.poster.complete) ctx.drawImage(this.poster, x, y, w, h);
  }
}
