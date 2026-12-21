// ქართული ხმა: 1) მოწყობილობის ქართული ხმა (მაგ. Edge-ში Microsoft Eka / Giorgi),
// 2) Piper „Natia“ (ka_GE, ბრაუზერში, უფასო, არაკომერციული ლიცენზია) — ჩამოიტვირთება ერთხელ და ინახება ბრაუზერში.
// ტექსტში უცხო ენის ნაწილები ასე იწერება: [en:apple] [fr:pomme] [de:Apfel]
import { visemeAt } from "./stage.js";

const PIPER_VOICES = { ka: "ka_GE-natia-medium", en: "en_US-hfc_female-medium", fr: "fr_FR-siwis-medium", de: "de_DE-thorsten-medium" };
const LANG_TAG = { ka: "ka-GE", en: "en-US", fr: "fr-FR", de: "de-DE" };

export function splitLangSegments(text) {
  const out = [];
  const re = /\[(en|fr|de|ka):([^\]]+)\]/g;
  let last = 0, m;
  while ((m = re.exec(text))) {
    if (m.index > last) out.push({ lang: "ka", text: text.slice(last, m.index) });
    out.push({ lang: m[1], text: m[2] });
    last = re.lastIndex;
  }
  if (last < text.length) out.push({ lang: "ka", text: text.slice(last) });
  return out.map((s) => ({ ...s, text: s.text.trim() })).filter((s) => s.text && /[\p{L}\p{N}]/u.test(s.text));
}

export function displayText(text) {
  return text.replace(/\[(en|fr|de|ka):([^\]]+)\]/g, "$2");
}

function sentences(text) {
  const parts = text.match(/[^.!?…]+[.!?…]*\s*/g) || [text];
  const out = [];
  for (const p of parts) {
    const s = p.trim();
    if (!s) continue;
    if (out.length && (out[out.length - 1].length < 25)) out[out.length - 1] += " " + s;
    else out.push(s);
  }
  return out;
}

export class Voice {
  constructor() {
    this.pref = localStorage.getItem("mimo.voice.engine") || "auto"; // auto | system | piper | off
    this.muted = localStorage.getItem("mimo.muted") === "1";
    this.systemVoices = [];
    this.piper = null; // module
    this.piperSessions = new Map();
    this.piperProgress = null;
    this.ctx = null;
    this.analyser = null;
    this.recordDest = null;
    this.current = null;
    this.token = 0;
    this.onFrame = () => {};
    this.onStatus = () => {};
    this.cache = new Map();
    this.loadSystemVoices();
    if ("speechSynthesis" in window) speechSynthesis.onvoiceschanged = () => this.loadSystemVoices();
  }

  loadSystemVoices() {
    if (!("speechSynthesis" in window)) return;
    this.systemVoices = speechSynthesis.getVoices();
  }

  systemVoiceFor(lang, gender) {
    const tag = LANG_TAG[lang].slice(0, 2);
    const list = this.systemVoices.filter((v) => v.lang && v.lang.toLowerCase().startsWith(tag));
    if (!list.length) return null;
    const male = /giorgi|male|man|thomas|daniel|guy|davis|henri|conrad|killian|paul|rémi|remy/i;
    const female = /eka|female|woman|aria|jenny|samantha|denise|katja|amala|vivienne|hedda/i;
    const want = gender === "male" ? male : female;
    return list.find((v) => want.test(v.name) && /natural|online/i.test(v.name)) || list.find((v) => want.test(v.name)) || list.find((v) => /natural|online/i.test(v.name)) || list[0];
  }

  hasGeorgianSystemVoice() {
    return this.systemVoices.some((v) => v.lang && v.lang.toLowerCase().startsWith("ka"));
  }

  engineFor(lang) {
    if (this.pref === "off") return "off";
    if (this.pref === "piper") return "piper";
    const sys = this.systemVoices.some((v) => v.lang && v.lang.toLowerCase().startsWith(LANG_TAG[lang].slice(0, 2)));
    if (this.pref === "system") return sys ? "system" : "off";
    return sys ? "system" : "piper";
  }

  describe() {
    const ka = this.engineFor("ka");
    if (ka === "system") {
      const v = this.systemVoiceFor("ka", "female");
      return `მოწყობილობის ქართული ხმა (${v ? v.name : "ka-GE"})`;
    }
    if (ka === "piper") return "Piper „Natia“ — ქართული ხმა ბრაუზერში";
    return "ხმა გამორთულია";
  }

