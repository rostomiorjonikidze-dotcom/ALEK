import { store, CONSENT_VERSION, isoWeek } from "./store.js";
import { TUTORS, tutorBase, getTutor, applyTutorTheme } from "./tutors.js";
import { SUBJECTS, SUBJECT_ORDER, unitsFor, buildUnitLesson, scheduleFor, weeklyExam, weekKey, defaultCalendar, dayStatus, HOLIDAYS } from "./curriculum.js";
import { openClassroom, leaveClassroom, voice } from "./classroom.js";
import { buildItems, shuffle, rng } from "./exercises.js";
import { runExercises } from "./runner.js";
import { icon, LOGO } from "./icons.js";
import flagship from "./lessons/flagship.js";

const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const app = document.getElementById("app");
const ymd = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
const parseYmd = (s) => { const [y, m, d] = s.split("-").map(Number); return new Date(y, m - 1, d); };
const DOW = ["კვირა", "ორშაბათი", "სამშაბათი", "ოთხშაბათი", "ხუთშაბათი", "პარასკევი", "შაბათი"];
const MONTHS = ["იანვარი", "თებერვალი", "მარტი", "აპრილი", "მაისი", "ივნისი", "ივლისი", "აგვისტო", "სექტემბერი", "ოქტომბერი", "ნოემბერი", "დეკემბერი"];
const fmtDate = (d) => `${d.getDate()} ${MONTHS[d.getMonth()]}`;
const level = (pct) => (pct >= 90 ? ["შესანიშნავი", "ok"] : pct >= 70 ? ["კარგი", "ok"] : pct >= 50 ? ["დამაკმაყოფილებელი", "warn"] : ["საჭიროებს გამეორებას", "bad"]);

export function toast(msg, ms = 3200) {
  const t = document.createElement("div");
  t.className = "toast"; t.textContent = msg; t.setAttribute("role", "status");
  document.body.appendChild(t); setTimeout(() => t.remove(), ms);
}

// ---------------- shell ----------------
function shell(active, inner, { dock = false } = {}) {
  const u = store.profile;
  const ch = store.activeChild;
  return `<header class="topbar">
    <a class="brand" href="#/">${LOGO}<div><strong>MIMO AI SCHOOL</strong><br><small>ქართული ვირტუალური სკოლა</small></div></a>
    <nav class="topnav" aria-label="მთავარი მენიუ">
      ${[["home", "#/", "home", "მთავარი"], ["grades", "#/grade/" + (ch?.grade || 1), "book", "კლასები"], ["calendar", "#/calendar/" + (ch?.grade || 1), "cal", "კალენდარი"], ["tutors", "#/tutors", "users", "მასწავლებლები"], ["cabinet", "#/cabinet", "user", "კაბინეტი"]]
        .map(([k, h, ic, l]) => `<a href="${h}" class="${active === k ? "is-active" : ""}">${icon(ic)}<span class="t">${l}</span></a>`).join("")}
    </nav>
    <div class="top-actions">
      <button class="icon-btn" id="muteBtn" aria-pressed="${voice.muted}" title="${voice.muted ? "ხმის ჩართვა" : "ხმის გამორთვა"}" aria-label="ხმა">${icon(voice.muted ? "mute" : "volume")}</button>
      <a class="icon-btn hide-sm" href="#/settings" title="პარამეტრები" aria-label="პარამეტრები">${icon("settings")}</a>
      ${u ? `<a class="user-chip" href="#/cabinet"><span class="dot">${esc((ch?.nickname || u.display_name)[0])}</span><span class="hide-sm">${esc(ch ? ch.nickname : u.display_name)}</span></a>` : `<a class="btn btn-sm" href="#/login">შესვლა</a>`}
    </div>
  </header>${inner}${dock ? "" : footer()}`;
}
function footer() {
  return `<footer class="footer">MIMO AI SCHOOL · დაფუძნებულია <a href="https://github.com/Johnson-Durui/Companion-Space" target="_blank" rel="noopener">Companion Space</a>-ზე (Apache-2.0). პერსონაჟების სურათები AI-ით შექმნილია (Apache-2.0).
    ქართული ხმა: Piper „Natia“ (მხოლოდ არაკომერციული გამოყენება) ან მოწყობილობის სისტემური ხმა. <a href="#/privacy">კონფიდენციალურობა და პირობები</a> · <a href="#/licenses">ლიცენზიები</a></footer>`;
}
function wireShell() {
  document.getElementById("muteBtn")?.addEventListener("click", (e) => {
    voice.setMuted(!voice.muted);
    e.currentTarget.setAttribute("aria-pressed", String(voice.muted));
    e.currentTarget.innerHTML = icon(voice.muted ? "mute" : "volume");
    toast(voice.muted ? "ხმა გამორთულია (სუბტიტრები რჩება)" : "ხმა ჩართულია");
  });
}

// ---------------- lessons ----------------
export async function resolveLesson(id) {
  if (id === flagship.id) return flagship;
  let m = id.match(/^c-(\d)-(\w+)-(\d+)-(\d+)$/);
  if (m) {
    const [, g, s, u, d] = m;
    const units = unitsFor(+g, s);
    if (units[+u]?.flagship && +d % 4 === 0) return { ...flagship };
    return buildUnitLesson(+g, s, +u, +d);
  }
  m = id.match(/^custom-(.+)$/);
  if (m) return await store.getCustomLesson(m[1]);
  if (id.startsWith("imported-")) { try { return JSON.parse(sessionStorage.getItem("mimo.imported") || "null"); } catch (e) { return null; } }
  return null;
}
function nextLessonLink(lesson) {
  if (lesson.id === flagship.id) return "#/lesson/c-1-math-3-0";
  if (lesson.unitIdx === undefined) return null;
  const units = unitsFor(lesson.grade, lesson.subject);
  return lesson.unitIdx + 1 < units.length ? `#/lesson/c-${lesson.grade}-${lesson.subject}-${lesson.unitIdx + 1}-0` : null;
}

// ---------------- pages ----------------
const pages = {};

pages.home = () => {
  const ch = store.activeChild;
  const g = ch?.grade || 1;
  const today = scheduleFor(g, new Date(), store.settings);
  const picks = ["jimingge", "luzhixing", "yuwanci", "xuechuan", "chutang"].map(getTutor);
  return shell("home", `<main class="page">
    <section class="hero">
      <div>
        <span class="tag">I–V კლასი · ეროვნული სასწავლო გეგმა · 7 საგანი</span>
        <h1>ისწავლე ქართულად — შენი ვირტუალური მასწავლებლით</h1>
        <p class="lead">19 მასწავლებელი, ინტერაქტიული დაფა, სავარჯიშოები, ყოველკვირეული გამოცდები და მშობლის კაბინეტი. დაუსვი კითხვა ხმით ან წერილობით — ნებისმიერ დროს.</p>
        <div class="row" style="margin-top:18px">
          <a class="btn btn-primary" href="#/lesson/${flagship.id}" data-testid="start-flagship">${icon("play")}პირველი გაკვეთილი: შეკრება</a>
          <a class="btn" href="#/grade/${g}">${icon("book")}${g} კლასის საგნები</a>
        </div>
        ${!store.online ? `<p class="small muted" style="margin-top:14px">სტუმრად სწავლისას პროგრესი მხოლოდ ამ მოწყობილობაზე ინახება. <a href="#/register">მშობლის ანგარიში</a> დაგეხმარებათ შედეგების თვალყურის დევნებაში.</p>` : ""}
      </div>
      <div class="hero-art" aria-hidden="true">
        ${picks.map((t, i) => `<img src="${tutorBase(t.id)}/anchor.webp" alt="" style="width:${i === 0 ? 46 : 30}%;height:${i === 0 ? 92 : 46}%;left:${[27, 0, 0, 76, 76][i]}%;top:${[4, 0, 52, 0, 52][i]}%;z-index:${i === 0 ? 2 : 1}"/>`).join("")}
      </div>
    </section>
    <h2>დღევანდელი გაკვეთილები — ${g} კლასი</h2>
    ${today.off ? `<p class="notice">${fmtDate(new Date())}: დღეს სასწავლო დღე არ არის (${esc(today.reason)}). შეგიძლია აირჩიო ნებისმიერი თემა <a href="#/grade/${g}">საგნების გვერდზე</a>.</p>` :
      `<div class="cards">${today.slots.map((s) => `<a class="card link" href="#/lesson/${s.lessonId}"><span class="subj-dot" style="background:${SUBJECTS[s.subject].color}22;color:${SUBJECTS[s.subject].color}">${SUBJECTS[s.subject].icon}</span><div class="meta">${s.order}. ${esc(SUBJECTS[s.subject].short)}</div><h3>${esc(s.title)}</h3></a>`).join("")}</div>`}
    <h2>კლასები</h2>
    <div class="cards">${[1, 2, 3, 4, 5].map((k) => `<a class="card link" href="#/grade/${k}"><h3 style="font-family:var(--font-serif);font-size:22px">${k} კლასი</h3><div class="meta">${SUBJECT_ORDER.reduce((n, s) => n + unitsFor(k, s).length, 0)} თემა · 7 საგანი</div></a>`).join("")}</div>
  </main>`);
};

