// PDF / Word (DOCX) / PowerPoint (PPTX) / TXT → ინტერაქტიული გაკვეთილი. ყველაფერი ბრაუზერში მუშავდება, ფაილი სერვერზე არ იგზავნება.
import { rng, shuffle } from "./exercises.js";

function loadScript(src) {
  return new Promise((res, rej) => {
    if (document.querySelector(`script[src="${src}"]`)) return res();
    const s = document.createElement("script");
    s.src = src; s.onload = res; s.onerror = () => rej(new Error("ბიბლიოთეკა ვერ ჩაიტვირთა: " + src));
    document.head.appendChild(s);
  });
}

async function pdfSections(buf) {
  const pdfjs = await import("/vendor/pdfjs/pdf.min.mjs");
  pdfjs.GlobalWorkerOptions.workerSrc = "/vendor/pdfjs/pdf.worker.min.mjs";
  const doc = await pdfjs.getDocument({ data: buf }).promise;
  const out = [];
  for (let p = 1; p <= Math.min(doc.numPages, 40); p++) {
    const page = await doc.getPage(p);
    const tc = await page.getTextContent();
    let text = "", lastY = null;
    for (const it of tc.items) {
      const y = it.transform?.[5];
      if (lastY !== null && Math.abs(y - lastY) > 4) text += "\n";
      text += it.str; lastY = y;
    }
    text = text.replace(/[ \t]+/g, " ").trim();
    if (text) out.push({ title: firstLine(text) || `გვერდი ${p}`, text });
  }
  if (!out.length) throw new Error("PDF-ში ტექსტი ვერ მოიძებნა (შესაძლოა სკანირებული სურათებია). სკანირებული PDF-ისთვის OCR ამ ვერსიაში არ არის.");
  return out;
}

async function docxSections(buf) {
  await loadScript("/vendor/mammoth.browser.min.js");
  const { value: html } = await window.mammoth.convertToHtml({ arrayBuffer: buf });
  const div = document.createElement("div");
  div.innerHTML = html;
  const out = [];
  let cur = null;
  for (const el of div.children) {
    const t = el.textContent.trim();
    if (!t) continue;
    if (/^H[1-3]$/.test(el.tagName)) { cur = { title: t, text: "" }; out.push(cur); }
    else { if (!cur) { cur = { title: firstLine(t), text: "" }; out.push(cur); } cur.text += (cur.text ? "\n" : "") + t; }
  }
  return chunkLong(out);
}

async function pptxSections(buf) {
  await loadScript("/vendor/jszip.min.js");
  const zip = await window.JSZip.loadAsync(buf);
  const slides = Object.keys(zip.files).filter((f) => /^ppt\/slides\/slide\d+\.xml$/.test(f)).sort((a, b) => +a.match(/\d+/)[0] - +b.match(/\d+/)[0]);
  const out = [];
  for (const f of slides) {
    const xml = await zip.file(f).async("string");
    const doc = new DOMParser().parseFromString(xml, "application/xml");
    const paras = [...doc.getElementsByTagNameNS("*", "p")].map((p) => [...p.getElementsByTagNameNS("*", "t")].map((t) => t.textContent).join("")).filter((x) => x.trim());
    const n = f.match(/\d+/)[0];
    const notesF = `ppt/notesSlides/notesSlide${n}.xml`;
    let notes = "";
    if (zip.file(notesF)) {
      const nx = new DOMParser().parseFromString(await zip.file(notesF).async("string"), "application/xml");
      notes = [...nx.getElementsByTagNameNS("*", "t")].map((t) => t.textContent).join(" ").replace(/\s+/g, " ").trim();
    }
    if (paras.length) out.push({ title: paras[0], text: [paras.slice(1).join("\n"), notes].filter(Boolean).join("\n") || paras[0] });
  }
  if (!out.length) throw new Error("PowerPoint-ში ტექსტი ვერ მოიძებნა.");
  return out;
}

function txtSections(text) {
  const blocks = text.split(/\n\s*\n/).map((b) => b.trim()).filter(Boolean);
  return chunkLong(blocks.map((b) => ({ title: firstLine(b), text: b })));
}

function firstLine(t) { return String(t).split("\n")[0].trim().slice(0, 90); }
function chunkLong(secs) {
  const out = [];
  for (const s of secs) {
    const sents = splitSentences(s.text);
    if (sents.length <= 6) { out.push(s); continue; }
    for (let i = 0; i < sents.length; i += 5) out.push({ title: i ? `${s.title} (გაგრძელება)` : s.title, text: sents.slice(i, i + 5).join(" ") });
  }
  return out.slice(0, 30);
}
function splitSentences(t) { return (String(t).replace(/\s+/g, " ").match(/[^.!?…]+[.!?…]+|[^.!?…]+$/g) || []).map((x) => x.trim()).filter((x) => x.length > 2); }

