// არასავალდებულო AI პასუხები: Google Gemini-ის უფასო გეგმა (GEMINI_API_KEY Vercel-ის გარემოს ცვლადში).
// გასაღები არასდროს იგზავნება ბრაუზერში. თუ გასაღები არ არის — 501 და საიტი იყენებს ადგილობრივ პასუხებს.
const hits = new Map();
export default async function handler(req, res) {
  const key = process.env.GEMINI_API_KEY;
  if (req.method === "GET") return res.status(200).json({ configured: !!key });
  if (req.method !== "POST") return res.status(405).end();
  if (!key) return res.status(501).json({ error: "not_configured" });
  const ip = (req.headers["x-forwarded-for"] || "").split(",")[0] || "x";
  const now = Date.now(), arr = (hits.get(ip) || []).filter((t) => now - t < 60000);
  if (arr.length >= 10) return res.status(429).json({ error: "rate_limited" });
  arr.push(now); hits.set(ip, arr);
  const { question = "", lesson = "", grade = 1, tutor = "მასწავლებელი", context = "" } = req.body || {};
  const q = String(question).slice(0, 500);
  if (!q.trim()) return res.status(400).json({ error: "empty" });
  const prompt = `შენ ხარ ${tutor}, თბილი ვირტუალური მასწავლებელი ${Number(grade) || 1} კლასის ბავშვისთვის. უპასუხე მხოლოდ ქართულად, მოკლედ (მაქს. 3 წინადადება), ბავშვისთვის გასაგებად და ზუსტად. თუ კითხვა სასწავლო თემას არ ეხება ან ბავშვისთვის შეუფერებელია, თავაზიანად დააბრუნე გაკვეთილზე. არ ითხოვო პირადი ინფორმაცია.\nგაკვეთილი: ${String(lesson).slice(0, 160)}\nკონტექსტი:\n${String(context).slice(0, 2500)}\nბავშვის კითხვა: ${q}`;
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${encodeURIComponent(key)}`, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }], generationConfig: { maxOutputTokens: 220, temperature: 0.4 }, safetySettings: [{ category: "HARM_CATEGORY_HARASSMENT", threshold: "BLOCK_LOW_AND_ABOVE" }, { category: "HARM_CATEGORY_SEXUALLY_EXPLICIT", threshold: "BLOCK_LOW_AND_ABOVE" }, { category: "HARM_CATEGORY_DANGEROUS_CONTENT", threshold: "BLOCK_LOW_AND_ABOVE" }, { category: "HARM_CATEGORY_HATE_SPEECH", threshold: "BLOCK_LOW_AND_ABOVE" }] }),
    });
    if (!r.ok) return res.status(502).json({ error: "upstream" });
    const j = await r.json();
    const answer = j?.candidates?.[0]?.content?.parts?.map((p) => p.text).join("").trim();
    return res.status(200).json({ answer: answer || null });
  } catch (e) { return res.status(502).json({ error: "upstream" }); }
}
