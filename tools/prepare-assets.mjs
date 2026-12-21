// Build step: Companion Space-ის Apache-2.0 პერსონაჟების ასლი (მხოლოდ დაშვებული ფაილები) + ზომის ოპტიმიზაცია
import fs from "fs"; import path from "path"; import sharp from "sharp";
const SRC = process.argv[2], DST = process.argv[3];
const RIG = new Set(["luzhixing", "jimingge", "yuwanci", "xuechuan"]);
for (const d of fs.readdirSync(SRC)) {
  if (!d.startsWith("tutor-")) continue;
  const id = d.slice(6), s = path.join(SRC, d), o = path.join(DST, id);
  fs.mkdirSync(path.join(o, "stills"), { recursive: true });
  const anchor = path.join(s, "anchor.webp");
  await sharp(anchor).resize(720, 1280).webp({ quality: 80 }).toFile(path.join(o, "anchor.webp"));
  await sharp(anchor).resize(180, 320).extract({ left: 0, top: 20, width: 180, height: 180 }).webp({ quality: 80 }).toFile(path.join(o, "thumb.webp"));
  for (const f of fs.readdirSync(path.join(s, "stills"))) await sharp(path.join(s, "stills", f)).resize(540, 960).webp({ quality: 78 }).toFile(path.join(o, "stills", f));
  if (RIG.has(id)) {
    fs.mkdirSync(path.join(o, "rig25d", "front"), { recursive: true });
    fs.copyFileSync(path.join(s, "rig25d", "puppet.json"), path.join(o, "rig25d", "puppet.json"));
    for (const f of fs.readdirSync(path.join(s, "rig25d", "front"))) fs.copyFileSync(path.join(s, "rig25d", "front", f), path.join(o, "rig25d", "front", f));
  }
}
console.log("assets ok:", fs.readdirSync(DST).length, "tutors");