pages.grade = ([g]) => {
  g = Math.max(1, Math.min(5, +g || 1));
  const en = store.settings.subjects || {};
  return shell("grades", `<main class="page">
    <div class="row"><div><span class="tag">ეროვნული სასწავლო გეგმა</span><h1>${g} კლასი</h1></div><span class="grow"></span>
      <a class="btn" href="#/calendar/${g}">${icon("cal")}კალენდარი</a><a class="btn btn-primary" href="#/exam/${g}/${weekKey(new Date())}">${icon("quiz")}ამ კვირის გამოცდა</a></div>
    <div class="tabs" role="tablist">${[1, 2, 3, 4, 5].map((k) => `<button onclick="location.hash='#/grade/${k}'" aria-pressed="${k === g}">${k} კლასი</button>`).join("")}</div>
    ${SUBJECT_ORDER.filter((s) => en[s] !== false).map((s) => {
      const S = SUBJECTS[s], units = unitsFor(g, s);
      return `<section style="margin-bottom:26px"><div class="row"><span class="subj-dot" style="background:${S.color}22;color:${S.color};margin:0">${S.icon}</span><div><h2 style="margin:0">${esc(S.name)}</h2><div class="small muted">კვირაში ${S.hours[g - 1]} სთ${S.note ? " · " + esc(S.note) : ""}</div></div></div>
        <div class="cards" style="margin-top:12px">${units.map((u, i) => `<a class="card link" href="#/lesson/c-${g}-${s}-${i}-0"><div class="meta">თემა ${i + 1}</div><h3>${esc(u.title)}</h3></a>`).join("")}</div></section>`;
    }).join("")}
  </main>`);
};

pages.calendar = ([g], q) => {
  g = Math.max(1, Math.min(5, +g || 1));
  const cal = store.settings.calendar || defaultCalendar();
  const mon = parseYmd(q.get("week") || weekKey(new Date()));
  const prev = new Date(mon); prev.setDate(mon.getDate() - 7);
  const next = new Date(mon); next.setDate(mon.getDate() + 7);
  const days = [0, 1, 2, 3, 4].map((k) => { const d = new Date(mon); d.setDate(mon.getDate() + k); return d; });
  const todayS = ymd(new Date());
  return shell("calendar", `<main class="page">
    <div class="row"><div><span class="tag">სასწავლო კალენდარი · ${cal.start} — ${cal.end}</span><h1>${g} კლასი: ${fmtDate(days[0])} — ${fmtDate(days[4])}</h1></div></div>
    <div class="row" style="margin:12px 0"><a class="btn btn-sm" href="#/calendar/${g}?week=${ymd(prev)}">${icon("left")}წინა კვირა</a><a class="btn btn-sm" href="#/calendar/${g}">ეს კვირა</a><a class="btn btn-sm" href="#/calendar/${g}?week=${ymd(next)}">შემდეგი კვირა ${icon("right")}</a><span class="grow"></span>
      <div class="tabs" style="margin:0;border:0">${[1, 2, 3, 4, 5].map((k) => `<button onclick="location.hash='#/calendar/${k}?week=${ymd(mon)}'" aria-pressed="${k === g}">${k}</button>`).join("")}</div></div>
    <div class="cal">${days.map((d) => {
      const sc = scheduleFor(g, d, store.settings);
      return `<div class="day ${sc.off ? "off" : ""} ${ymd(d) === todayS ? "today" : ""}"><h4><span>${DOW[d.getDay()]}</span><span class="muted">${fmtDate(d)}</span></h4>
        ${sc.off ? `<p class="small">${esc(sc.reason)}</p>` : sc.slots.map((s) => `<a class="slot" style="--c:${SUBJECTS[s.subject].color}" href="#/lesson/${s.lessonId}"><b>${s.order}.</b> ${esc(SUBJECTS[s.subject].short)} — ${esc(s.title)}</a>`).join("") + (sc.isExamDay ? `<a class="slot exam" href="#/exam/${g}/${ymd(mon)}">📝 ყოველკვირეული გამოცდა</a>` : "")}</div>`;
    }).join("")}</div>
    <p class="small muted" style="margin-top:16px">საათობრივი ბადე: ეროვნული სასწავლო გეგმა (ბრძანება №60/ნ, 2022). უქმე დღეები — საქართველოს შრომის კოდექსის მიხედვით. არდადეგების თარიღებს ადმინისტრატორი ასწორებს სამინისტროს ოფიციალური ბრძანებით.</p>
  </main>`);
};

pages.exam = ([g, monday]) => shell("calendar", `<main class="page"><div class="row"><div><span class="tag">${g} კლასი · კვირა ${esc(monday)}</span><h1>ყოველკვირეული გამოცდა</h1></div></div><p class="lead" id="examTopics"></p><div id="examHost"></div></main>`);
pages.exam.after = async ([g, monday]) => {
  g = +g;
  const ex = weeklyExam(g, monday, store.settings);
  const host = document.getElementById("examHost");
  if (!ex.topics.length) { host.innerHTML = `<p class="notice">ამ კვირაში სასწავლო დღეები არ არის — გამოცდა არ ტარდება.</p>`; return; }
  document.getElementById("examTopics").textContent = "თემები: " + ex.topics.map((t) => `${SUBJECTS[t.subject].short} — ${t.title}`).join("; ");
  const r = rng(ex.id + ":" + (store.activeChild?.id || "guest"));
  let items = [];
  for (const { spec } of shuffle(r, ex.specs)) items.push(...buildItems(spec, ex.id + items.length, 2));
  items = items.slice(0, 12);
  const t = getTutor(store.activeChild?.tutor || "sufeiyu");
  applyTutorTheme(t);
  const teacher = { say: (txt) => voice.speak(txt, { tutor: t }), praise: () => {}, retry: () => {}, reexplain: () => {} };
  host.innerHTML = `<div class="notice" style="margin-bottom:14px">გამოცდაზე პასუხები მაშინვე არ ფასდება — შედეგს ბოლოს ნახავ. დავალებას ხმამაღლა წაგიკითხავს ${esc(t.name)} („წამიკითხე“).</div><div id="exHost"></div>`;
  runExercises(document.getElementById("exHost"), { items, mode: "exam", title: "გამოცდა", teacher,
    onDone: async (res) => {
      await store.saveResult({ lesson: { id: ex.id, subject: "exam" }, kind: "exam", score: res.score, total: res.total, weak: res.weak });
      toast("გამოცდის შედეგი შენახულია: " + res.score + " / " + res.total);
    } });
};

pages.lesson = ([id]) => `<div id="classroomRoot">${shell("grades", "", { dock: true })}<div id="clsHost"><p class="page">იტვირთება…</p></div></div>`;
pages.lesson.after = async ([id]) => {
  const lesson = await resolveLesson(decodeURIComponent(id));
  const host = document.getElementById("clsHost");
  if (!lesson) { host.innerHTML = `<main class="page"><h1>გაკვეთილი ვერ მოიძებნა</h1><p><a href="#/">მთავარზე დაბრუნება</a></p></main>`; return; }
  if (!lesson.practice) lesson.practice = { spec: [{ gen: "math.add", params: { max: 10 } }], count: 0 };
  if (!lesson.quiz) lesson.quiz = lesson.practice;
  document.title = `${lesson.title} · MIMO AI SCHOOL`;
  await openClassroom(host, lesson, { nextLink: nextLessonLink(lesson), backLink: `#/grade/${lesson.grade}` });
};

pages.tutors = () => shell("tutors", `<main class="page"><span class="tag">19 ორიგინალი პერსონაჟი · Companion Space</span><h1>მასწავლებლები</h1>
  <p class="lead">თითოეულ მასწავლებელს თავისი ხასიათი, სასწავლო სტილი და ხმის ტემბრი აქვს. ოთხს (ლუ ჯისინი, იუ ვანცი, ძი მინგე, სიუე ჩუანი) აქვს ფენოვანი 2.5D მოდელი — ტუჩები ხმას სინქრონულად მიჰყვება. დანარჩენები ცოცხლდებიან სუნთქვითა და ემოციების გამოსახულებებით.</p>
  <div class="roster">${TUTORS.filter((t) => !(store.settings.tutors?.disabled || []).includes(t.id)).map((t) => `<button class="t" data-pick="${t.id}"><img src="${tutorBase(t.id)}/anchor.webp" alt="${esc(t.name)}" loading="lazy"/><div><strong>${esc(t.name)}</strong><span>${esc(t.title)}</span><br><span class="small">${esc(t.traits.join(" · "))}</span><br>${t.rig ? '<span class="tag ok">2.5D · ცოცხალი ტუჩები</span>' : '<span class="tag">პორტრეტი + ემოციები</span>'}</div></button>`).join("")}</div>
  <div id="tutorPreview"></div></main>`);
