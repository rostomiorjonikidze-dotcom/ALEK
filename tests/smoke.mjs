import { chromium } from "playwright-core";
const BASE = process.argv[2] || "http://localhost:8765";
const shots = "/home/claude/tests/shots";
import fs from "fs"; fs.mkdirSync(shots, { recursive: true });
const browser = await chromium.launch({ executablePath: "/usr/bin/google-chrome", args: ["--autoplay-policy=no-user-gesture-required", "--no-sandbox"] });
const results = [];
const ok = (name, cond, info = "") => { results.push({ name, pass: !!cond, info }); console.log((cond ? "PASS " : "FAIL ") + name + (info ? " — " + info : "")); };

for (const vp of [{ name: "desktop", w: 1440, h: 900 }, { name: "mobile", w: 390, h: 844 }]) {
  const ctx = await browser.newContext({ viewport: { width: vp.w, height: vp.h }, locale: "ka-GE" });
  const page = await ctx.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.addInitScript(() => localStorage.setItem("mimo.voice.engine", "off"));
  await page.goto(BASE + "/#/", { waitUntil: "networkidle" });
  ok(`${vp.name}: home renders`, await page.locator("text=ისწავლე ქართულად").count());
  await page.screenshot({ path: `${shots}/${vp.name}-home.png` });
  await page.click("[data-testid=start-flagship]");
  await page.waitForSelector("[data-testid=slide]");
  await page.waitForTimeout(1500);
  ok(`${vp.name}: flagship slide`, await page.locator("text=რას ნიშნავს შეკრება?").count());
  const rig = await page.evaluate(() => document.getElementById("tutorCard").classList.contains("has-rig"));
  ok(`${vp.name}: 2.5D rig loaded (xuechuan)`, rig);
  // canvas non-empty
  const px = await page.evaluate(() => { const c = document.getElementById("tutorCanvas"); const d = c.getContext("2d").getImageData(360, 400, 1, 1).data; return d[3]; });
  ok(`${vp.name}: rig canvas drawn`, px > 0, "alpha=" + px);
  // simulate speech frames → mouth variants
  const mouth = await page.evaluate(async () => { const st = window.__mimo.stage; st.setSpeech({ speaking: true, viseme: "aa", level: 0.9 }); await new Promise((r) => setTimeout(r, 300)); const a = st.mouthOpen; st.setSpeech({ speaking: false }); return a; });
  ok(`${vp.name}: lip-sync mouth opens on speech`, mouth > 0.2, "open=" + mouth.toFixed(2));
  await page.screenshot({ path: `${shots}/${vp.name}-lesson.png` });
  // points
  await page.click("[data-pt='1']");
  ok(`${vp.name}: point changes visual`, await page.locator("text=სულ 5").count());
  await page.click("#teachBtn");
  await page.waitForTimeout(300);
  ok(`${vp.name}: subtitle shows teacher text`, (await page.textContent("#subText")).length > 20);
  // ask question
  await page.fill("#askInput", "რა არის შეკრება?");
  await page.press("#askInput", "Enter");
  await page.waitForTimeout(400);
  ok(`${vp.name}: teacher answers question`, await page.locator(".chat-log .a").count());
  await page.fill("#askInput", "ვერ გავიგე, გაიმეორე");
  await page.press("#askInput", "Enter");
  await page.waitForTimeout(400);
  ok(`${vp.name}: repeat intent re-explains simpler`, (await page.locator(".chat-log .a").last().textContent()).includes("შეკრება ნიშნავს"));
  // board
  await page.click("[data-tab=board]");
  await page.waitForSelector("[data-testid=board]");
  await page.click("[data-bs='2']");
  ok(`${vp.name}: board step renders number line`, await page.locator("#boardSvg svg").count());
  const box = await page.locator("#ink").boundingBox();
  await page.mouse.move(box.x + 50, box.y + 50); await page.mouse.down(); await page.mouse.move(box.x + 150, box.y + 120, { steps: 5 }); await page.mouse.up();
  const inked = await page.evaluate(() => { const c = document.getElementById("ink"); const d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data; let n = 0; for (let i = 3; i < d.length; i += 4) if (d[i]) n++; return n; });
  ok(`${vp.name}: student can draw on board`, inked > 50, "pixels=" + inked);
  await page.screenshot({ path: `${shots}/${vp.name}-board.png` });
  // practice: answer all correctly using item answer from DOM? read options and pick correct via evaluation of prompt math
  await page.click("[data-tab=practice]");
  await page.waitForSelector("[data-testid=exercise]");
  let answered = 0;
  for (let k = 0; k < 6; k++) {
    if (await page.locator("[data-testid=result]").count()) break;
    const opts = page.locator(".ex-options button");
    if (await opts.count()) { await opts.first().click(); }
    else { await page.fill(".ex-input input", "5"); await page.click(".ex-input button"); }
    await page.waitForTimeout(150);
    const nxt = page.locator("[data-act=next]");
    if (await nxt.isHidden()) { // wrong once; try again then reveal
      const o2 = page.locator(".ex-options button:not([disabled])");
      if (await o2.count()) await o2.first().click(); else { await page.fill(".ex-input input", "6"); await page.click(".ex-input button"); }
      await page.waitForTimeout(150);
    }
    if (await nxt.isVisible()) { await nxt.click(); answered++; }
  }
  await page.waitForSelector("[data-testid=result]", { timeout: 5000 }).catch(() => {});
  ok(`${vp.name}: practice completes with result`, await page.locator("[data-testid=result]").count(), "answered=" + answered);
  await page.screenshot({ path: `${shots}/${vp.name}-practice.png` });
  // tutor switch to stills tutor
  await page.click("[data-tab=tutors]");
  await page.click("[data-pick=panda]");
  await page.waitForTimeout(500);
  ok(`${vp.name}: switch to non-rig tutor`, (await page.textContent("#tutorName")) === "ტუანტუანი");
  await page.click("[data-pick=jimingge]");
  await page.waitForTimeout(1200);
  ok(`${vp.name}: switch to rig tutor jimingge`, await page.evaluate(() => document.getElementById("tutorCard").classList.contains("has-rig")));
  // summary
  await page.click("[data-tab=summary]");
  ok(`${vp.name}: summary`, await page.locator("text=რა ვისწავლეთ").count());
  // grade pages, calendar, exam
  for (const g of [1, 2, 3, 4, 5]) {
    await page.goto(BASE + `/#/grade/${g}`); await page.waitForTimeout(200);
    const n = await page.locator(".card.link").count();
    ok(`${vp.name}: grade ${g} units listed`, n > 25, "cards=" + n);
  }
  // open one lesson per subject in grade 3
  for (const s of ["georgian", "math", "science", "english", "french", "german", "art"]) {
    await page.goto(BASE + `/#/lesson/c-3-${s}-1-0`); await page.waitForSelector("[data-testid=slide]", { timeout: 8000 }).catch(() => {});
    ok(`${vp.name}: lesson c-3-${s}-1-0 opens`, await page.locator("[data-testid=slide]").count());
    await page.click("[data-tab=quiz]"); await page.waitForTimeout(150);
    ok(`${vp.name}: quiz for ${s}`, await page.locator("[data-testid=exercise]").count());
  }
  await page.goto(BASE + "/#/calendar/2?week=2027-02-08"); await page.waitForTimeout(300);
  ok(`${vp.name}: calendar week slots`, (await page.locator(".cal .slot").count()) > 15);
  await page.screenshot({ path: `${shots}/${vp.name}-calendar.png`, fullPage: true });
  await page.goto(BASE + "/#/calendar/2?week=2027-01-04"); await page.waitForTimeout(300);
  ok(`${vp.name}: winter break shown`, await page.locator("text=ზამთრის არდადეგები").count());
  await page.goto(BASE + "/#/exam/3/2027-02-08"); await page.waitForTimeout(500);
  ok(`${vp.name}: weekly exam loads`, await page.locator("[data-testid=exercise]").count());
  // guest student cabinet
  await page.goto(BASE + "/#/student"); await page.waitForTimeout(400);
  if (await page.locator("#guestForm").count()) { await page.fill("#guestForm [name=nick]", "ლუკა"); await page.selectOption("#guestForm [name=grade]", "2"); await page.click("#guestForm button"); await page.waitForTimeout(500); }
  ok(`${vp.name}: guest student cabinet`, await page.locator("text=გამარჯობა, ლუკა").count());
  await page.click("[data-st='4']");
  ok(`${vp.name}: progress tab shows sessions`, await page.locator("text=გავლილი გაკვეთილი").count());
  await page.screenshot({ path: `${shots}/${vp.name}-student.png`, fullPage: true });
  await page.goto(BASE + "/#/tutors"); await page.waitForTimeout(300);
  ok(`${vp.name}: 19 tutors`, (await page.locator(".roster .t").count()) === 19);
  await page.goto(BASE + "/#/privacy"); ok(`${vp.name}: privacy page`, await page.locator("text=თქვენი უფლებები").count());
  const realErr = errors.filter((e) => !/favicon|ERR_|Failed to load resource/.test(e));
  ok(`${vp.name}: no JS errors`, realErr.length === 0, realErr.slice(0, 3).join(" | "));
  await ctx.close();
}
await browser.close();
fs.writeFileSync("/home/claude/tests/results.json", JSON.stringify(results, null, 1));
console.log(`\n${results.filter((r) => r.pass).length}/${results.length} passed`);
