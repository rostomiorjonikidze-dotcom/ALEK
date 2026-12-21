// მასწავლებლის პასუხების ძრავა. ჯერ ადგილობრივად (უფასოდ) ვეძებთ პასუხს გაკვეთილის ცოდნაში.
// თუ ადმინისტრატორმა ჩართო AI (სერვერზე უფასო გასაღებით), ვკითხულობთ /api/ask-ს. სხვა შემთხვევაში — გულწრფელი პასუხი.
const norm = (s) => String(s || "").toLowerCase().replace(/[.,!?;:„“"()«»—-]/g, " ").replace(/\s+/g, " ").trim();

const INTENTS = [
  { id: "repeat", k: ["გაიმეორე", "ვერ გავიგე", "ვერ გავიგ", "კიდევ ერთხელ", "თავიდან", "ისევ თქვი", "არ მესმის", "ვერ მივხვდი", "რთულია", "ნელა", "უფრო მარტივად", "ვერ ვხვდები", "არ ვიცი"] },
  { id: "example", k: ["მაგალით", "მაჩვენე", "კიდევ ერთი", "სხვა მაგალით"] },
  { id: "why", k: ["რატომ", "რისთვის", "რა საჭიროა"] },
  { id: "answer", k: ["პასუხი მითხარი", "რა არის პასუხი", "მითხარი პასუხი"] },
  { id: "hello", k: ["გამარჯობა", "სალამი", "გაუმარჯოს"] },
  { id: "thanks", k: ["მადლობა", "გმადლობ"] },
  { id: "who", k: ["ვინ ხარ", "რა გქვია", "შენ ვინ"] },
  { id: "next", k: ["შემდეგი", "გავაგრძელოთ", "წინ წავიდეთ", "ვიცი უკვე"] },
];

export function detectIntent(text) {
  const t = norm(text);
  for (const it of INTENTS) if (it.k.some((k) => t.includes(norm(k)))) return it.id;
  return null;
}

function score(t, keys) {
  let s = 0;
  for (const k of keys) { const nk = norm(k); if (nk && t.includes(nk)) s += nk.length; }
  return s;
}

export function localAnswer(text, { lesson, glossary = [] }) {
  const t = norm(text);
  let best = null, bs = 0;
  for (const qa of [...(lesson?.qa || []), ...glossary]) {
    const s = score(t, qa.k);
    if (s > bs) { bs = s; best = qa; }
  }
  return bs >= 2 ? best.a : null;
}

export async function remoteAnswer(text, { lesson, grade, tutor }) {
  try {
    const res = await fetch("/api/ask", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ question: text.slice(0, 500), lesson: lesson?.title, grade, tutor: tutor?.name, context: (lesson?.slides || []).map((s) => s.title + ": " + s.body).join("\n").slice(0, 2500) }),
    });
    if (!res.ok) return null;
    const j = await res.json();
    return j.answer || null;
  } catch (e) { return null; }
}