pages.tutors.after = () => {
  document.querySelectorAll("[data-pick]").forEach((b) => b.addEventListener("click", async () => {
    const t = getTutor(b.dataset.pick);
    applyTutorTheme(t);
    if (store.online && store.activeChild) { await store.updateChild(store.activeChild.id, { tutor: t.id }).catch(() => {}); toast(`${t.name} — ${store.activeChild.nickname}-ის მასწავლებელი`); }
    else if (!store.online && store.activeChild) { store.setGuest({ ...store.activeChild, tutor: t.id }); toast(`${t.name} არჩეულია`); }
    voice.speak(t.greeting, { tutor: t });
  }));
};

// ---------- auth ----------
pages.login = () => shell("cabinet", `<main class="page"><h1>შესვლა</h1><p class="lead">მშობლის ან ადმინისტრატორის ანგარიში. ბავშვი სწავლობს მშობლის ანგარიშიდან — „მოსწავლის რეჟიმში“.</p>
  <form class="form" id="loginForm"><label>ელ-ფოსტა<input name="email" type="email" required autocomplete="email"/></label><label>პაროლი<input name="password" type="password" required autocomplete="current-password" minlength="8"/></label>
  <button class="btn btn-primary">შესვლა</button><div class="row small"><a href="#/register">ახალი ანგარიში</a><span class="grow"></span><a href="#" id="forgot">დაგავიწყდა პაროლი?</a></div><div id="loginMsg"></div></form></main>`);
pages.login.after = () => {
  const f = document.getElementById("loginForm"), msg = document.getElementById("loginMsg");
  f.addEventListener("submit", async (e) => {
    e.preventDefault(); msg.innerHTML = "";
    try {
      await store.signIn({ email: f.email.value.trim(), password: f.password.value });
      if (!store.profile) location.hash = "#/consent"; else location.hash = "#/cabinet";
    } catch (err) { msg.innerHTML = `<p class="notice bad">${esc(authError(err))}</p>`; }
  });
  document.getElementById("forgot").addEventListener("click", async (e) => {
    e.preventDefault();
    const em = f.email.value.trim(); if (!em) { msg.innerHTML = `<p class="notice warn">ჯერ ჩაწერე ელ-ფოსტა.</p>`; return; }
    try { await store.resetPassword(em); msg.innerHTML = `<p class="notice ok">თუ ეს ელ-ფოსტა რეგისტრირებულია, აღდგენის ბმული გამოგზავნილია.</p>`; } catch (err) { msg.innerHTML = `<p class="notice bad">${esc(authError(err))}</p>`; }
  });
};
function authError(e) {
  const m = String(e?.message || e);
  if (/Invalid login/i.test(m)) return "ელ-ფოსტა ან პაროლი არასწორია.";
  if (/Email not confirmed/i.test(m)) return "ელ-ფოსტა ჯერ არ არის დადასტურებული — გახსენი წერილი და დააჭირე ბმულს.";
  if (/already registered|already exists/i.test(m)) return "ეს ელ-ფოსტა უკვე რეგისტრირებულია. სცადე შესვლა.";
  if (/rate limit|too many/i.test(m)) return "ძალიან ბევრი მცდელობა. სცადე რამდენიმე წუთში.";
  if (/Password should/i.test(m)) return "პაროლი უნდა იყოს მინიმუმ 8 სიმბოლო.";
  return m;
}
const CONSENT_HTML = `<label class="check"><input type="checkbox" name="c1" required/> ვარ 18 წლის ან უფროსი და ვარ ბავშვის მშობელი ან კანონიერი წარმომადგენელი.</label>
  <label class="check"><input type="checkbox" name="c2" required/> ვეთანხმები <a href="#/privacy" target="_blank">კონფიდენციალურობის პოლიტიკასა და პირობებს</a> და ვაძლევ თანხმობას, რომ ჩემი შვილის სასწავლო მონაცემები (მეტსახელი, კლასი, გაკვეთილები და შედეგები) დამუშავდეს სწავლის მიზნით.</label>
  <label class="check"><input type="checkbox" name="c3" required/> ვიცი, რომ შემიძლია ნებისმიერ დროს გადმოვწერო ან სამუდამოდ წავშალო ყველა მონაცემი მშობლის კაბინეტიდან.</label>`;
pages.register = () => shell("cabinet", `<main class="page"><h1>მშობლის ანგარიშის შექმნა</h1><p class="lead">ბავშვისთვის ელ-ფოსტა არ გვჭირდება — მას დაამატებთ მხოლოდ მეტსახელით და კლასით.</p>
  <form class="form" id="regForm"><label>თქვენი სახელი<input name="name" required maxlength="60" autocomplete="given-name"/></label><label>ელ-ფოსტა<input name="email" type="email" required autocomplete="email"/></label>
  <label>პაროლი (მინ. 8 სიმბოლო)<input name="password" type="password" required minlength="8" autocomplete="new-password"/></label>${CONSENT_HTML}
  <button class="btn btn-primary">რეგისტრაცია</button><div id="regMsg"></div></form></main>`);
pages.register.after = () => {
  const f = document.getElementById("regForm"), msg = document.getElementById("regMsg");
  f.addEventListener("submit", async (e) => {
    e.preventDefault(); msg.innerHTML = "";
    try {
      const r = await store.signUp({ email: f.email.value.trim(), password: f.password.value, name: f.name.value.trim() });
      sessionStorage.setItem("mimo.pendingName", f.name.value.trim());
      if (r.session) { await store.createProfile({ name: f.name.value.trim() }); location.hash = "#/cabinet"; }
      else msg.innerHTML = `<p class="notice ok">თითქმის მზადაა! გამოგიგზავნეთ წერილი ${esc(f.email.value)}-ზე. დაადასტურეთ ელ-ფოსტა და შემდეგ <a href="#/login">შედით</a>.</p>`;
    } catch (err) { msg.innerHTML = `<p class="notice bad">${esc(authError(err))}</p>`; }
  });
};
pages.consent = () => shell("cabinet", `<main class="page"><h1>მშობლის თანხმობა</h1><p class="lead">გაგრძელებამდე, გთხოვთ, დაადასტუროთ:</p>
  <form class="form" id="consForm"><label>თქვენი სახელი<input name="name" required maxlength="60" value="${esc(sessionStorage.getItem("mimo.pendingName") || store.user?.user_metadata?.mimo_name || "")}"/></label>${CONSENT_HTML}<button class="btn btn-primary">დადასტურება</button><div id="consMsg"></div></form></main>`);
pages.consent.after = () => {
  if (!store.user) { location.hash = "#/login"; return; }
  const f = document.getElementById("consForm");
  f.addEventListener("submit", async (e) => {
    e.preventDefault();
    try { await store.createProfile({ name: f.name.value.trim() }); location.hash = "#/cabinet"; }
    catch (err) { document.getElementById("consMsg").innerHTML = `<p class="notice bad">${esc(err.message)}</p>`; }
  });
};

// ---------- cabinet router ----------
pages.cabinet = () => "";
pages.cabinet.after = () => {
  if (store.online && store.activeChild) location.replace("#/student");
  else if (store.online && store.isAdmin && !store.children.length) location.replace("#/admin");
  else if (store.online) location.replace("#/parent");
  else if (store.user && !store.profile) location.replace("#/consent");
  else location.replace("#/student");
};

// ---------- student ----------
async function progressSummary(childId) {
  const { sessions, results } = await store.progress(childId);
  const bySubj = {};
  for (const r of results) {
    const k = r.subject; bySubj[k] ||= { score: 0, total: 0, n: 0 };
    bySubj[k].score += r.score; bySubj[k].total += r.total; bySubj[k].n++;
  }
  const days = new Set(sessions.map((s) => s.day));
  const minutes = Math.round(sessions.reduce((a, s) => a + (s.duration_sec || 0), 0) / 60);
  const weak = {};
  results.slice(0, 60).forEach((r) => (r.weak_skills || []).forEach((w) => (weak[w] = (weak[w] || 0) + 1)));
  return { sessions, results, bySubj, days, minutes, weak };
}
const SKILL_KA = { add: "შეკრება", sub: "გამოკლება", missing: "უცნობი შესაკრები", count: "დათვლა", compare: "შედარება", neighbors: "წინა/მომდევნო რიცხვი", add2: "შეკრება 100-მდე", sub2: "გამოკლება 100-მდე", mul: "გამრავლება", div: "გაყოფა", place: "თანრიგები", big: "დიდი რიცხვები", mul2: "გამრავლება ორნიშნაზე", fraction: "წილადები", fracadd: "წილადების შეკრება", decimal: "ათწილადები", perimeter: "პერიმეტრი", area: "ფართობი", clock: "საათი", word: "ამოცანები", letters: "ასოები", vowels: "ხმოვნები", syllables: "მარცვლები", abc: "ანბანური რიგი", vocab: "ლექსიკა", listening: "მოსმენა" };