// ავტომატური კითხვები: ტექსტიდან ერთი მნიშვნელოვანი სიტყვის გამოტოვება (ცოდნის შემოწმება ტექსტის მიხედვით)
function clozeItems(sections, seed) {
  const r = rng(seed);
  const all = sections.flatMap((s) => splitSentences(s.text).map((x) => ({ x, s })));
  const words = [...new Set(all.flatMap(({ x }) => x.split(/[\s,;:()«»„“"]+/).filter((w) => w.length >= 5 && /^[\p{L}-]+$/u.test(w))))];
  const items = [];
  for (const { x } of shuffle(r, all)) {
    const cands = x.split(/[\s,;:()«»„“"]+/).filter((w) => w.length >= 5 && /^[\p{L}-]+$/u.test(w));
    if (!cands.length || x.length > 220) continue;
    const ans = cands.sort((a, b) => b.length - a.length)[0];
    const distract = shuffle(r, words.filter((w) => w !== ans && Math.abs(w.length - ans.length) < 5)).slice(0, 3);
    if (distract.length < 2) continue;
    items.push({ kind: "choice", prompt: `შეავსე გამოტოვებული: „${x.replace(ans, "_____")}“`, say: `შეავსე გამოტოვებული სიტყვა: ${x.replace(ans, "...")}`, options: shuffle(r, [ans, ...distract]), answer: ans, explain: `ტექსტში წერია: „${x}“`, skill: "imported" });
    if (items.length >= 12) break;
  }
  return items;
}

export async function fileToLesson(file, { grade = 1, subject = "georgian", title = "" } = {}) {
  const name = file.name || "ფაილი";
  const ext = name.split(".").pop().toLowerCase();
  const buf = await file.arrayBuffer();
  let secs;
  if (ext === "pdf") secs = await pdfSections(buf);
  else if (ext === "docx") secs = await docxSections(buf);
  else if (ext === "pptx") secs = await pptxSections(buf);
  else if (ext === "txt" || ext === "md") secs = txtSections(new TextDecoder().decode(buf));
  else throw new Error("მხარდაჭერილია: PDF, DOCX, PPTX, TXT. (ძველი .doc/.ppt ჯერ შეინახე ახალ ფორმატში.)");
  secs = secs.filter((s) => s.text && s.text.trim().length > 3);
  if (!secs.length) throw new Error("ფაილში საკმარისი ტექსტი ვერ მოიძებნა.");
  const bank = clozeItems(secs, name + secs.length);
  const lessonTitle = title || name.replace(/\.[^.]+$/, "");
  return {
    id: "imported-" + Date.now(),
    grade, subject, title: lessonTitle, subtitle: `იმპორტირებული: ${name}`,
    tutor: "jimingge", imported: true,
    goals: secs.slice(0, 5).map((s) => s.title),
    intro: `დღეს ვისწავლით მასალას „${lessonTitle}“. დავიწყოთ!`,
    slides: secs.map((s, i) => {
      const sents = splitSentences(s.text);
      return { kicker: `ნაწილი ${i + 1}`, title: s.title, body: sents.slice(0, 3).join(" ").slice(0, 320), visual: { type: "text", big: String(i + 1).padStart(2, "0"), small: s.title.slice(0, 40) },
        say: sents.join(" ").slice(0, 900) || s.title, simple: `მოკლედ: ${sents.slice(0, 2).join(" ")}`, why: `ეს ნაწილი გვეხმარება გავიგოთ თემა „${lessonTitle}“.`, points: sents.slice(0, 4).map((x, k) => ({ label: `აზრი ${k + 1}`, say: x })) };
    }),
    board: { title: "დაფა: ჩანიშნე მთავარი აზრები", steps: secs.slice(0, 5).map((s, i) => ({ label: s.title.slice(0, 24), say: splitSentences(s.text)[0] || s.title, visual: { type: "text", big: s.title.slice(0, 22), small: (splitSentences(s.text)[0] || "").slice(0, 60) } })) },
    practice: bank.length ? { spec: [{ bank }], count: Math.min(6, bank.length) } : null,
    quiz: bank.length ? { spec: [{ bank }], count: Math.min(5, bank.length) } : null,
    qa: secs.map((s) => ({ k: s.title.toLowerCase().split(/\s+/).filter((w) => w.length > 3), a: splitSentences(s.text).slice(0, 2).join(" ") })),
    summary: secs.slice(0, 6).map((s) => `${s.title}: ${splitSentences(s.text)[0] || ""}`),
  };
}
