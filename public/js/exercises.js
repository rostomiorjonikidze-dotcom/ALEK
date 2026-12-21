// სავარჯიშოების ძრავა: დეტერმინირებული გენერატორები (პასუხი ყოველთვის გამოთვლილია, არა გამოგონილი)
export function rng(seed) {
  let a = typeof seed === "number" ? seed >>> 0 : hash(String(seed));
  return () => {
    a |= 0; a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
export function hash(s) {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); }
  return h >>> 0;
}
export const ri = (r, a, b) => a + Math.floor(r() * (b - a + 1));
export const pick = (r, arr) => arr[Math.floor(r() * arr.length)];
export function shuffle(r, arr) {
  const a = arr.slice();
  for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(r() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; }
  return a;
}
export function numOptions(r, ans, { spread = 3, min = 0, count = 4 } = {}) {
  const set = new Set([ans]);
  let guard = 0;
  while (set.size < count && guard++ < 50) {
    const d = ri(r, -spread, spread) || 1;
    const v = ans + d;
    if (v >= min) set.add(v);
  }
  return shuffle(r, [...set]).map(String);
}

const FRUITS = ["apple", "star", "ball"];
const OBJ_KA = { apple: "ვაშლი", star: "ვარსკვლავი", ball: "ბურთი" };