pages.student = () => shell("cabinet", `<main class="page" id="stu"><p>იტვირთება…</p></main>`);
pages.student.after = async () => {
  const el = document.getElementById("stu");
  let ch = store.activeChild;
  if (!ch) {
    if (store.online) { location.replace("#/parent"); return; }
    el.innerHTML = `<h1>მოსწავლის კაბინეტი</h1><p class="lead">სტუმრად სწავლა: ჩაწერე მეტსახელი და კლასი. მონაცემები მხოლოდ ამ მოწყობილობაზე შეინახება.</p>
      <form class="form" id="guestForm"><label>მეტსახელი<input name="nick" required maxlength="30"/></label><label>კლასი<select name="grade">${[1, 2, 3, 4, 5].map((g) => `<option>${g}</option>`).join("")}</select></label><button class="btn btn-primary">დაწყება</button></form>
      <p class="small muted" style="margin-top:14px">მშობელს შეუძლია <a href="#/register">ანგარიშის შექმნა</a>, რომ პროგრესი, დასწრება და ანგარიშები ნებისმიერი მოწყობილობიდან ნახოს.</p>`;
    document.getElementById("guestForm").addEventListener("submit", (e) => { e.preventDefault(); store.setGuest({ id: "guest", nickname: e.target.nick.value.trim(), grade: +e.target.grade.value, tutor: "xuechuan" }); route(); });
    return;
  }
  const t = getTutor(ch.tutor); applyTutorTheme(t);
  const today = scheduleFor(ch.grade, new Date(), store.settings);
  const P = await progressSummary(store.online ? ch.id : null);
  const doneToday = new Set(P.sessions.filter((s) => s.day === ymd(new Date())).map((s) => s.lesson_id));
  const exams = P.results.filter((r) => r.kind === "exam");
  const weakList = Object.entries(P.weak).sort((a, b) => b[1] - a[1]).slice(0, 5);
  el.innerHTML = `<div class="row"><img src="${tutorBase(t.id)}/thumb.webp" alt="" style="width:64px;height:64px;border-radius:50%;object-fit:cover"/><div><span class="tag">${ch.grade} კლასი · მასწავლებელი: ${esc(t.name)}</span><h1 style="margin:4px 0">გამარჯობა, ${esc(ch.nickname)}!</h1></div><span class="grow"></span>
    ${store.online ? `<button class="btn" id="toParent">${icon("logout")}მშობლის კაბინეტი</button>` : `<button class="btn btn-sm" id="guestReset">პროფილის შეცვლა</button>`}</div>
    <div class="tabs">${["დღევანდელი გაკვეთილები", "დავალებები", "გამოცდები", "შეფასებები", "პროგრესი"].map((x, i) => `<button data-st="${i}" aria-pressed="${i === 0}">${x}</button>`).join("")}</div>
    <section data-sp="0">${today.off ? `<p class="notice">დღეს გაკვეთილები არ არის: ${esc(today.reason)}.</p>` : `<div class="cards">${today.slots.map((s) => `<a class="card link" href="#/lesson/${s.lessonId}"><div class="meta">${s.order}. ${esc(SUBJECTS[s.subject].short)} ${doneToday.has(s.lessonId) ? '<span class="tag ok">✓ გავლილია</span>' : ""}</div><h3>${esc(s.title)}</h3></a>`).join("")}</div>`}
      <p style="margin-top:14px"><a href="#/calendar/${ch.grade}">მთელი კვირის კალენდარი →</a></p></section>
    <section data-sp="1" hidden><p class="lead">დავალებები ავტომატურად დგება: დღევანდელი გაკვეთილების სავარჯიშოები და იმ თემების გამეორება, სადაც შეცდომები გქონდა.</p>
      <div class="cards">${today.off ? "" : today.slots.map((s) => `<a class="card link" href="#/lesson/${s.lessonId}"><div class="meta">სავარჯიშო · ${esc(SUBJECTS[s.subject].short)}</div><h3>${esc(s.title)}</h3></a>`).join("")}
      ${weakList.map(([k, n]) => `<div class="card"><div class="meta">გასამეორებელი (${n} შეცდომა)</div><h3>${esc(SKILL_KA[k] || k)}</h3></div>`).join("")}</div>
      ${today.off && !weakList.length ? '<p class="muted">ამჯერად დავალება არ გაქვს.</p>' : ""}</section>
    <section data-sp="2" hidden><a class="btn btn-primary" href="#/exam/${ch.grade}/${weekKey(new Date())}">${icon("quiz")}ამ კვირის გამოცდა</a>
      <table class="tbl" style="margin-top:14px"><thead><tr><th>თარიღი</th><th>შედეგი</th><th>შეფასება</th></tr></thead><tbody>${exams.map((r) => { const p = Math.round((r.score / r.total) * 100); const [l, c] = level(p); return `<tr><td>${new Date(r.created_at).toLocaleDateString("ka-GE")}</td><td>${r.score}/${r.total} (${p}%)</td><td><span class="tag ${c}">${l}</span></td></tr>`; }).join("") || '<tr><td colspan="3" class="muted">ჯერ გამოცდა არ ჩაგიბარებია.</td></tr>'}</tbody></table></section>
    <section data-sp="3" hidden><p class="small muted">დაწყებით კლასებში შეფასება აღწერითია: ქვემოთ ჩანს პროცენტი და დონე.</p><table class="tbl"><thead><tr><th>თარიღი</th><th>საგანი</th><th>ტიპი</th><th>შედეგი</th><th>დონე</th></tr></thead><tbody>${P.results.slice(0, 60).map((r) => { const p = Math.round((r.score / r.total) * 100); const [l, c] = level(p); return `<tr><td>${new Date(r.created_at).toLocaleDateString("ka-GE")}</td><td>${esc(SUBJECTS[r.subject]?.short || (r.kind === "exam" ? "გამოცდა" : r.subject))}</td><td>${{ practice: "სავარჯიშო", quiz: "ტესტი", exam: "გამოცდა" }[r.kind]}</td><td>${r.score}/${r.total}</td><td><span class="tag ${c}">${l}</span></td></tr>`; }).join("") || '<tr><td colspan="5" class="muted">შედეგები ჯერ არ არის.</td></tr>'}</tbody></table></section>
    <section data-sp="4" hidden><div class="cards"><div class="card"><div class="meta">სწავლის დღეები</div><h3 style="font-size:28px">${P.days.size}</h3></div><div class="card"><div class="meta">სწავლის დრო</div><h3 style="font-size:28px">${P.minutes} წთ</h3></div><div class="card"><div class="meta">გავლილი გაკვეთილი</div><h3 style="font-size:28px">${P.sessions.length}</h3></div></div>
      <h2>საგნების მიხედვით</h2>${SUBJECT_ORDER.map((s) => { const b = P.bySubj[s]; const p = b ? Math.round((b.score / b.total) * 100) : 0; return `<div style="margin:10px 0"><div class="row small"><b>${esc(SUBJECTS[s].name)}</b><span class="grow"></span>${b ? `${p}% · ${b.n} შედეგი` : '<span class="muted">ჯერ არ დაწყებულა</span>'}</div><div class="bar"><i style="width:${p}%;background:${SUBJECTS[s].color}"></i></div></div>`; }).join("")}</section>`;
  el.querySelectorAll("[data-st]").forEach((b) => b.addEventListener("click", () => { el.querySelectorAll("[data-st]").forEach((x) => x.setAttribute("aria-pressed", String(x === b))); el.querySelectorAll("[data-sp]").forEach((s) => (s.hidden = s.dataset.sp !== b.dataset.st)); }));
  document.getElementById("guestReset")?.addEventListener("click", () => { store.setGuest(null); route(); });
  document.getElementById("toParent")?.addEventListener("click", async () => {
    if (store.profile?.pin_hash) {
      const pin = prompt("შეიყვანე მშობლის PIN-კოდი:");
      if (pin === null) return;
      if (!(await store.checkPin(pin))) { toast("PIN-კოდი არასწორია"); return; }
    }
    store.setActiveChild(null); location.hash = "#/parent";
  });
};

