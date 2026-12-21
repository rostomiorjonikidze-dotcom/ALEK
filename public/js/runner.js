// სავარჯიშოების/ტესტის/გამოცდის გამშვები. მასწავლებელი კითხულობს დავალებას, ამოწმებს და ხსნის შეცდომას.
import { renderVisual } from "./visuals.js";
import { isCorrect } from "./exercises.js";
import { icon } from "./icons.js";

const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

export function runExercises(el, { items, mode = "practice", title = "", teacher, onDone, onItem }) {
  // mode: practice (მყისიერი ახსნა, მეორე ცდა) | quiz/exam (შეფასება ბოლოს)
  let i = 0;
  const results = items.map(() => null);
  let tries = 0;
  let destroyed = false;

  function progressBar() {
    return `<div class="ex-progress">${items.map((_, k) => `<i class="${results[k] === true ? "ok" : results[k] === false ? "bad" : k === i ? "cur" : ""}"></i>`).join("")}</div>`;
  }

  function show() {
    if (destroyed) return;
    const it = items[i];
    tries = 0;
    el.innerHTML = `<div class="ex-card" data-testid="exercise">
      <div class="ex-head"><span>${esc(title)} · ${i + 1} / ${items.length}</span>${progressBar()}</div>
      <p class="ex-prompt">${esc(it.prompt)}</p>
      ${it.visual ? `<div class="ex-visual">${renderVisual(it.visual)}</div>` : ""}
      ${it.kind === "choice"
        ? `<div class="ex-options">${it.options.map((o) => `<button type="button" data-v="${esc(o)}">${esc(o)}</button>`).join("")}</div>`
        : `<form class="ex-input"><input name="a" autocomplete="off" inputmode="${/^[\d,./-]+$/.test(it.answer) ? "decimal" : "text"}" aria-label="პასუხი" placeholder="ჩაწერე პასუხი" required /><button class="btn btn-primary">${icon("check")}შემოწმება</button></form>`}
      <div class="ex-feedback" hidden></div>
      <div class="ex-actions">
        <button type="button" class="btn btn-sm" data-act="read">${icon("volume")}წამიკითხე</button>
        ${mode === "practice" ? `<button type="button" class="btn btn-sm" data-act="hint">${icon("bulb")}მინიშნება</button>` : ""}
        <span class="grow"></span>
        <button type="button" class="btn btn-sm btn-primary" data-act="next" hidden>შემდეგი ${icon("right")}</button>
      </div></div>`;
    teacher?.say(it.say || it.prompt, "curious");
    onItem?.(it, i);
    el.querySelectorAll(".ex-options button").forEach((b) => b.addEventListener("click", () => answer(b.dataset.v, b)));
    el.querySelector(".ex-input")?.addEventListener("submit", (e) => { e.preventDefault(); answer(e.target.a.value); });
    el.querySelector("[data-act=read]").addEventListener("click", () => teacher?.say(it.say || it.prompt, "focused"));
    el.querySelector("[data-act=hint]")?.addEventListener("click", () => hint());
    el.querySelector("[data-act=next]").addEventListener("click", next);
    el.querySelector(".ex-input input")?.focus({ preventScroll: true });
  }

  function hint() {
    const it = items[i];
    const fb = el.querySelector(".ex-feedback");
    fb.hidden = false; fb.className = "ex-feedback";
    fb.innerHTML = `${it.hint ? renderVisual(it.hint) : ""}<p>${esc(it.explain)}</p>`;
    teacher?.say(it.explain, "caring");
  }

  function lock() {
    el.querySelectorAll(".ex-options button, .ex-input input, .ex-input button").forEach((b) => (b.disabled = true));
    el.querySelector("[data-act=next]").hidden = false;
  }

  function answer(v, btn) {
    const it = items[i];
    const ok = isCorrect(it, v);
    const fb = el.querySelector(".ex-feedback");
    if (mode !== "practice") {
      results[i] = ok;
      btn?.classList.add("ok");
      lock();
      setTimeout(next, 350);
      return;
    }
    tries++;
    if (ok) {
      results[i] = results[i] === null ? true : results[i];
      btn?.classList.add("ok");
      fb.hidden = false; fb.className = "ex-feedback ok";
      fb.innerHTML = `<b>სწორია!</b> ${esc(it.explain)}`;
      teacher?.praise(it);
      lock();
    } else {
      btn?.classList.add("bad");
      if (btn) btn.disabled = true;
      fb.hidden = false; fb.className = "ex-feedback bad";
      if (tries >= 2) {
        results[i] = false;
        fb.innerHTML = `${it.hint ? renderVisual(it.hint) : ""}<p><b>სწორი პასუხია: ${esc(it.answer)}.</b> ${esc(it.explain)}</p>`;
        teacher?.reexplain(it);
        el.querySelectorAll(".ex-options button").forEach((b) => { if (b.dataset.v === it.answer) b.classList.add("ok"); });
        lock();
      } else {
        results[i] = false;
        fb.innerHTML = `<b>ჯერ არა.</b> კიდევ ერთხელ სცადე — დააჭირე „მინიშნებას“, თუ გინდა.`;
        teacher?.retry(it);
        const inp = el.querySelector(".ex-input input"); if (inp) { inp.value = ""; inp.focus(); }
      }
    }
  }

  function next() {
    i++;
    if (i < items.length) return show();
    finish();
  }

  function finish() {
    const score = results.filter((x) => x === true).length;
    const weak = items.filter((_, k) => results[k] !== true).map((it) => it.skill).filter(Boolean);
    const wrongItems = items.filter((_, k) => results[k] !== true);
    const pct = Math.round((score / items.length) * 100);
    el.innerHTML = `<div class="ex-card" data-testid="result"><div class="result-big"><div class="muted">${esc(title)}</div><div class="score">${score} / ${items.length}</div><div class="bar" style="max-width:380px;margin:8px auto"><i style="width:${pct}%"></i></div>
      <p>${pct >= 90 ? "შესანიშნავია! ეს თემა კარგად იცი." : pct >= 60 ? "კარგია! რამდენიმე საკითხი კიდევ ერთხელ გავიმეოროთ." : "მოდი, ეს თემა კიდევ ერთხელ ნელა გავიაროთ."}</p></div>
      ${wrongItems.length ? `<h3>გასამეორებელი:</h3><ul>${wrongItems.map((it) => `<li>${esc(it.prompt)} — <b>${esc(it.answer)}</b><br><span class="muted small">${esc(it.explain)}</span></li>`).join("")}</ul>` : ""}
      <div class="ex-actions">${wrongItems.length ? `<button class="btn" data-act="redo">${icon("again")}შეცდომების გამეორება</button>` : ""}<span class="grow"></span></div></div>`;
    el.querySelector("[data-act=redo]")?.addEventListener("click", () => runExercises(el, { items: wrongItems, mode: "practice", title: "შეცდომების გამეორება", teacher, onDone: () => {}, onItem }));
    onDone?.({ score, total: items.length, weak, pct });
  }

  show();
  return { destroy() { destroyed = true; } };
}