  setPref(p) { this.pref = p; localStorage.setItem("mimo.voice.engine", p); }
  setMuted(m) { this.muted = m; localStorage.setItem("mimo.muted", m ? "1" : "0"); if (m) this.stop(); }

  ensureCtx() {
    if (!this.ctx) {
      this.ctx = new (window.AudioContext || window.webkitAudioContext)();
      this.analyser = this.ctx.createAnalyser();
      this.analyser.fftSize = 512;
      this.analyser.connect(this.ctx.destination);
      this.freq = new Uint8Array(this.analyser.frequencyBinCount);
    }
    if (this.ctx.state === "suspended") this.ctx.resume();
    return this.ctx;
  }

  getRecordStream() {
    this.ensureCtx();
    if (!this.recordDest) {
      this.recordDest = this.ctx.createMediaStreamDestination();
      this.analyser.connect(this.recordDest);
    }
    return this.recordDest.stream;
  }

  async loadPiper() {
    if (!this.piper) this.piper = await import("/vendor/piper/piper-tts-web.js");
    return this.piper;
  }

  async piperSession(lang) {
    const id = PIPER_VOICES[lang];
    if (this.piperSessions.has(id)) return this.piperSessions.get(id);
    const mod = await this.loadPiper();
    const p = mod.TtsSession.create({
      voiceId: id,
      progress: (pr) => {
        if (pr && pr.total && !String(pr.url).startsWith("tts://")) {
          const pct = Math.round((pr.loaded / pr.total) * 100);
          this.onStatus({ kind: "download", lang, pct });
        }
      },
    });
    this.piperSessions.set(id, p);
    try { await p; } catch (e) { this.piperSessions.delete(id); throw e; }
    this.onStatus({ kind: "ready", lang });
    return p;
  }

  async preload(lang = "ka") {
    if (this.engineFor(lang) === "piper") await this.piperSession(lang);
  }

  async synthPiper(lang, text) {
    const key = lang + "|" + text;
    if (this.cache.has(key)) return this.cache.get(key);
    const pr = (async () => {
      const s = await this.piperSession(lang);
      const wav = await s.predict(text);
      const buf = await wav.arrayBuffer();
      return await this.ensureCtx().decodeAudioData(buf);
    })();
    this.cache.set(key, pr);
    if (this.cache.size > 120) this.cache.delete(this.cache.keys().next().value);
    try { return await pr; } catch (e) { this.cache.delete(key); throw e; }
  }

  stop() {
    this.token++;
    if (this.current?.stop) try { this.current.stop(); } catch (e) { /* noop */ }
    this.current = null;
    if ("speechSynthesis" in window) speechSynthesis.cancel();
    this.onFrame({ speaking: false, viseme: "closed", level: 0 });
  }

  // ტექსტის წარმოთქმა; აბრუნებს true დასრულებისას, false — თუ შეწყდა
  async speak(text, { tutor, rate = 1 } = {}) {
    this.stop();
    const my = ++this.token;
    if (this.muted || this.pref === "off") {
      // ხმის გარეშე: სუბტიტრების წასაკითხი დრო
      await new Promise((r) => setTimeout(r, Math.min(6000, 600 + displayText(text).length * 45)));
      return my === this.token;
    }
    const segs = splitLangSegments(text);
    for (const seg of segs) {
      if (my !== this.token) return false;
      const eng = this.engineFor(seg.lang);
      try {
        if (eng === "system") await this.speakSystem(seg, tutor, rate, my);
        else if (eng === "piper") await this.speakPiper(seg, tutor, rate, my);
        else await new Promise((r) => setTimeout(r, 400 + seg.text.length * 45));
      } catch (e) {
        console.warn("TTS error", e);
        this.onStatus({ kind: "error", message: String(e.message || e) });
        await new Promise((r) => setTimeout(r, 400 + seg.text.length * 40));
      }
    }
    if (my === this.token) this.onFrame({ speaking: false, viseme: "closed", level: 0 });
    return my === this.token;
  }

