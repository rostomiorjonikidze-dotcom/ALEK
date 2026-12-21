// საგანმანათლებლო ვიდეოს გენერაცია: გაკვეთილი თავად „ითამაშება“ (მასწავლებელი, სლაიდები, დაფა, ხმა)
// და ჩაიწერება ბრაუზერში (MediaRecorder). MP4 — სადაც ბრაუზერი მხარს უჭერს (Chrome/Edge 126+, Safari), სხვაგან — WebM.
import { renderVisual } from "./visuals.js";
import { displayText } from "./voice.js";

const W = 1280, H = 720;

function pickMime() {
  const c = ["video/mp4;codecs=avc1.42E01E,mp4a.40.2", "video/mp4;codecs=avc1,opus", "video/mp4", "video/webm;codecs=vp9,opus", "video/webm;codecs=vp8,opus", "video/webm"];
  return c.find((m) => window.MediaRecorder && MediaRecorder.isTypeSupported(m)) || "";
}

function svgToImage(svgStr) {
  return new Promise((res) => {
    if (!svgStr) return res(null);
    const s = svgStr.replace(/var\(--font-serif\)/g, "Noto Serif Georgian, serif").replace("<svg ", '<svg xmlns="http://www.w3.org/2000/svg" ');
    const img = new Image();
    img.onload = () => res(img);
    img.onerror = () => res(null);
    img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(s);
  });
}

function wrap(ctx, text, x, y, maxW, lh, maxLines = 4) {
  const words = String(text).split(/\s+/);
  let line = "", n = 0;
  for (const w of words) {
    const t = line ? line + " " + w : w;
    if (ctx.measureText(t).width > maxW && line) {
      ctx.fillText(line, x, y); y += lh; line = w;
      if (++n >= maxLines - 1) { ctx.fillText(line + (words.indexOf(w) < words.length - 1 ? "…" : ""), x, y); return y + lh; }
    } else line = t;
  }
  if (line) ctx.fillText(line, x, y);
  return y + lh;
}

