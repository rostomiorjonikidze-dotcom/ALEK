// node render.cjs <svg> <png> <ზომა> [alpha] ... — Chromium-ით
const { chromium } = require('playwright'); const fs = require('fs');
(async () => { const b = await chromium.launch(); const jobs = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  for (const j of jobs) { const p = await b.newPage({ viewport: { width: j.w, height: j.h || j.w }, deviceScaleFactor: 1 });
    const s = j.html || fs.readFileSync(j.svg, 'utf8').replace('<svg ', '<svg style="display:block;width:100vw;height:100vh" ');
    await p.setContent('<body style="margin:0;background:transparent">' + s); await p.screenshot({ path: j.png, omitBackground: !!j.alpha }); await p.close(); }
  await b.close(); })();