// ---------- მათემატიკა ----------
export const GEN = {
  "math.add": (r, { max = 10, min = 0, visual = true } = {}) => {
    const s = ri(r, Math.max(min, 2), max), a = ri(r, 0, s), b = s - a;
    const kind = pick(r, FRUITS);
    return { kind: "choice", prompt: `რამდენია ${a} + ${b}?`, say: `რამდენია ${a} პლიუს ${b}?`,
      visual: visual && s <= 10 ? { type: "apples", a, b, kind } : { type: "expression", a, op: "+", b },
      options: numOptions(r, s, { spread: 3 }), answer: String(s),
      explain: `${a}-ს მივუმატოთ ${b}: ვითვლით ${a}-დან წინ ${b} ნაბიჯით და ვიღებთ ${s}-ს. ${a} + ${b} = ${s}.`,
      hint: { type: "numberline", max: Math.max(10, s), from: a, hop: b, animate: true }, skill: "add" };
  },
  "math.sub": (r, { max = 10 } = {}) => {
    const a = ri(r, 2, max), b = ri(r, 0, a), d = a - b;
    return { kind: "choice", prompt: `რამდენია ${a} − ${b}?`, say: `რამდენია ${a} მინუს ${b}?`,
      visual: { type: "expression", a, op: "−", b }, options: numOptions(r, d, { spread: 3 }), answer: String(d),
      explain: `${a}-დან უკან ვითვლით ${b} ნაბიჯს და ვჩერდებით ${d}-ზე. ${a} − ${b} = ${d}.`,
      hint: { type: "numberline", max: Math.max(10, a), from: a, hop: -b }, skill: "sub" };
  },
  "math.missing": (r, { max = 10 } = {}) => {
    const s = ri(r, 3, max), a = ri(r, 1, s - 1), b = s - a;
    return { kind: "choice", prompt: `რომელი რიცხვი აკლია? ${a} + ☐ = ${s}`, say: `${a} პლიუს რამდენი უდრის ${s}-ს?`,
      visual: { type: "expression", a, op: "+", b: "☐", res: s }, options: numOptions(r, b, { spread: 2 }), answer: String(b),
      explain: `ვითვლით ${a}-დან ${s}-მდე: ${b} ნაბიჯია. ამიტომ ${a} + ${b} = ${s}.`, hint: { type: "numberline", max: Math.max(10, s), from: a, hop: b }, skill: "missing" };
  },
  "math.count": (r, { max = 10 } = {}) => {
    const n = ri(r, 1, max), kind = pick(r, FRUITS);
    return { kind: "choice", prompt: `დათვალე: რამდენი ${OBJ_KA[kind]}ა?`, say: `დათვალე, რამდენი ${OBJ_KA[kind]}ა სურათზე?`,
      visual: { type: "countobj", n, kind }, options: numOptions(r, n, { spread: 2, min: 1 }), answer: String(n),
      explain: `თითოეულს თითით შევეხოთ და ხმამაღლა დავთვალოთ: 1, 2, 3… ბოლო რიცხვი — ${n} — არის პასუხი.`, skill: "count" };
  },
  "math.compare": (r, { max = 20 } = {}) => {
    const a = ri(r, 0, max); let b = ri(r, 0, max); if (r() < .2) b = a;
    const ans = a > b ? ">" : a < b ? "<" : "=";
    return { kind: "choice", prompt: `ჩასვი ნიშანი: ${a} ☐ ${b}`, say: `რომელი ნიშანი ჩავსვათ ${a}-სა და ${b}-ს შორის?`,
      visual: { type: "expression", a, op: "☐", b, res: "" }, options: [">", "<", "="], answer: ans,
      explain: a === b ? `${a} და ${b} ტოლია, ამიტომ ვსვამთ „=“ ნიშანს.` : `${Math.max(a, b)} მეტია ${Math.min(a, b)}-ზე. ნიშნის „ღია პირი“ ყოველთვის დიდი რიცხვისკენაა.`, skill: "compare" };
  },
  "math.neighbors": (r, { max = 20 } = {}) => {
    const n = ri(r, 1, max - 1), which = r() < .5 ? "წინა" : "მომდევნო", ans = which === "წინა" ? n - 1 : n + 1;
    return { kind: "choice", prompt: `რომელია ${n}-ის ${which} რიცხვი?`, say: `რომელია ${n}-ის ${which} რიცხვი?`,
      visual: { type: "numberline", max: Math.max(10, Math.min(20, n + 3)), mark: n, from: null }, options: numOptions(r, ans, { spread: 2 }), answer: String(ans),
      explain: `${which} რიცხვი ${which === "წინა" ? "ერთით ნაკლებია" : "ერთით მეტია"}: ${n} ${which === "წინა" ? "− 1" : "+ 1"} = ${ans}.`, skill: "neighbors" };
  },
  "math.addsub": (r, { max = 100, carry = true } = {}) => {
    if (r() < .5) {
      let a = ri(r, 10, max - 1), b = ri(r, 1, max - a);
      if (!carry && (a % 10) + (b % 10) >= 10) b = Math.max(1, 9 - (a % 10));
      return { kind: "input", prompt: `${a} + ${b} = ?`, say: `${a} პლიუს ${b}`, answer: String(a + b), visual: { type: "expression", a, op: "+", b },
        explain: `ჯერ ერთეულებს ვკრებთ: ${a % 10} + ${b % 10}, მერე ათეულებს. პასუხი: ${a + b}.`, skill: "add2" };
    }
    const a = ri(r, 11, max), b = ri(r, 1, a);
    return { kind: "input", prompt: `${a} − ${b} = ?`, say: `${a} მინუს ${b}`, answer: String(a - b), visual: { type: "expression", a, op: "−", b },
      explain: `შეამოწმე შეკრებით: ${a - b} + ${b} = ${a}. ესე იგი, ${a} − ${b} = ${a - b}.`, skill: "sub2" };
  },
  "math.mul": (r, { maxA = 10, maxB = 10 } = {}) => {
    const a = ri(r, 2, maxA), b = ri(r, 1, maxB);
    return { kind: "choice", prompt: `${a} × ${b} = ?`, say: `${a} გამრავლებული ${b}-ზე`, answer: String(a * b),
      options: numOptions(r, a * b, { spread: Math.max(3, a) }), visual: { type: "expression", a, op: "×", b },
      explain: `${a} × ${b} ნიშნავს ${b}-ს ${a}-ჯერ შეკრებას: ${Array(a).fill(b).join(" + ")} = ${a * b}.`, skill: "mul" };
  },
  "math.div": (r, { max = 10 } = {}) => {
    const b = ri(r, 2, max), q = ri(r, 1, max), a = b * q;
    return { kind: "choice", prompt: `${a} : ${b} = ?`, say: `${a} გაყოფილი ${b}-ზე`, answer: String(q),
      options: numOptions(r, q, { spread: 3, min: 1 }), visual: { type: "expression", a, op: ":", b },
      explain: `რა რიცხვი გავამრავლოთ ${b}-ზე, რომ მივიღოთ ${a}? ${b} × ${q} = ${a}, ამიტომ ${a} : ${b} = ${q}.`, skill: "div" };
  },
  "math.place": (r, { max = 1000 } = {}) => {
    const n = ri(r, 100, max - 1), d = String(n), pos = pick(r, [0, 1, 2]);
    const name = ["ასეულების", "ათეულების", "ერთეულების"][pos];
    return { kind: "choice", prompt: `რიცხვ ${n}-ში რომელი ციფრი დგას ${name} თანრიგში?`, say: `რიცხვ ${n}-ში რომელი ციფრი დგას ${name} თანრიგში?`, answer: d[pos],
      options: shuffle(r, [...new Set([d[0], d[1], d[2], String((+d[pos] + 1) % 10)])]).slice(0, 4).concat().filter((v, i, a) => a.indexOf(v) === i),
      visual: { type: "table", rows: [["ასეული", "ათეული", "ერთეული"], [d[0], d[1], d[2]]] },
      explain: `${n} = ${d[0]} ასეული, ${d[1]} ათეული და ${d[2]} ერთეული.`, skill: "place" };
  },
  "math.big": (r, { max = 10000 } = {}) => {
    const op = pick(r, ["+", "−"]);
    let a = ri(r, 100, max), b = ri(r, 10, max);
    if (op === "−" && b > a) [a, b] = [b, a];
    const ans = op === "+" ? a + b : a - b;
    return { kind: "input", prompt: `${a} ${op} ${b} = ?`, say: `${a} ${op === "+" ? "პლიუს" : "მინუს"} ${b}`, answer: String(ans), visual: { type: "expression", a, op, b },
      explain: `სვეტად დავწეროთ და ერთეულებიდან დავიწყოთ. პასუხი: ${ans}.`, skill: "big" };
  },
  "math.mul2": (r) => {
    const a = ri(r, 12, 99), b = ri(r, 2, 9);
    return { kind: "input", prompt: `${a} × ${b} = ?`, say: `${a} გამრავლებული ${b}-ზე`, answer: String(a * b), visual: { type: "expression", a, op: "×", b },
      explain: `${a} = ${Math.floor(a / 10) * 10} + ${a % 10}. ${Math.floor(a / 10) * 10} × ${b} = ${Math.floor(a / 10) * 10 * b}, ${a % 10} × ${b} = ${(a % 10) * b}. ჯამი: ${a * b}.`, skill: "mul2" };
  },
  "math.fraction": (r) => {
    const den = pick(r, [2, 3, 4, 5, 6, 8]), num = ri(r, 1, den - 1);
    return { kind: "choice", prompt: `წრის რა ნაწილია შეღებილი?`, say: `წრის რა ნაწილია შეღებილი?`, answer: `${num}/${den}`,
      options: shuffle(r, [...new Set([`${num}/${den}`, `${den - num}/${den}`, `${num}/${den + 1}`, `${den}/${num}`])]).filter((x) => !/\/0$/.test(x)),
      visual: { type: "fraction", num, den }, explain: `წრე გაყოფილია ${den} ტოლ ნაწილად (მნიშვნელი) და შეღებილია ${num} (მრიცხველი). ესე იგი ${num}/${den}.`, skill: "fraction" };
  },
  "math.fracadd": (r) => {
    const den = pick(r, [4, 5, 6, 8, 10]), a = ri(r, 1, den - 2), b = ri(r, 1, den - a - 1);
    return { kind: "choice", prompt: `${a}/${den} + ${b}/${den} = ?`, say: `${a} ${den}-ედს პლიუს ${b} ${den}-ედი`, answer: `${a + b}/${den}`,
      options: shuffle(r, [`${a + b}/${den}`, `${a + b}/${den * 2}`, `${a * b}/${den}`, `${a + b + 1}/${den}`].filter((v, i, x) => x.indexOf(v) === i)),
      visual: { type: "fraction", num: a + b, den }, explain: `ერთნაირი მნიშვნელის დროს ვკრებთ მხოლოდ მრიცხველებს: ${a} + ${b} = ${a + b}. მნიშვნელი რჩება ${den}.`, skill: "fracadd" };
  },
  "math.decimal": (r) => {
    const a = ri(r, 1, 99) / 10, b = ri(r, 1, 99) / 10, s = Math.round((a + b) * 10) / 10;
    const f = (x) => String(x).replace(".", ",");
    return { kind: "input", prompt: `${f(a)} + ${f(b)} = ?`, say: `${f(a)} პლიუს ${f(b)}`, answer: f(s), alt: [String(s)], visual: { type: "expression", a: f(a), op: "+", b: f(b) },
      explain: `მძიმე მძიმის ქვეშ დავწეროთ და ვკრებთ ჩვეულებრივ: ${f(s)}.`, skill: "decimal" };
  },
  "math.perimeter": (r) => {
    const a = ri(r, 2, 12), b = ri(r, 2, 12), ask = pick(r, ["P", "S"]);
    const ans = ask === "P" ? 2 * (a + b) : a * b;
    return { kind: "input", prompt: ask === "P" ? `მართკუთხედის გვერდებია ${a} სმ და ${b} სმ. რას უდრის პერიმეტრი (სმ)?` : `მართკუთხედის გვერდებია ${a} სმ და ${b} სმ. რას უდრის ფართობი (კვ. სმ)?`,
      say: ask === "P" ? `იპოვე მართკუთხედის პერიმეტრი, თუ გვერდებია ${a} და ${b} სანტიმეტრი.` : `იპოვე მართკუთხედის ფართობი, თუ გვერდებია ${a} და ${b} სანტიმეტრი.`, answer: String(ans),
      visual: { type: "shapes", list: ["rect"], labels: [`${a} სმ × ${b} სმ`] },
      explain: ask === "P" ? `პერიმეტრი ყველა გვერდის ჯამია: ${a} + ${b} + ${a} + ${b} = ${ans} სმ.` : `ფართობი = სიგრძე × სიგანე = ${a} × ${b} = ${ans} კვ. სმ.`, skill: ask === "P" ? "perimeter" : "area" };
  },
  "math.clock": (r) => {
    const h = ri(r, 1, 12), m = pick(r, [0, 30]);
    const ans = m === 0 ? `${h}:00` : `${h}:30`;
    return { kind: "choice", prompt: "რომელი საათია?", say: "შეხედე საათს. რომელი საათია?", answer: ans, visual: { type: "clock", h, m },
      options: shuffle(r, [...new Set([ans, `${(h % 12) + 1}:${m ? "30" : "00"}`, `${h}:${m ? "00" : "30"}`, `${((h + 10) % 12) + 1}:00`])]),
      explain: `მოკლე ისარი საათს გვიჩვენებს (${h}), გრძელი — წუთებს (${m === 0 ? "12-ზე = 00" : "6-ზე = 30"}).`, skill: "clock" };
  },
  "math.word": (r, { max = 20 } = {}) => {
    const names = ["ნინო", "გიორგი", "ლუკა", "მარიამი", "ანი", "საბა", "ელენე", "დათო"];
    const nm = pick(r, names), a = ri(r, 2, Math.floor(max / 2)), b = ri(r, 1, Math.floor(max / 2));
    const obj = pick(r, [["ვაშლი", "ვაშლს"], ["ფანქარი", "ფანქარს"], ["წიგნი", "წიგნს"], ["ბუშტი", "ბუშტს"]]);
    if (r() < .5) return { kind: "input", prompt: `${nm}ს ჰქონდა ${a} ${obj[0]}. მეგობარმა კიდევ ${b} აჩუქა. რამდენი ${obj[0]} აქვს ახლა?`, say: `${nm}ს ჰქონდა ${a} ${obj[0]}. მეგობარმა კიდევ ${b} აჩუქა. რამდენი აქვს ახლა?`, answer: String(a + b), explain: `„აჩუქა“ ნიშნავს, რომ მეტი გახდა — ვკრებთ: ${a} + ${b} = ${a + b}.`, skill: "word" };
    const big = a + b;
    return { kind: "input", prompt: `${nm}ს ჰქონდა ${big} ${obj[0]}. ${b} გაუნაწილა მეგობრებს. რამდენი დარჩა?`, say: `${nm}ს ჰქონდა ${big} ${obj[0]}. ${b} გაუნაწილა მეგობრებს. რამდენი დარჩა?`, answer: String(a), explain: `„დარჩა“ ნიშნავს, რომ ნაკლები გახდა — ვაკლებთ: ${big} − ${b} = ${a}.`, skill: "word" };
  },
};

// ბანკიდან (წინასწარ დაწერილი შეკითხვები) არჩევა
export function fromBank(r, bank) {
  const it = pick(r, bank);
  const item = { ...it };
  if (item.options) item.options = shuffle(r, item.options);
  item.kind = item.kind || (item.options ? "choice" : "input");
  return item;
}

export function buildItems(spec, seed, count) {
  const r = rng(seed);
  const out = [];
  const seen = new Set();
  let guard = 0;
  while (out.length < count && guard++ < count * 12) {
    const src = Array.isArray(spec) ? pick(r, spec) : spec;
    const it = src.gen ? GEN[src.gen](r, src.params || {}) : src.bank ? fromBank(r, src.bank) : null;
    if (!it) break;
    const key = it.prompt + "|" + it.answer;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(it);
  }
  return out;
}

export function normalizeAnswer(s) {
  return String(s ?? "").trim().toLowerCase().replace(/\s+/g, " ").replace(/[.!?]$/, "").replace("−", "-");
}
export function isCorrect(item, value) {
  const v = normalizeAnswer(value);
  if (v === normalizeAnswer(item.answer)) return true;
  return (item.alt || []).some((a) => normalizeAnswer(a) === v);
}