// ---------- parent ----------
pages.parent = () => shell("cabinet", `<main class="page" id="par"><p>იტვირთება…</p></main>`);
pages.parent.after = async () => {
  const el = document.getElementById("par");
  if (!store.online) { location.replace(store.user ? "#/consent" : "#/login"); return; }
  if (store.activeChild) { location.replace("#/student"); return; }
  const sel = new URLSearchParams(location.hash.split("?")[1] || "").get("child") || store.children[0]?.id;
  const child = store.children.find((c) => c.id === sel);
  el.innerHTML = `<div class="row"><div><span class="tag">მშობლის კაბინეტი</span><h1 style="margin:4px 0">გამარჯობა, ${esc(store.profile.display_name)}</h1></div><span class="grow"></span>${store.isAdmin ? `<a class="btn" href="#/admin">${icon("shield")}ადმინისტრირება</a>` : ""}<button class="btn btn-ghost" id="logout">${icon("logout")}გასვლა</button></div>
    <h2>ბავშვები</h2>
    <div class="cards">${store.children.map((c) => `<div class="card" style="${c.id === sel ? "border-color:var(--accent)" : ""}"><div class="row"><img src="${tutorBase(c.tutor)}/thumb.webp" alt="" style="width:44px;height:44px;border-radius:50%;object-fit:cover"/><div><h3 style="margin:0">${esc(c.nickname)}</h3><div class="meta">${c.grade} კლასი · ${esc(getTutor(c.tutor).name)}</div></div></div>
      <div class="row" style="margin-top:12px"><button class="btn btn-sm btn-primary" data-learn="${c.id}">${icon("play")}სწავლის დაწყება</button><a class="btn btn-sm" href="#/parent?child=${c.id}">ანგარიში</a><button class="btn btn-sm" data-edit="${c.id}">შეცვლა</button></div></div>`).join("")}
      <form class="card form" id="addChild" style="max-width:none"><h3>ბავშვის დამატება</h3><label>მეტსახელი (გვარი არ არის საჭირო)<input name="nick" required maxlength="30"/></label><label>კლასი<select name="grade">${[1, 2, 3, 4, 5].map((g) => `<option>${g}</option>`).join("")}</select></label><button class="btn btn-primary btn-sm">დამატება</button></form></div>
    <div id="report"></div>
    <h2>უსაფრთხოება და მონაცემები</h2>
    <div class="cards"><form class="card form" id="pinForm" style="max-width:none"><h3>მშობლის PIN-კოდი</h3><p class="small muted">მოსწავლის რეჟიმიდან მშობლის კაბინეტში დასაბრუნებლად.</p><input class="inp" name="pin" inputmode="numeric" pattern="[0-9]{4,6}" placeholder="4–6 ციფრი" required/><button class="btn btn-sm">${store.profile.pin_hash ? "PIN-ის შეცვლა" : "PIN-ის დაყენება"}</button></form>
      <div class="card"><h3>ჩემი მონაცემები (GDPR)</h3><p class="small muted">გადმოწერეთ ყველა მონაცემი ან სამუდამოდ წაშალეთ ანგარიში.</p><div class="row"><button class="btn btn-sm" id="export">${icon("download")}გადმოწერა (JSON)</button><button class="btn btn-sm btn-danger" id="delAcc">${icon("trash")}ანგარიშის წაშლა</button></div></div></div>`;
  document.getElementById("logout").addEventListener("click", async () => { await store.signOut(); location.hash = "#/"; });
  el.querySelectorAll("[data-learn]").forEach((b) => b.addEventListener("click", () => { store.setActiveChild(b.dataset.learn); location.hash = "#/student"; }));
  el.querySelectorAll("[data-edit]").forEach((b) => b.addEventListener("click", () => editChild(store.children.find((c) => c.id === b.dataset.edit))));
  document.getElementById("addChild").addEventListener("submit", async (e) => {
    e.preventDefault();
    try { const g = +e.target.grade.value; await store.addChild({ nickname: e.target.nick.value.trim(), grade: g, tutor: SUBJECTS.math.tutor }); toast("ბავშვი დაემატა"); route(); } catch (err) { toast(err.message); }
  });
  document.getElementById("pinForm").addEventListener("submit", async (e) => { e.preventDefault(); try { await store.setPin(e.target.pin.value); toast("PIN შენახულია"); e.target.reset(); } catch (err) { toast(err.message); } });
  document.getElementById("export").addEventListener("click", async () => {
    const data = await store.exportAll();
    const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: "application/json" })); a.download = "MIMO-monacemebi.json"; a.click();
  });
  document.getElementById("delAcc").addEventListener("click", async () => {
    if (!confirm("ნამდვილად წავშალოთ ანგარიში და ბავშვების ყველა მონაცემი? ეს მოქმედება შეუქცევადია.")) return;
    try { await store.deleteAccount(); toast("ანგარიში წაიშალა"); location.hash = "#/"; } catch (err) { toast(err.message); }
  });
  if (child) renderReport(document.getElementById("report"), child);
};

function editChild(c) {
  const m = document.createElement("div"); m.className = "modal-bg";
  m.innerHTML = `<div class="modal"><h2 style="margin-top:0">${esc(c.nickname)}</h2><form class="form" id="ef"><label>მეტსახელი<input name="nick" value="${esc(c.nickname)}" required maxlength="30"/></label><label>კლასი<select name="grade">${[1, 2, 3, 4, 5].map((g) => `<option ${g === c.grade ? "selected" : ""}>${g}</option>`).join("")}</select></label>
    <label>მასწავლებელი<select name="tutor">${TUTORS.map((t) => `<option value="${t.id}" ${t.id === c.tutor ? "selected" : ""}>${esc(t.name)}</option>`).join("")}</select></label>
    <div class="row"><button class="btn btn-primary">შენახვა</button><button type="button" class="btn" id="ec">გაუქმება</button><span class="grow"></span><button type="button" class="btn btn-danger" id="ed">${icon("trash")}წაშლა</button></div></form></div>`;
  document.body.appendChild(m);
  m.querySelector("#ec").onclick = () => m.remove();
  m.querySelector("#ef").onsubmit = async (e) => { e.preventDefault(); try { await store.updateChild(c.id, { nickname: e.target.nick.value.trim(), grade: +e.target.grade.value, tutor: e.target.tutor.value }); m.remove(); route(); } catch (err) { toast(err.message); } };
  m.querySelector("#ed").onclick = async () => { if (!confirm(`წავშალოთ ${c.nickname} და მისი ყველა შედეგი? ეს შეუქცევადია.`)) return; try { await store.deleteChild(c.id); m.remove(); route(); } catch (err) { toast(err.message); } };
}

async function renderReport(el, child) {
  const P = await progressSummary(child.id);
  const mon = parseYmd(weekKey(new Date()));
  const weekDays = [0, 1, 2, 3, 4].map((k) => { const d = new Date(mon); d.setDate(mon.getDate() + k); return ymd(d); });
  const wkRes = P.results.filter((r) => new Date(r.created_at) >= mon);
  const wkSes = P.sessions.filter((s) => s.day >= weekDays[0] && s.day <= ymd(new Date(mon.getTime() + 6 * 864e5)));
  const avg = wkRes.length ? Math.round((wkRes.reduce((a, r) => a + r.score / r.total, 0) / wkRes.length) * 100) : null;
  const weak = Object.entries(P.weak).sort((a, b) => b[1] - a[1]).slice(0, 5);
  el.innerHTML = `<h2>${esc(child.nickname)} — ყოველკვირეული ანგარიში (${fmtDate(mon)}–${fmtDate(new Date(mon.getTime() + 4 * 864e5))})</h2>
    <div class="cards"><div class="card"><div class="meta">დასწრება ამ კვირაში</div><h3 style="font-size:26px">${weekDays.filter((d) => wkSes.some((s) => s.day === d)).length} / ${weekDays.filter((d) => !dayStatus(parseYmd(d), store.settings.calendar || defaultCalendar()).off).length} დღე</h3></div>
      <div class="card"><div class="meta">სწავლის დრო ამ კვირაში</div><h3 style="font-size:26px">${Math.round(wkSes.reduce((a, s) => a + (s.duration_sec || 0), 0) / 60)} წთ</h3></div>
      <div class="card"><div class="meta">საშუალო შედეგი</div><h3 style="font-size:26px">${avg === null ? "—" : avg + "%"}</h3>${avg !== null ? `<span class="tag ${level(avg)[1]}">${level(avg)[0]}</span>` : ""}</div>
      <div class="card"><div class="meta">სულ გაკვეთილი</div><h3 style="font-size:26px">${P.sessions.length}</h3></div></div>
    <h3 style="margin-top:18px">დასწრება (ბოლო 14 დღე)</h3>
    <div class="row">${Array.from({ length: 14 }, (_, k) => { const d = new Date(); d.setDate(d.getDate() - 13 + k); const s = ymd(d); const off = dayStatus(d, store.settings.calendar || defaultCalendar()).off; const n = P.sessions.filter((x) => x.day === s).length; return `<div title="${s}: ${n} გაკვეთილი" style="width:34px;text-align:center"><div style="height:34px;border-radius:8px;background:${off ? "var(--surface-sunken)" : n ? "var(--ok)" : "var(--retry-soft)"};color:#fff;display:grid;place-items:center;font-size:12px">${n || ""}</div><div class="small muted">${d.getDate()}</div></div>`; }).join("")}</div>
    <h3>შეფასებები საგნების მიხედვით</h3>${SUBJECT_ORDER.map((s) => { const b = P.bySubj[s]; const p = b ? Math.round((b.score / b.total) * 100) : 0; return `<div style="margin:8px 0"><div class="row small"><b>${esc(SUBJECTS[s].name)}</b><span class="grow"></span>${b ? `${p}% (${b.n})` : '<span class="muted">—</span>'}</div><div class="bar"><i style="width:${p}%;background:${SUBJECTS[s].color}"></i></div></div>`; }).join("")}
    <h3>გასამეორებელი თემები</h3>${weak.length ? `<ul>${weak.map(([k, n]) => `<li>${esc(SKILL_KA[k] || k)} — ${n} შეცდომა</li>`).join("")}</ul>` : '<p class="muted">შეცდომები არ დაფიქსირებულა.</p>'}
    <h3>ბოლო შედეგები</h3><table class="tbl"><thead><tr><th>თარიღი</th><th>საგანი</th><th>ტიპი</th><th>შედეგი</th></tr></thead><tbody>${P.results.slice(0, 15).map((r) => `<tr><td>${new Date(r.created_at).toLocaleString("ka-GE")}</td><td>${esc(SUBJECTS[r.subject]?.short || "გამოცდა")}</td><td>${{ practice: "სავარჯიშო", quiz: "ტესტი", exam: "გამოცდა" }[r.kind]}</td><td>${r.score}/${r.total}</td></tr>`).join("") || '<tr><td colspan="4" class="muted">ჯერ შედეგები არ არის.</td></tr>'}</tbody></table>
    <p class="no-print" style="margin-top:12px"><button class="btn btn-sm" onclick="print()">${icon("download")}ანგარიშის ბეჭდვა / PDF</button></p>`;
}