  speakSystem(seg, tutor, rate, my) {
    return new Promise((resolve) => {
      const u = new SpeechSynthesisUtterance(seg.text);
      const v = this.systemVoiceFor(seg.lang, tutor?.voice?.gender);
      if (v) u.voice = v;
      u.lang = LANG_TAG[seg.lang];
      u.rate = (tutor?.voice?.rate || 1) * rate * (seg.lang === "ka" ? 1 : 0.9);
      u.pitch = Math.max(0.5, Math.min(1.6, 1 + ((tutor?.voice?.pitch || 1) - 1) * 2.2));
      let wordStart = 0, wordLen = 1, wordT = performance.now();
      const avgCharMs = 70 / u.rate;
      u.onboundary = (e) => { wordStart = e.charIndex; wordLen = e.charLength || 4; wordT = performance.now(); };
      let raf = 0;
      const tick = () => {
        if (my !== this.token) return;
        const el = performance.now() - wordT;
        const frac = Math.min(1, el / (wordLen * avgCharMs));
        const idx = wordStart + frac * wordLen;
        const vis = frac >= 1 ? "closed" : visemeAt(seg.text, idx / seg.text.length);
        const level = frac >= 1 ? 0.1 : 0.5 + 0.4 * Math.abs(Math.sin(el / 90));
        this.onFrame({ speaking: true, viseme: vis, level });
        raf = requestAnimationFrame(tick);
      };
      u.onstart = () => { wordT = performance.now(); raf = requestAnimationFrame(tick); };
      const done = () => { cancelAnimationFrame(raf); resolve(); };
      u.onend = done;
      u.onerror = done;
      this.current = { stop: () => { speechSynthesis.cancel(); done(); } };
      speechSynthesis.speak(u);
      // Chrome-ის ცნობილი ხარვეზი: გრძელ ტექსტზე ჩერდება
      const keep = setInterval(() => { if (!speechSynthesis.speaking) clearInterval(keep); else if (my !== this.token) clearInterval(keep); else { speechSynthesis.pause(); speechSynthesis.resume(); } }, 10000);
    });
  }

  async speakPiper(seg, tutor, rate, my) {
    const parts = sentences(seg.text);
    let next = this.synthPiper(seg.lang, parts[0]);
    for (let i = 0; i < parts.length; i++) {
      if (my !== this.token) return;
      this.onStatus({ kind: "synth" });
      const buf = await next;
      if (i + 1 < parts.length) next = this.synthPiper(seg.lang, parts[i + 1]);
      if (my !== this.token) return;
      this.onStatus({ kind: "playing" });
      await this.playBuffer(buf, parts[i], tutor, rate, my);
    }
  }

  playBuffer(buf, text, tutor, rate, my) {
    const ctx = this.ensureCtx();
    return new Promise((resolve) => {
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const pr = (tutor?.voice?.pitch || 1) * Math.max(0.8, Math.min(1.25, rate));
      src.playbackRate.value = pr;
      src.connect(this.analyser);
      const dur = buf.duration / pr;
      const start = ctx.currentTime;
      let raf = 0;
      const tick = () => {
        if (my !== this.token) return;
        const el = ctx.currentTime - start;
        this.analyser.getByteFrequencyData(this.freq);
        let sum = 0;
        for (let k = 2; k < 60; k++) sum += this.freq[k];
        const level = Math.min(1, sum / (58 * 150));
        const vis = level < 0.12 ? "closed" : visemeAt(text, Math.min(0.999, el / dur));
        this.onFrame({ speaking: true, viseme: vis, level });
        raf = requestAnimationFrame(tick);
      };
      src.onended = () => { cancelAnimationFrame(raf); resolve(); };
      this.current = { stop: () => { try { src.stop(); } catch (e) { /* */ } cancelAnimationFrame(raf); resolve(); } };
      src.start();
      raf = requestAnimationFrame(tick);
    });
  }
}

// ხმოვანი შეკითხვის ამოცნობა (Chrome / Edge: ka-GE)
export function speechRecognitionSupported() {
  return !!(window.SpeechRecognition || window.webkitSpeechRecognition);
}

export function listenOnce({ lang = "ka-GE", onInterim } = {}) {
  return new Promise((resolve, reject) => {
    const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) return reject(new Error("ამ ბრაუზერში ხმოვანი ამოცნობა არ არის. გამოიყენე Chrome ან Edge, ან დაწერე კითხვა."));
    const r = new SR();
    r.lang = lang;
    r.interimResults = true;
    r.maxAlternatives = 1;
    let final = "";
    r.onresult = (e) => {
      let interim = "";
      for (let i = e.resultIndex; i < e.results.length; i++) {
        const tr = e.results[i][0].transcript;
        if (e.results[i].isFinal) final += tr; else interim += tr;
      }
      onInterim?.(final + interim);
    };
    r.onerror = (e) => reject(new Error(e.error === "not-allowed" ? "მიკროფონზე წვდომა არ არის დაშვებული." : e.error === "no-speech" ? "ხმა ვერ გავიგე. სცადე კიდევ ერთხელ." : "ხმის ამოცნობის შეცდომა: " + e.error));
    r.onend = () => resolve(final.trim());
    r.start();
    listenOnce.current = r;
  });
}
