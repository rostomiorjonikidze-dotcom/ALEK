// საკლასო ოთახი — Companion Space-ის განლაგება: მასწავლებელი მარცხნივ, სლაიდი/დაფა მარჯვნივ, მართვის პანელი ქვემოთ.
import { TUTORS, getTutor, tutorBase, applyTutorTheme } from "./tutors.js";
import { TutorStage } from "./stage.js";
import { Voice, displayText, listenOnce, speechRecognitionSupported } from "./voice.js";
import { renderVisual } from "./visuals.js";
import { buildItems, pick, rng } from "./exercises.js";
import { runExercises } from "./runner.js";
import { detectIntent, localAnswer, remoteAnswer } from "./qa.js";
import { icon } from "./icons.js";
import { store } from "./store.js";
import { SUBJECTS, GLOSSARY } from "./curriculum.js";

const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
export const voice = new Voice();
let active = null;

export function leaveClassroom() {
  if (active) { active.destroy(); active = null; }
}

export async function openClassroom(root, lesson, { nextLink = null, backLink = "#/" } = {}) {
  leaveClassroom();
  const ch = store.activeChild;
  const disabledTutors = store.settings.tutors?.disabled || [];
  let tutor = getTutor(ch?.tutor && !disabledTutors.includes(ch.tutor) ? ch.tutor : lesson.tutor);
  applyTutorTheme(tutor);
  const subj = SUBJECTS[lesson.subject] || { name: lesson.subject };
  let slideIdx = 0, pointIdx = -1, boardIdx = 0, tab = "lesson";
  let playing = false, playToken = 0, destroyed = false;
  let runner = null, session = null, completed = false;
  const chat = [];

  root.innerHTML = `
  <main class="classroom" id="classroom">
    <aside class="tutor-col" aria-label="მასწავლებელი">
      <div class="tutor-card" id="tutorCard">
        <img class="poster" id="tutorPoster" alt="" />
        <canvas id="tutorCanvas" width="720" height="1280" aria-hidden="true"></canvas>
        <div class="shade"></div>
        <span class="rig-badge" id="rigBadge" hidden>2.5D · ცოცხალი ტუჩები</span>
        <span class="voice-status" id="voiceStatus" hidden></span>
        <div class="ident"><div><strong id="tutorName"></strong><span id="tutorRole"></span></div><div class="wave" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i></div></div>
      </div>
      <div class="switcher" role="group" aria-label="მასწავლებლის არჩევა">${TUTORS.filter((t) => !disabledTutors.includes(t.id)).map((t) => `<button type="button" data-tutor="${t.id}" title="${esc(t.name)}" aria-label="${esc(t.name)}" aria-pressed="false"><img src="${tutorBase(t.id)}/thumb.webp" alt="" loading="lazy"/></button>`).join("")}</div>
      <section class="subtitle" aria-label="სუბტიტრები">
        <div class="subtitle-head"><span id="subSpeaker"></span><button class="icon-btn" id="replayBtn" title="გაიმეორე">${icon("again")}<span class="small">გაიმეორე</span></button></div>
        <p id="subText" aria-live="polite"></p>
      </section>
      <form class="ask-box" id="askForm" autocomplete="off">
        <button type="button" class="mic" id="micBtn" title="ხმით კითხვა (ქართულად)" aria-label="ხმით კითხვა">${icon("mic")}</button>
        <input id="askInput" name="q" placeholder="ჰკითხე მასწავლებელს…" aria-label="კითხვა მასწავლებელს" maxlength="400" />
        <button class="icon-btn" aria-label="გაგზავნა">${icon("send")}</button>
      </form>
      <div class="chat-log" id="chatLog" aria-live="polite"></div>
    </aside>
    <section class="lesson-col" aria-labelledby="lessonTitle">
      <div class="lesson-toolbar">
        <div><div class="crumbs"><b>${esc(subj.name)}</b> · ${lesson.grade} კლასი</div><h1 id="lessonTitle" style="margin:2px 0 0;font-family:var(--font-serif);font-size:22px">${esc(lesson.title)}</h1></div>
        <span class="grow"></span>
        <button class="btn btn-sm" id="recBtn" title="გაკვეთილის ვიდეოდ ჩაწერა">${icon("video")}ვიდეოდ შენახვა</button>
        <button class="btn btn-primary" id="teachBtn">${icon("chat")}ამიხსენი ეს გვერდი</button>
      </div>
      <div id="tabBody"></div>
    </section>
  </main>
  <footer class="dock">
    <div class="dock-left"><button class="play" id="playBtn" aria-label="დაწყება">${icon("play")}</button><span class="lbl" id="playLbl">დაწყება</span>
      <select id="speedSel" aria-label="სიჩქარე"><option value="0.85">0.85×</option><option value="1" selected>1.0×</option><option value="1.15">1.15×</option></select></div>
    <nav class="dock-tabs" aria-label="გაკვეთილის ნაწილები">
      ${[["lesson", "book", "გაკვეთილი"], ["board", "board", "დაფა"], ["practice", "game", "სავარჯიშო"], ["quiz", "quiz", "ტესტი"], ["tutors", "users", "მასწავლებლები"], ["summary", "notes", "შეჯამება"]].map(([k, ic, l]) => `<button type="button" data-tab="${k}" aria-pressed="false">${icon(ic)}<span>${l}</span></button>`).join("")}
    </nav>
    <div class="dock-right"><button class="round" id="prevBtn" aria-label="წინა">${icon("left")}</button><span class="idx" id="idxLbl"></span><button class="round" id="nextBtn" aria-label="შემდეგი">${icon("right")}</button></div>
  </footer>`;

  const $ = (id) => root.querySelector("#" + id);
  const stage = new TutorStage({ canvas: $("tutorCanvas"), poster: $("tutorPoster"), frame: $("tutorCard") });
  voice.onFrame = (f) => stage.setSpeech(f);
  voice.onStatus = (s) => {
    const el = $("voiceStatus"); if (!el) return;
    if (s.kind === "download") { el.hidden = false; el.textContent = `ქართული ხმა იტვირთება ${s.pct}%`; }
    else if (s.kind === "synth") { el.hidden = false; el.textContent = "ხმა მზადდება…"; }
    else if (s.kind === "error") { el.hidden = false; el.textContent = "ხმა ვერ ჩაირთო — სუბტიტრები მუშაობს"; }
    else el.hidden = true;
  };

  async function setTutor(id, greet = true) {
    tutor = getTutor(id);
    applyTutorTheme(tutor);
    $("tutorName").textContent = tutor.name;
    $("tutorRole").textContent = tutor.title;
    $("subSpeaker").textContent = tutor.name;
    root.querySelectorAll(".switcher button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.tutor === id)));
    await stage.setTutor(id);
    $("rigBadge").hidden = !tutor.rig;
    if (greet) say(tutor.greeting, "cheerful");
  }

  let lastLine = "";
  function say(text, emotion = "focused", opts = {}) {
    if (destroyed) return Promise.resolve(false);
    lastLine = text;
    $("subText").textContent = displayText(text);
    stage.setEmotion(emotion);
    const rate = parseFloat($("speedSel").value) * (opts.slow ? 0.88 : 1);
    return voice.speak(text, { tutor, rate }).then((r) => { if (!destroyed) stage.setEmotion("neutral"); return r; });
  }

  const teacher = {
    say: (t, e) => say(t, e),
    praise: () => say(pick(rng(Date.now()), tutor.praise), "praise"),
    retry: () => say(pick(rng(Date.now()), tutor.retry), "caring"),
    reexplain: (it) => say(`მოდი, ერთად ავხსნათ. ${it.explain}`, "caring", { slow: true }),
  };

  // ---------- tabs ----------
  function setTab(t) {
    tab = t;
    runner?.destroy(); runner = null;
    root.querySelectorAll(".dock-tabs button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.tab === t)));
    $("teachBtn").hidden = !(t === "lesson" || t === "board");
    renderTab();
  }

  function renderTab() {
    const body = $("tabBody");
    if (tab === "lesson") {
      const s = lesson.slides[slideIdx];
      const vis = pointIdx >= 0 && s.points?.[pointIdx]?.visual ? s.points[pointIdx].visual : s.visual;
      body.innerHTML = `
        <article class="slide-card" data-testid="slide">
          <div class="slide-text"><div class="kicker"><em>${String(slideIdx + 1).padStart(2, "0")}</em><hr/><span>${esc(s.kicker || "")}</span></div>
            <h2>${esc(s.title)}</h2><p>${esc(s.body || "")}</p>${s.formula ? `<div class="formula">${esc(s.formula)}</div>` : ""}</div>
          <div class="slide-visual" id="slideVisual">${renderVisual(vis)}</div>
        </article>
        <div class="points">${(s.points || []).map((p, k) => `<button type="button" data-pt="${k}" class="${k === pointIdx ? "is-active" : ""}"><i>${String(k + 1).padStart(2, "0")}</i>${esc(p.label)}</button>`).join("")}
          <span class="grow"></span><button class="link" id="whyBtn">რატომ? →</button><button class="link" id="simpleBtn">უფრო მარტივად →</button></div>
        <nav class="thumbs" aria-label="სლაიდები">${lesson.slides.map((x, k) => `<button type="button" data-sl="${k}" aria-pressed="${k === slideIdx}" style="position:relative"><em>${String(k + 1).padStart(2, "0")}</em><span>${esc(x.title)}</span></button>`).join("")}</nav>`;
      body.querySelectorAll("[data-pt]").forEach((b) => b.addEventListener("click", () => { stopPlay(); pointIdx = +b.dataset.pt; renderTab(); say(s.points[pointIdx].say); }));
      body.querySelectorAll("[data-sl]").forEach((b) => b.addEventListener("click", () => { stopPlay(); goSlide(+b.dataset.sl, true); }));
      $("whyBtn").addEventListener("click", () => { stopPlay(); say(s.why || s.say, "thinking"); });
      $("simpleBtn").addEventListener("click", () => { stopPlay(); say(s.simple || s.say, "caring", { slow: true }); });
    } else if (tab === "board") {
      const b = lesson.board;
      body.innerHTML = `<div class="row" style="margin-bottom:10px"><h2 style="margin:0;font-family:var(--font-serif);font-size:20px">${esc(b?.title || "დაფა")}</h2></div>
        <div class="board-steps">${(b?.steps || []).map((st, k) => `<button type="button" data-bs="${k}" aria-pressed="${k === boardIdx}">${k + 1}. ${esc(st.label)}</button>`).join("")}</div>
        <div class="board-wrap" style="margin-top:12px" data-testid="board"><div class="grid-bg"></div><div id="boardSvg" style="position:absolute;inset:6% 8%">${b ? renderVisual(boardStep(boardIdx).visual) : ""}</div>
          <canvas class="ink" id="ink"></canvas>
          <div class="board-tools"><button data-tool="pen" aria-pressed="true" title="კალამი">${icon("pen")}</button><button data-tool="eraser" aria-pressed="false" title="საშლელი">${icon("eraser")}</button>
          ${["#193b44", "#C4497A", "#146b6a", "#D98B0A"].map((c) => `<button data-color="${c}" title="ფერი"><span class="sw" style="background:${c}"></span></button>`).join("")}<button data-tool="clear" title="გასუფთავება">${icon("trash")}</button></div></div>`;
      body.querySelectorAll("[data-bs]").forEach((x) => x.addEventListener("click", () => { stopPlay(); boardIdx = +x.dataset.bs; renderTab(); say(boardStep(boardIdx).say); }));
      setupInk($("ink"), body.querySelector(".board-tools"));
    } else if (tab === "practice" || tab === "quiz") {
      const spec = lesson[tab];
      const seed = `${lesson.id}:${tab}:${Date.now() >> 16}`;
      const items = buildItems(spec.spec, seed, spec.count);
      if (!items.length) { body.innerHTML = `<div class="ex-card"><p class="notice">ამ გაკვეთილისთვის სავარჯიშოები ვერ შეიქმნა (ტექსტში საკმარისი მასალა არ არის). სცადე „დაფა“ ან „ამიხსენი ეს გვერდი“.</p></div>`; return updateIdx(); }
      body.innerHTML = `<div id="exHost"></div>`;
      runner = runExercises($("exHost"), { items, mode: tab === "quiz" ? "quiz" : "practice", title: tab === "quiz" ? "ტესტი" : "სავარჯიშო", teacher,
        onDone: async (r) => {
          await store.saveResult({ lesson, kind: tab, score: r.score, total: r.total, weak: r.weak });
          if (tab === "quiz") { completed = true; await store.endSession(session, true); }
          say(r.pct >= 90 ? `${r.score} ${r.total}-დან! ${pick(rng(Date.now()), tutor.praise)}` : r.pct >= 60 ? `${r.score} ${r.total}-დან. კარგი შედეგია, შეცდომებს ერთად გავიმეორებთ.` : `${r.score} ${r.total}-დან. არაუშავს — რთული საკითხები კიდევ ერთხელ, ნელა ავხსნათ.`, r.pct >= 60 ? "praise" : "caring");
        } });
    } else if (tab === "tutors") {
      body.innerHTML = `<p class="lead" style="margin-top:0">აირჩიე მასწავლებელი — თითოეულს საკუთარი ხასიათი და ხმის ტემბრი აქვს. „2.5D“ ნიშნულიანებს ტუჩები ხმასთან ერთად მოძრაობს.</p>
        <div class="roster">${TUTORS.filter((t) => !disabledTutors.includes(t.id)).map((t) => `<button class="t" data-pick="${t.id}"><img src="${tutorBase(t.id)}/anchor.webp" alt="" loading="lazy"/><div><strong>${esc(t.name)}</strong><span>${esc(t.title)}</span><br><span class="tag" style="margin-top:6px">${esc(t.tagline)}</span>${t.rig ? ' <span class="tag ok">2.5D</span>' : ""}</div></button>`).join("")}</div>`;
      body.querySelectorAll("[data-pick]").forEach((b) => b.addEventListener("click", async () => {
        await setTutor(b.dataset.pick);
        if (store.online && store.activeChild) store.updateChild(store.activeChild.id, { tutor: b.dataset.pick }).catch(() => {});
        window.scrollTo({ top: 0, behavior: "smooth" });
      }));
    } else if (tab === "summary") {
      body.innerHTML = `<div class="ex-card"><h2 style="margin:0;font-family:var(--font-serif)">რა ვისწავლეთ</h2>
        <ul style="line-height:1.9;font-size:17px">${lesson.summary.map((x) => `<li>${esc(x)}</li>`).join("")}</ul>
        <h3>გაკვეთილის მიზნები</h3><ul class="muted">${(lesson.goals || []).map((g) => `<li>${esc(g)}</li>`).join("")}</ul>
        <div id="sumStats" class="muted small"></div>
        <div class="ex-actions"><button class="btn" id="sumSay">${icon("volume")}მომისმინე შეჯამება</button><button class="btn" id="sumQuiz">${icon("quiz")}ტესტის გავლა</button><span class="grow"></span>${nextLink ? `<a class="btn btn-primary" href="${nextLink}">შემდეგი გაკვეთილი ${icon("right")}</a>` : `<a class="btn btn-primary" href="${backLink}">დასრულება</a>`}</div></div>`;
      $("sumSay").addEventListener("click", () => say("დღეს ვისწავლეთ: " + lesson.summary.join(" "), "cheerful"));
      $("sumQuiz").addEventListener("click", () => setTab("quiz"));
      store.progress(store.activeChild?.id).then(({ results }) => {
        const mine = results.filter((r) => r.lesson_id === lesson.id);
        if (!mine.length || !$("sumStats")) return;
        const best = Math.max(...mine.map((r) => Math.round((r.score / r.total) * 100)));
        $("sumStats").textContent = `ამ გაკვეთილზე შენახული შედეგები: ${mine.length}. საუკეთესო: ${best}%.`;
      });
    }
    updateIdx();
  }

  function updateIdx() {
    const n = lesson.slides.length;
    if (tab === "lesson") $("idxLbl").textContent = `${slideIdx + 1} / ${n}`;
    else if (tab === "board") $("idxLbl").textContent = `${boardIdx + 1} / ${lesson.board?.steps.length || 1}`;
    else $("idxLbl").textContent = "";
    $("prevBtn").disabled = !((tab === "lesson" && slideIdx > 0) || (tab === "board" && boardIdx > 0));
    $("nextBtn").disabled = !(tab === "lesson" || tab === "board");
  }

  function goSlide(k, speak) {
    slideIdx = Math.max(0, Math.min(lesson.slides.length - 1, k));
    pointIdx = -1;
    if (tab !== "lesson") setTab("lesson"); else renderTab();
    if (speak) say(lesson.slides[slideIdx].say);
  }

  function boardStep(k) {
    const st = lesson.board.steps[k];
    if (!st.exampleFrom || !lesson.practice) return st;
    const ex = buildItems(lesson.practice.spec, lesson.id + ":board", 1)[0];
    if (!ex) return st;
    return { ...st, visual: ex.hint || ex.visual || st.visual, say: `${st.say} ${ex.say || ex.prompt} პასუხი: ${ex.answer}. ${ex.sayExplain || ex.explain}` };
  }

  // ---------- ink ----------
  function setupInk(cv, tools) {
    const ctx = cv.getContext("2d");
    const fit = () => { const r = cv.getBoundingClientRect(); const d = devicePixelRatio || 1; const img = cv.width ? ctx.getImageData(0, 0, cv.width, cv.height) : null; cv.width = r.width * d; cv.height = r.height * d; ctx.scale(d, d); if (img) ctx.putImageData(img, 0, 0); };
    fit();
    let mode = "pen", color = "#193b44", drawing = false, last = null;
    const pos = (e) => { const r = cv.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
    cv.addEventListener("pointerdown", (e) => { drawing = true; last = pos(e); cv.setPointerCapture(e.pointerId); });
    cv.addEventListener("pointermove", (e) => {
      if (!drawing) return;
      const p = pos(e);
      ctx.globalCompositeOperation = mode === "eraser" ? "destination-out" : "source-over";
      ctx.strokeStyle = color; ctx.lineWidth = mode === "eraser" ? 22 : 4; ctx.lineCap = "round"; ctx.lineJoin = "round";
      ctx.beginPath(); ctx.moveTo(...last); ctx.lineTo(...p); ctx.stroke(); last = p;
    });
    cv.addEventListener("pointerup", () => (drawing = false));
    tools.addEventListener("click", (e) => {
      const b = e.target.closest("button"); if (!b) return;
      if (b.dataset.color) { color = b.dataset.color; mode = "pen"; }
      if (b.dataset.tool === "clear") { ctx.clearRect(0, 0, cv.width, cv.height); return; }
      if (b.dataset.tool) mode = b.dataset.tool;
      tools.querySelectorAll("[data-tool]").forEach((x) => x.setAttribute("aria-pressed", String(x.dataset.tool === mode)));
    });
  }

  // ---------- auto lesson ----------
  function setPlayUI() { $("playBtn").innerHTML = icon(playing ? "pause" : "play"); $("playLbl").textContent = playing ? "პაუზა" : "დაწყება"; }
  function stopPlay() { if (playing) { playing = false; playToken++; setPlayUI(); } voice.stop(); }
  async function play() {
    playing = true; setPlayUI();
    const my = ++playToken;
    const ok = async (p) => (await p) && my === playToken && !destroyed;
    if (tab !== "lesson" && tab !== "board") setTab("lesson");
    if (tab === "lesson") {
      if (slideIdx === 0 && pointIdx === -1 && !(await ok(say(lesson.intro, "cheerful")))) return;
      for (; slideIdx < lesson.slides.length; slideIdx++) {
        const s = lesson.slides[slideIdx];
        pointIdx = -1; renderTab();
        if (!(await ok(say(s.say)))) return;
        for (let k = 0; k < (s.points || []).length; k++) {
          pointIdx = k; renderTab();
          if (!(await ok(say(s.points[k].say)))) return;
        }
      }
      slideIdx = lesson.slides.length - 1;
      if (lesson.board) { boardIdx = 0; setTab("board"); }
    }
    if (tab === "board" && lesson.board) {
      for (; boardIdx < lesson.board.steps.length; boardIdx++) {
        renderTab();
        if (!(await ok(say(boardStep(boardIdx).say)))) return;
      }
      boardIdx = lesson.board.steps.length - 1;
    }
    playing = false; setPlayUI();
    setTab("practice");
  }

  // ---------- questions ----------
  function addChat(kind, text) {
    chat.push({ kind, text });
    $("chatLog").innerHTML = chat.slice(-8).map((m) => `<div class="${m.kind}">${esc(m.text)}</div>`).join("");
    $("chatLog").scrollTop = 1e6;
  }
  async function ask(q) {
    q = q.trim(); if (!q) return;
    const wasPlaying = playing;
    stopPlay();
    addChat("q", q);
    const s = lesson.slides[slideIdx];
    const intent = detectIntent(q);
    let a = null, emo = "focused", slow = false;
    if (intent === "repeat") { a = s.simple || s.say; emo = "caring"; slow = true; }
    else if (intent === "why") a = s.why || s.say;
    else if (intent === "example") {
      const ex = lesson.practice ? buildItems(lesson.practice.spec, Date.now(), 1)[0] : null;
      a = ex ? `აი, მაგალითი: ${ex.prompt} პასუხი: ${ex.answer}. ${ex.explain}` : s.say;
      if (ex?.visual && tab === "lesson") { const v = $("slideVisual"); if (v) v.innerHTML = renderVisual(ex.hint || ex.visual); }
    }
    else if (intent === "answer") a = "პასუხს ერთად ვიპოვით! დააჭირე „მინიშნებას“ სავარჯიშოში და ნაბიჯ-ნაბიჯ გავიაროთ.";
    else if (intent === "hello") a = tutor.greeting;
    else if (intent === "thanks") { a = "არაფრის! შენ ძალიან კარგად სწავლობ."; emo = "cheerful"; }
    else if (intent === "who") a = `მე ${tutor.name} ვარ — ${tutor.title}. ${tutor.tagline}.`;
    else if (intent === "next") { a = "კარგი, გავაგრძელოთ!"; setTimeout(() => goSlide(slideIdx + 1, true), 1200); }
    if (!a) a = localAnswer(q, { lesson, glossary: GLOSSARY });
    if (!a && store.settings.ai?.remote_enabled) { $("subText").textContent = "ვფიქრობ…"; stage.setEmotion("thinking"); a = await remoteAnswer(q, { lesson, grade: lesson.grade, tutor }); }
    if (!a) {
      a = "კარგი კითხვაა! ამ კითხვაზე ზუსტი პასუხი ჯერ არ ვიცი, ამიტომ შენს კითხვას შევინახავ და მასწავლებლები დაამატებენ პასუხს. მანამდე შეგიძლია მკითხო: „რატომ?“, „მაგალითი მაჩვენე“ ან „გაიმეორე უფრო მარტივად“.";
      emo = "thinking";
      store.logQuestion(lesson, q).catch(() => {});
    }
    addChat("a", displayText(a));
    await say(a, emo, { slow });
    if (wasPlaying && intent !== "next") play();
  }

  // ---------- video recording ----------
  async function record() {
    stopPlay();
    const { recordLesson } = await import("./recorder.js");
    await recordLesson({ lesson, tutor, stage, voice, say, root, setSlide: (k, p) => { slideIdx = k; pointIdx = p; setTab("lesson"); }, setBoard: (k) => { boardIdx = k; setTab("board"); } });
  }

  // ---------- wire ----------
  root.querySelectorAll(".switcher button").forEach((b) => b.addEventListener("click", () => { stopPlay(); setTutor(b.dataset.tutor); }));
  root.querySelectorAll(".dock-tabs button").forEach((b) => b.addEventListener("click", () => { stopPlay(); setTab(b.dataset.tab); }));
  $("playBtn").addEventListener("click", () => { voice.ensureCtx(); playing ? stopPlay() : play(); });
  $("prevBtn").addEventListener("click", () => { stopPlay(); if (tab === "lesson") goSlide(slideIdx - 1, true); else if (tab === "board") { boardIdx = Math.max(0, boardIdx - 1); renderTab(); say(boardStep(boardIdx).say); } });
  $("nextBtn").addEventListener("click", () => {
    stopPlay();
    if (tab === "lesson") { if (slideIdx < lesson.slides.length - 1) goSlide(slideIdx + 1, true); else if (lesson.board) { boardIdx = 0; setTab("board"); say(boardStep(0).say); } else setTab("practice"); }
    else if (tab === "board") { if (boardIdx < lesson.board.steps.length - 1) { boardIdx++; renderTab(); say(boardStep(boardIdx).say); } else setTab("practice"); }
  });
  $("teachBtn").addEventListener("click", () => { voice.ensureCtx(); stopPlay(); if (tab === "board") say(boardStep(boardIdx).say); else say(lesson.slides[slideIdx].say); });
  $("replayBtn").addEventListener("click", () => { stopPlay(); if (lastLine) say(lastLine); });
  $("recBtn").addEventListener("click", record);
  $("askForm").addEventListener("submit", (e) => { e.preventDefault(); voice.ensureCtx(); const q = $("askInput").value; $("askInput").value = ""; ask(q); });
  $("micBtn").addEventListener("click", async () => {
    stopPlay();
    if (!speechRecognitionSupported()) { addChat("a", "ამ ბრაუზერში ხმოვანი კითხვა არ მუშაობს. გამოიყენე Chrome ან Edge, ან დაწერე კითხვა."); return; }
    const mb = $("micBtn"); mb.classList.add("is-on");
    try { const t = await listenOnce({ lang: "ka-GE", onInterim: (x) => ($("askInput").value = x) }); $("askInput").value = ""; if (t) ask(t); }
    catch (err) { addChat("a", err.message); }
    finally { mb.classList.remove("is-on"); }
  });
  const onKey = (e) => {
    if (e.target.closest("input,textarea,select")) return;
    if (e.key === " ") { e.preventDefault(); $("playBtn").click(); }
    else if (e.key === "ArrowRight") $("nextBtn").click();
    else if (e.key === "ArrowLeft") $("prevBtn").click();
  };
  document.addEventListener("keydown", onKey);

  await setTutor(tutor.id, false);
  $("subText").textContent = `${tutor.greeting} დააჭირე ▶ „დაწყება“ ან „ამიხსენი ეს გვერდი“.`;
  setTab("lesson");
  session = await store.startSession(lesson);
  if (voice.engineFor("ka") === "piper" && !navigator.connection?.saveData) voice.preload("ka").catch(() => {});

  active = {
    destroy() {
      destroyed = true; playToken++; voice.stop(); runner?.destroy();
      cancelAnimationFrame(stage.raf);
      document.removeEventListener("keydown", onKey);
      if (!completed) store.endSession(session, false);
    },
    api: { say, ask, setTab, goSlide, stage, get tutor() { return tutor; } },
  };
  window.__mimo = active.api;
  return active;
}