// ---------- admin ----------
pages.admin = () => shell("cabinet", `<main class="page" id="adm"><p>იტვირთება…</p></main>`);
pages.admin.after = async () => {
  const el = document.getElementById("adm");
  if (!store.isAdmin) { el.innerHTML = `<h1>წვდომა შეზღუდულია</h1><p>ეს გვერდი მხოლოდ ადმინისტრატორისთვისაა.</p>`; return; }
  const tab = new URLSearchParams(location.hash.split("?")[1] || "").get("t") || "overview";
  const T = [["overview", "მიმოხილვა"], ["users", "მომხმარებლები"], ["subjects", "საგნები"], ["lessons", "გაკვეთილები"], ["teachers", "მასწავლებლები"], ["calendar", "კალენდარი"], ["system", "სისტემა"]];
  el.innerHTML = `<div class="row"><div><span class="tag">ადმინისტრატორი</span><h1 style="margin:4px 0">მართვის პანელი</h1></div><span class="grow"></span><a class="btn" href="#/parent">${icon("user")}მშობლის კაბინეტი</a></div>
    <div class="tabs">${T.map(([k, l]) => `<button onclick="location.hash='#/admin?t=${k}'" aria-pressed="${k === tab}">${l}</button>`).join("")}</div><div id="admBody">იტვირთება…</div>`;
  const B = document.getElementById("admBody");
  try {
    if (tab === "overview") {
      const s = await store.adminStats();
      const users = await store.adminUsers();
      B.innerHTML = `<div class="cards">${[["მშობლები/ადმინები", users.length], ["ბავშვები", s.children], ["გაკვეთილის სესიები", s.sessions], ["შედეგები", s.results], ["საკუთარი გაკვეთილები", s.lessons]].map(([l, v]) => `<div class="card"><div class="meta">${l}</div><h3 style="font-size:28px">${v}</h3></div>`).join("")}</div>
        <h2>სასწავლო პროგრამა</h2><p class="muted">${[1, 2, 3, 4, 5].map((g) => `${g} კლასი: ${SUBJECT_ORDER.reduce((n, x) => n + unitsFor(g, x).length, 0)} თემა`).join(" · ")}</p>`;
    } else if (tab === "users") {
      const users = await store.adminUsers();
      B.innerHTML = `<table class="tbl"><thead><tr><th>სახელი</th><th>ელ-ფოსტა</th><th>როლი</th><th>ბავშვები</th><th>ბოლო აქტივობა</th><th>სტატუსი</th><th></th></tr></thead><tbody>${users.map((u) => `<tr><td>${esc(u.display_name)}</td><td>${esc(u.email)}</td><td><select data-role="${u.id}" ${u.id === store.user.id ? "disabled" : ""}><option value="parent" ${u.role === "parent" ? "selected" : ""}>მშობელი</option><option value="admin" ${u.role === "admin" ? "selected" : ""}>ადმინისტრატორი</option></select></td><td>${u.children}</td><td>${u.last_activity ? new Date(u.last_activity).toLocaleString("ka-GE") : "—"}</td><td>${u.disabled ? '<span class="tag bad">დაბლოკილი</span>' : '<span class="tag ok">აქტიური</span>'}</td><td>${u.id === store.user.id ? "" : `<button class="btn btn-sm" data-dis="${u.id}" data-v="${!u.disabled}">${u.disabled ? "განბლოკვა" : "დაბლოკვა"}</button>`}</td></tr>`).join("")}</tbody></table>`;
      B.querySelectorAll("[data-role]").forEach((s) => s.addEventListener("change", async () => { try { await store.adminSetUser(s.dataset.role, { role: s.value }); toast("როლი შეიცვალა"); } catch (e) { toast(e.message); } }));
      B.querySelectorAll("[data-dis]").forEach((b) => b.addEventListener("click", async () => { try { await store.adminSetUser(b.dataset.dis, { disabled: b.dataset.v === "true" }); route(); } catch (e) { toast(e.message); } }));
    } else if (tab === "subjects") {
      const cur = { ...SUBJECT_ORDER.reduce((o, s) => ((o[s] = true), o), {}), ...(store.settings.subjects || {}) };
      B.innerHTML = `<form id="sf" class="form" style="max-width:640px">${SUBJECT_ORDER.map((s) => `<label class="check"><input type="checkbox" name="${s}" ${cur[s] ? "checked" : ""}/> <b>${esc(SUBJECTS[s].name)}</b> <span class="muted small">— ${SUBJECTS[s].hours.join(" / ")} სთ კვირაში (I–V)</span></label>`).join("")}<button class="btn btn-primary">შენახვა</button></form><p class="small muted">გამორთული საგანი ქრება საგნების სიიდან და კალენდრიდან.</p>`;
      B.querySelector("#sf").addEventListener("submit", async (e) => { e.preventDefault(); const v = {}; SUBJECT_ORDER.forEach((s) => (v[s] = e.target[s].checked)); await store.saveSetting("subjects", v); toast("შენახულია"); });
    } else if (tab === "lessons") {
      const list = await store.listCustomLessons();
      B.innerHTML = `<p><a class="btn btn-primary" href="#/import">${icon("upload")}ახალი გაკვეთილი ფაილიდან (PDF / Word / PowerPoint)</a></p>
        <table class="tbl"><thead><tr><th>სათაური</th><th>კლასი</th><th>საგანი</th><th>სტატუსი</th><th></th></tr></thead><tbody>${list.map((l) => `<tr><td><a href="#/lesson/custom-${l.id}">${esc(l.title)}</a></td><td>${l.grade}</td><td>${esc(SUBJECTS[l.subject]?.short || l.subject)}</td><td>${l.published ? '<span class="tag ok">გამოქვეყნებული</span>' : '<span class="tag">მონახაზი</span>'}</td><td class="row">${String(l.id).startsWith("local-") ? "" : `<button class="btn btn-sm" data-pub="${l.id}" data-v="${!l.published}">${l.published ? "დამალვა" : "გამოქვეყნება"}</button>`}<button class="btn btn-sm btn-danger" data-del="${l.id}">წაშლა</button></td></tr>`).join("") || '<tr><td colspan="5" class="muted">საკუთარი გაკვეთილები ჯერ არ არის.</td></tr>'}</tbody></table>
        <h2>ჩაშენებული პროგრამა</h2><p class="muted">I–V კლასები × 7 საგანი — <a href="#/grade/1">ნახვა</a>.</p>`;
      B.querySelectorAll("[data-pub]").forEach((b) => b.addEventListener("click", async () => { await store.setLessonPublished(b.dataset.pub, b.dataset.v === "true"); route(); }));
      B.querySelectorAll("[data-del]").forEach((b) => b.addEventListener("click", async () => { if (confirm("წავშალოთ გაკვეთილი?")) { await store.deleteCustomLesson(b.dataset.del); route(); } }));
    } else if (tab === "teachers") {
      const dis = new Set(store.settings.tutors?.disabled || []);
      B.innerHTML = `<p class="muted">გამორთული მასწავლებელი არ გამოჩნდება არჩევანში.</p><div class="roster">${TUTORS.map((t) => `<label class="t" style="cursor:pointer"><img src="${tutorBase(t.id)}/thumb.webp" alt="" style="aspect-ratio:1"/><div><strong>${esc(t.name)}</strong><span>${esc(t.title)}</span><br><span class="small">ხმა: ${t.voice.gender === "male" ? "მამრობითი" : "მდედრობითი"} ტემბრი · ${t.voice.pitch}</span><br><input type="checkbox" data-tut="${t.id}" ${dis.has(t.id) ? "" : "checked"}/> ჩართული</div></label>`).join("")}</div>`;
      B.querySelectorAll("[data-tut]").forEach((c) => c.addEventListener("change", async () => { c.checked ? dis.delete(c.dataset.tut) : dis.add(c.dataset.tut); await store.saveSetting("tutors", { disabled: [...dis] }); toast("შენახულია"); }));
    } else if (tab === "calendar") {
      const c = store.settings.calendar || defaultCalendar();
      B.innerHTML = `<form class="form" id="cf"><label>სასწავლო წლის დაწყება<input type="date" name="start" value="${c.start}" required/></label><label>დასრულება<input type="date" name="end" value="${c.end}" required/></label>
        <label>არდადეგები (თითო ხაზზე: დან;მდე;სახელი)<textarea name="breaks" rows="5">${(c.breaks || []).map((b) => `${b.from};${b.to};${b.name}`).join("\n")}</textarea></label><button class="btn btn-primary">შენახვა</button></form>
        <p class="notice warn" style="margin-top:14px">2026–2027 წლის არდადეგების ოფიციალური თარიღები შეამოწმეთ განათლების სამინისტროს ბრძანებაში და აქ შეიტანეთ. უქმე დღეები (შრომის კოდექსი) ავტომატურად გამოირიცხება: ${Object.keys(HOLIDAYS).length} დღე.</p>`;
      B.querySelector("#cf").addEventListener("submit", async (e) => {
        e.preventDefault();
        const breaks = e.target.breaks.value.split("\n").map((l) => l.split(";").map((x) => x.trim())).filter((p) => p.length >= 2 && /^\d{4}-\d{2}-\d{2}$/.test(p[0]) && /^\d{4}-\d{2}-\d{2}$/.test(p[1])).map(([from, to, name]) => ({ from, to, name: name || "არდადეგები" }));
        await store.saveSetting("calendar", { start: e.target.start.value, end: e.target.end.value, breaks }); toast("კალენდარი შენახულია");
      });
    } else if (tab === "system") {
      const qs = await store.adminQuestions();
      const audit = await store.adminAudit();
      B.innerHTML = `<div class="cards"><div class="card"><h3>AI პასუხები (სერვერზე)</h3><p class="small muted">ჩართვის შემთხვევაში, როცა ადგილობრივი ცოდნა პასუხს ვერ პოულობს, კითხვა იგზავნება Vercel-ის ფუნქციაზე, რომელიც იყენებს Google Gemini-ის უფასო გეგმის გასაღებს (GEMINI_API_KEY Vercel-ის გარემოს ცვლადებში). ფასიანი API არ გამოიყენება.</p>
          <label class="check"><input type="checkbox" id="aiOn" ${store.settings.ai?.remote_enabled ? "checked" : ""}/> ჩართული</label><p class="small" id="aiStatus">მოწმდება…</p></div>
        <div class="card"><h3>ხმა</h3><p class="small">${esc(voice.describe())}</p><p class="small muted">მოწყობილობის ქართული ხმა: ${voice.hasGeorgianSystemVoice() ? "არის" : "არ არის (გამოიყენება Piper)"}.</p></div></div>
        <h2>უპასუხო კითხვები (${qs.length})</h2><table class="tbl"><thead><tr><th>თარიღი</th><th>გაკვეთილი</th><th>კითხვა</th></tr></thead><tbody>${qs.map((q) => `<tr><td>${new Date(q.created_at).toLocaleString("ka-GE")}</td><td>${esc(q.lesson_id || "")}</td><td>${esc(q.question)}</td></tr>`).join("") || '<tr><td colspan="3" class="muted">ცარიელია.</td></tr>'}</tbody></table>
        <h2>აუდიტის ჟურნალი</h2><table class="tbl"><tbody>${audit.slice(0, 30).map((a) => `<tr><td>${new Date(a.created_at).toLocaleString("ka-GE")}</td><td>${esc(a.action)}</td></tr>`).join("") || '<tr><td class="muted">ცარიელია.</td></tr>'}</tbody></table>`;
      fetch("/api/ask", { method: "GET" }).then((r) => r.json()).then((j) => { document.getElementById("aiStatus").textContent = j.configured ? "სერვერის გასაღები დაყენებულია." : "სერვერზე GEMINI_API_KEY არ არის დაყენებული — ჩართვის შემთხვევაშიც იმუშავებს მხოლოდ ადგილობრივი პასუხები."; }).catch(() => (document.getElementById("aiStatus").textContent = "სერვერი მიუწვდომელია."));
      B.querySelector("#aiOn").addEventListener("change", async (e) => { await store.saveSetting("ai", { remote_enabled: e.target.checked }); toast("შენახულია"); });
    }
  } catch (e) { B.innerHTML = `<p class="notice bad">${esc(e.message)}</p>`; }
};