export async function recordLesson({ lesson, tutor, stage, voice, say, root, setSlide, setBoard }) {
  if (!window.MediaRecorder) { alert("ამ ბრაუზერს ვიდეოს ჩაწერა არ შეუძლია. გამოიყენე Chrome, Edge ან Safari."); return; }
  const mime = pickMime();
  const isMp4 = mime.startsWith("video/mp4");
  const modal = document.createElement("div");
  modal.className = "modal-bg";
  modal.innerHTML = `<div class="modal"><h2 style="margin-top:0;font-family:var(--font-serif)">გაკვეთილის ვიდეოდ შენახვა</h2>
    <p class="muted">მასწავლებელი ჩაატარებს გაკვეთილს (სლაიდები და დაფა) და ბრაუზერი ჩაწერს ვიდეოს ხმით. ფორმატი: <b>${isMp4 ? "MP4" : "WebM (ეს ბრაუზერი MP4-ს ვერ წერს — გამოიყენე Chrome/Edge 126+ ან Safari)"}</b>.</p>
    <p class="notice warn">ჩაწერისთვის გამოიყენება Piper „Natia“ ხმა (ბრაუზერის სისტემური ხმის ჩაწერა ტექნიკურად შეუძლებელია). პირველად ხმის ჩამოტვირთვას დაახლ. 63 მბ სჭირდება.</p>
    <canvas id="recCanvas" width="${W}" height="${H}" style="width:100%;border-radius:12px;border:1px solid var(--border-subtle);background:#FBF7EE"></canvas>
    <p id="recStatus" class="small muted">მზადაა.</p>
    <div class="row"><button class="btn btn-primary" id="recStart">ჩაწერის დაწყება</button><button class="btn" id="recStop" disabled>შეჩერება</button><span class="grow"></span><button class="btn btn-ghost" id="recClose">დახურვა</button></div>
    <div id="recOut"></div></div>`;
  document.body.appendChild(modal);
  const cv = modal.querySelector("#recCanvas"), ctx = cv.getContext("2d");
  const status = (t) => (modal.querySelector("#recStatus").textContent = t);
  let current = { kicker: "", title: lesson.title, body: lesson.subtitle || "", img: null, sub: "" };
  let raf = 0, rec = null, stop = false;

  const draw = () => {
    raf = requestAnimationFrame(draw);
    const g = ctx.createLinearGradient(0, 0, W, H); g.addColorStop(0, "#fffaf0"); g.addColorStop(.5, "#fbf3e3"); g.addColorStop(1, "#eef6f4");
    ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
    // tutor card
    ctx.save(); ctx.beginPath(); ctx.roundRect(32, 32, 340, 600, 22); ctx.clip();
    ctx.fillStyle = "#efe4cf"; ctx.fillRect(32, 32, 340, 600);
    stage.snapshotTo(ctx, 32 - 30, 32, 400, 711);
    const sg = ctx.createLinearGradient(0, 470, 0, 632); sg.addColorStop(0, "rgba(255,253,248,0)"); sg.addColorStop(.6, "rgba(255,253,248,.94)");
    ctx.fillStyle = sg; ctx.fillRect(32, 470, 340, 162); ctx.restore();
    ctx.fillStyle = "#193b44"; ctx.font = "700 30px 'Noto Serif Georgian', serif"; ctx.fillText(tutor.name, 54, 590);
    ctx.fillStyle = "#4F5861"; ctx.font = "15px 'Noto Sans Georgian', sans-serif"; wrap(ctx, tutor.title, 54, 616, 300, 18, 1);
    // slide
    ctx.fillStyle = "#925a1b"; ctx.font = "italic 500 22px 'Noto Serif Georgian', serif"; ctx.fillText(current.kicker, 410, 86);
    ctx.fillStyle = "#193b44"; ctx.font = "700 40px 'Noto Serif Georgian', serif"; const y1 = wrap(ctx, current.title, 410, 140, 820, 50, 2);
    ctx.fillStyle = "#4F5861"; ctx.font = "20px 'Noto Sans Georgian', sans-serif"; wrap(ctx, current.body, 410, y1 + 6, 820, 30, 3);
    if (current.img) { const ih = 330, iw = (current.img.width / current.img.height) * ih || 600; ctx.drawImage(current.img, 410 + (820 - Math.min(820, iw)) / 2, 268, Math.min(820, iw), ih); }
    // subtitle bar
    ctx.fillStyle = "rgba(25,59,68,.86)"; ctx.beginPath(); ctx.roundRect(32, 648, W - 64, 56, 14); ctx.fill();
    ctx.fillStyle = "#fff"; ctx.font = "500 20px 'Noto Sans Georgian', sans-serif"; wrap(ctx, current.sub, 52, 683, W - 104, 24, 1);
    ctx.fillStyle = "#925a1b"; ctx.font = "600 14px 'Noto Sans Georgian', sans-serif"; ctx.fillText("MIMO AI SCHOOL", W - 180, 26);
  };
  draw();

  const setFrame = async (kicker, title, body, visual, sub) => { current = { kicker, title, body: displayText(body || ""), img: await svgToImage(renderVisual(visual)), sub: displayText(sub || "") }; };
  const speak = async (text) => { current.sub = displayText(text); if (stop) return false; return say(text); };

  modal.querySelector("#recClose").addEventListener("click", () => { stop = true; voice.stop(); rec?.state === "recording" && rec.stop(); cancelAnimationFrame(raf); modal.remove(); });
  modal.querySelector("#recStop").addEventListener("click", () => { stop = true; voice.stop(); });
  modal.querySelector("#recStart").addEventListener("click", async () => {
    modal.querySelector("#recStart").disabled = true; modal.querySelector("#recStop").disabled = false;
    const prevPref = voice.pref;
    const prevStatus = voice.onStatus;
    voice.setPref("piper");
    try {
      status("ქართული ხმა მზადდება…");
      voice.onStatus = (s) => { if (s.kind === "download") status(`ხმის ჩამოტვირთვა: ${s.pct}%`); };
      await voice.preload("ka");
      const stream = cv.captureStream(30);
      const audio = voice.getRecordStream();
      audio.getAudioTracks().forEach((t) => stream.addTrack(t));
      const chunks = [];
      rec = new MediaRecorder(stream, mime ? { mimeType: mime, videoBitsPerSecond: 2_500_000 } : undefined);
      rec.ondataavailable = (e) => e.data.size && chunks.push(e.data);
      const done = new Promise((r) => (rec.onstop = r));
      rec.start(1000);
      status("● მიმდინარეობს ჩაწერა…");
      await setFrame("MIMO AI SCHOOL", lesson.title, lesson.subtitle || "", lesson.slides[0]?.visual, lesson.intro);
      await speak(lesson.intro || lesson.title);
      for (let i = 0; i < lesson.slides.length && !stop; i++) {
        const s = lesson.slides[i];
        setSlide(i, -1);
        await setFrame(`${String(i + 1).padStart(2, "0")} — ${s.kicker || ""}`, s.title, s.body, s.visual, s.say);
        await speak(s.say);
        for (let k = 0; k < (s.points || []).length && !stop; k++) {
          setSlide(i, k);
          await setFrame(`${String(i + 1).padStart(2, "0")} — ${s.kicker || ""}`, s.points[k].label, s.body, s.points[k].visual || s.visual, s.points[k].say);
          await speak(s.points[k].say);
        }
      }
      for (let k = 0; k < (lesson.board?.steps.length || 0) && !stop; k++) {
        const st = lesson.board.steps[k];
        if (!st.visual) continue;
        setBoard(k);
        await setFrame("დაფა", st.label, lesson.board.title, st.visual, st.say);
        await speak(st.say);
      }
      if (!stop) { await setFrame("შეჯამება", "რა ვისწავლეთ", lesson.summary.join(" "), null, "მადლობა, რომ ჩემთან ერთად ისწავლე!"); await speak("მადლობა, რომ ჩემთან ერთად ისწავლე!"); }
      await new Promise((r) => setTimeout(r, 600));
      rec.stop();
      await done;
      const blob = new Blob(chunks, { type: mime || "video/webm" });
      const url = URL.createObjectURL(blob);
      const ext = isMp4 ? "mp4" : "webm";
      const name = `MIMO ${lesson.title}.${ext}`.replace(/[^\p{L}\p{N} ._-]/gu, "");
      modal.querySelector("#recOut").innerHTML = `<p class="notice ok">ვიდეო მზადაა (${(blob.size / 1048576).toFixed(1)} მბ, ${ext.toUpperCase()}).</p><video src="${url}" controls style="width:100%;border-radius:12px"></video><p><a class="btn btn-primary" href="${url}" download="${name}">ჩამოტვირთვა (${ext.toUpperCase()})</a></p>`;
      status(stop ? "ჩაწერა შეჩერდა — ნაწილობრივი ვიდეო შენახულია." : "დასრულდა.");
    } catch (e) {
      status("შეცდომა: " + (e.message || e));
    } finally {
      voice.setPref(prevPref);
      voice.onStatus = prevStatus;
      modal.querySelector("#recStop").disabled = true;
    }
  });
}