// ---------- import ----------
pages.import = () => shell("cabinet", `<main class="page"><span class="tag">PDF · Word (DOCX) · PowerPoint (PPTX) · TXT</span><h1>გაკვეთილი ფაილიდან</h1>
  <p class="lead">ატვირთე სასწავლო მასალა — ის ბრაუზერში დამუშავდება (სერვერზე არ იგზავნება) და გადაიქცევა გაკვეთილად: სლაიდები, მასწავლებლის ახსნა, დაფა და ავტომატური კითხვები.</p>
  <form class="form" id="impForm" style="max-width:560px"><label>ფაილი<input type="file" name="file" accept=".pdf,.docx,.pptx,.txt,.md" required/></label><label>სათაური (არასავალდებულო)<input name="title" maxlength="160"/></label>
  <label>კლასი<select name="grade">${[1, 2, 3, 4, 5].map((g) => `<option>${g}</option>`).join("")}</select></label><label>საგანი<select name="subject">${SUBJECT_ORDER.map((s) => `<option value="${s}">${esc(SUBJECTS[s].name)}</option>`).join("")}</select></label>
  <button class="btn btn-primary">${icon("upload")}დამუშავება</button></form><div id="impOut" style="margin-top:18px"></div>
  <p class="small muted">შეზღუდვები: სკანირებული PDF (მხოლოდ სურათები) ტექსტს არ შეიცავს — OCR ჯერ არ არის. ძველი .doc/.ppt ფორმატი შეინახე DOCX/PPTX-ად. მაქს. 40 გვერდი.</p></main>`);
pages.import.after = () => {
  document.getElementById("impForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const out = document.getElementById("impOut");
    out.innerHTML = `<p class="notice">მუშავდება…</p>`;
    try {
      const { fileToLesson } = await import("./importer.js");
      const L = await fileToLesson(e.target.file.files[0], { grade: +e.target.grade.value, subject: e.target.subject.value, title: e.target.title.value.trim() });
      sessionStorage.setItem("mimo.imported", JSON.stringify(L));
      out.innerHTML = `<div class="card"><h3>${esc(L.title)}</h3><p class="muted">${L.slides.length} სლაიდი · ${L.practice ? L.practice.spec[0].bank.length : 0} ავტომატური კითხვა</p><ol>${L.slides.slice(0, 8).map((s) => `<li>${esc(s.title)}</li>`).join("")}</ol>
        <div class="row"><a class="btn btn-primary" href="#/lesson/${L.id}">${icon("play")}გაკვეთილის გახსნა</a><button class="btn" id="saveL">${icon("download")}შენახვა ${store.online ? (store.isAdmin ? "და გამოქვეყნება" : "ჩემს ანგარიშზე") : "ამ მოწყობილობაზე"}</button></div></div>`;
      document.getElementById("saveL").addEventListener("click", async () => { try { const id = await store.saveCustomLesson(L, { publish: true }); toast("შენახულია"); location.hash = "#/lesson/custom-" + id; } catch (err) { toast(err.message); } });
    } catch (err) { out.innerHTML = `<p class="notice bad">${esc(err.message)}</p>`; }
  });
};

// ---------- settings ----------
pages.settings = () => shell("", `<main class="page"><h1>პარამეტრები</h1>
  <div class="cards"><div class="card"><h3>მასწავლებლის ხმა</h3><p class="small muted" id="vDesc">${esc(voice.describe())}</p>
    <select class="inp" id="vPref" style="width:100%"><option value="auto">ავტომატური (ჯერ მოწყობილობის ქართული ხმა, მერე Piper)</option><option value="system">მხოლოდ მოწყობილობის ხმა</option><option value="piper">Piper „Natia“ (ბრაუზერში, ~63 მბ ერთხელ)</option><option value="off">ხმის გარეშე (მხოლოდ სუბტიტრები)</option></select>
    <div class="row" style="margin-top:10px"><button class="btn btn-sm" id="vTest">${icon("volume")}მოსმენა</button><span id="vMsg" class="small muted"></span></div></div>
  <div class="card"><h3>ხმოვანი კითხვები</h3><p class="small muted">ქართული მეტყველების ამოცნობა მუშაობს Chrome-სა და Edge-ში (ka-GE). Safari/Firefox-ში დაწერე კითხვა.</p><button class="btn btn-sm" id="micTest">${icon("mic")}მიკროფონის შემოწმება</button><p class="small" id="micOut"></p></div>
  <div class="card"><h3>ამ მოწყობილობის მონაცემები</h3><p class="small muted">სტუმრის პროგრესი ინახება მხოლოდ ამ ბრაუზერში.</p><button class="btn btn-sm btn-danger" id="clearLocal">${icon("trash")}გასუფთავება</button></div></div></main>`);
pages.settings.after = () => {
  const sel = document.getElementById("vPref"); sel.value = voice.pref;
  sel.addEventListener("change", () => { voice.setPref(sel.value); document.getElementById("vDesc").textContent = voice.describe(); });
  document.getElementById("vTest").addEventListener("click", async () => {
    const m = document.getElementById("vMsg");
    voice.onStatus = (s) => { if (s.kind === "download") m.textContent = `იტვირთება ${s.pct}%`; else if (s.kind === "playing") m.textContent = "ჟღერს…"; else if (s.kind === "error") m.textContent = "შეცდომა: " + s.message; };
    voice.ensureCtx();
    m.textContent = "მზადდება…";
    await voice.speak("გამარჯობა! მე შენი მასწავლებელი ვარ. დღეს ერთად ვისწავლით.", { tutor: getTutor(store.activeChild?.tutor || "jimingge") });
    m.textContent = "დასრულდა.";
  });
  document.getElementById("micTest").addEventListener("click", async () => {
    const o = document.getElementById("micOut");
    const { listenOnce } = await import("./voice.js");
    o.textContent = "ილაპარაკე ქართულად…";
    try { const t = await listenOnce({ onInterim: (x) => (o.textContent = x) }); o.textContent = t ? `ამოცნობილია: „${t}“` : "ვერაფერი გავიგე."; } catch (e) { o.textContent = e.message; }
  });
  document.getElementById("clearLocal").addEventListener("click", () => { if (confirm("გავასუფთაოთ ამ მოწყობილობის მონაცემები?")) { store.clearLocal(); toast("გასუფთავდა"); } });
};

pages.privacy = () => shell("", `<main class="page" style="max-width:860px"><h1>კონფიდენციალურობა და პირობები</h1><p class="muted">ვერსია ${CONSENT_VERSION}</p>
  <h2>ვინ ვართ</h2><p>MIMO AI SCHOOL არის უფასო, არაკომერციული ქართული საგანმანათლებლო პლატფორმა I–V კლასის მოსწავლეებისთვის.</p>
  <h2>რა მონაცემებს ვამუშავებთ</h2><ul><li><b>მშობელი:</b> სახელი, ელ-ფოსტა, პაროლის ჰეში (Supabase Auth), თანხმობის თარიღი და ვერსია, PIN-კოდის ჰეში.</li><li><b>ბავშვი:</b> მხოლოდ მეტსახელი, კლასი და არჩეული მასწავლებელი. გვარი, დაბადების თარიღი, ფოტო ან ელ-ფოსტა <b>არ</b> გროვდება.</li><li><b>სწავლის მონაცემები:</b> გავლილი გაკვეთილები, ხანგრძლივობა, სავარჯიშოების/ტესტების შედეგები, უპასუხო კითხვები (მასწავლებლის ცოდნის გასაუმჯობესებლად).</li></ul>
  <h2>რაც არ ტოვებს მოწყობილობას</h2><ul><li>ხმოვანი კითხვები: ამოცნობას ასრულებს თქვენი ბრაუზერი (Chrome/Edge — Google/Microsoft-ის სერვისი ბრაუზერის პირობებით). MIMO აუდიოს არ ინახავს.</li><li>ატვირთული ფაილები (PDF/Word/PowerPoint) მუშავდება ბრაუზერში; სერვერზე ინახება მხოლოდ იმ შემთხვევაში, თუ თავად დააჭერთ „შენახვას“.</li><li>Piper-ის ხმის მოდელი ერთხელ ჩამოიტვირთება Hugging Face-იდან და ინახება ბრაუზერში.</li></ul>
  <h2>სამართლებრივი საფუძველი</h2><p>მშობლის/კანონიერი წარმომადგენლის თანხმობა (GDPR მუხ. 6(1)(ა) და მუხ. 8; საქართველოს კანონი „პერსონალურ მონაცემთა დაცვის შესახებ“).</p>
  <h2>შენახვა და უსაფრთხოება</h2><p>მონაცემები ინახება Supabase-ში (ევროკავშირის რეგიონი, eu-west-1), რიგის დონის დაცვით (RLS): მშობელი ხედავს მხოლოდ საკუთარი ბავშვის მონაცემებს. კავშირი დაშიფრულია (HTTPS). რეკლამა და მესამე მხარის თრექერები არ გამოიყენება.</p>
  <h2>თქვენი უფლებები</h2><p>მშობლის კაბინეტიდან შეგიძლიათ ნებისმიერ დროს: მონაცემების გადმოწერა (JSON), ბავშვის პროფილის ან მთელი ანგარიშის სამუდამო წაშლა, თანხმობის გაუქმება (ანგარიშის წაშლით).</p>
  <h2>შეზღუდვები</h2><p>AI მასწავლებელი შეიძლება შეცდეს. პლატფორმა ეხმარება სწავლას, მაგრამ არ ანაცვლებს სკოლას, მასწავლებელს ან მშობელს.</p></main>`);

pages.licenses = () => shell("", `<main class="page" style="max-width:860px"><h1>ლიცენზიები</h1><ul style="line-height:1.9">
  <li><b>Companion Space</b> — კოდი და დიზაინი, Apache-2.0, © 2026 Johnson Du. <a href="https://github.com/Johnson-Durui/Companion-Space" target="_blank" rel="noopener">GitHub</a></li>
  <li><b>19 მასწავლებლის პორტრეტი და ემოციის სურათები, 4 ფენოვანი 2.5D მოდელი</b> — Apache-2.0 (AI-ით შექმნილი, assets/avatars/LICENSES.md). ორიგინალი დემოს ვიდეოკლიპები და ტუჩების ატლასები <b>არ</b> გამოიყენება: მათი ლიცენზია (Google AI Terms / MiniMax H3) გავრცელებას კრძალავს.</li>
  <li><b>Piper TTS / piper-tts-web</b> — MIT. ხმა <b>ka_GE „Natia“</b> — RHVoice-ის მონაცემებზე, მხოლოდ არაკომერციული გამოყენება.</li>
  <li><b>ONNX Runtime Web</b> — MIT. <b>Supabase JS</b> — MIT. <b>PDF.js</b> — Apache-2.0. <b>Mammoth</b> — BSD-2. <b>JSZip</b> — MIT/GPLv3 (MIT-ით).</li>
  <li><b>Noto Sans/Serif Georgian</b> — SIL Open Font License 1.1.</li>
  <li>სასწავლო შინაარსი, სავარჯიშოების გენერატორები და ილუსტრაციები — MIMO AI SCHOOL-ის ორიგინალი.</li></ul></main>`);

// ---------------- router ----------------
async function route() {
  leaveClassroom();
  const h = location.hash.replace(/^#\/?/, "") || "home";
  const [path, qs] = h.split("?");
  const [name, ...args] = path.split("/");
  const q = new URLSearchParams(qs || "");
  const page = pages[name] || pages.home;
  document.title = "MIMO AI SCHOOL — ქართული ვირტუალური სკოლა";
  if (name !== "lesson") { const t = getTutor(store.activeChild?.tutor || "jimingge"); applyTutorTheme(t); }
  app.innerHTML = page(args, q);
  wireShell();
  window.scrollTo(0, 0);
  if (page.after) await page.after(args, q);
}

window.addEventListener("hashchange", route);
route();
store.ready.then(() => {
  if (!/^#\/lesson\//.test(location.hash)) route();
  if (store.user && !store.profile && !/consent|register|login/.test(location.hash)) location.hash = "#/consent";
});
store.on(() => { const ch = store.activeChild; if (ch) applyTutorTheme(getTutor(ch.tutor)); });
window.__mimoStore = store;
