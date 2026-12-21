# MIMO AI SCHOOL

ქართული ვირტუალური სკოლა I–V კლასებისთვის, დაფუძნებული [Companion Space](https://github.com/Johnson-Durui/Companion-Space)-ის დიზაინსა და Apache-2.0 პერსონაჟებზე.

## გაშვება
- Vercel: Build Command `bash build.sh`, Output Directory `public`, Install Command — ცარიელი.
- build.sh ჩამოტვირთავს ბიბლიოთეკებს npm-იდან და Companion Space-ის Apache-2.0 პერსონაჟებს (დაფიქსირებული commit).
- ლოკალურად: `bash build.sh && npx serve public` (ან ნებისმიერი სტატიკური სერვერი).

## გარემოს ცვლადები (არასავალდებულო)
- `GEMINI_API_KEY` — Google Gemini-ის **უფასო** გეგმის გასაღები AI პასუხებისთვის (api/ask.js). გარეშეც მუშაობს ადგილობრივი პასუხებით.

## მონაცემთა ბაზა
Supabase (ALEK პროექტი, `mimo_*` ცხრილები, RLS). სქემა: `supabase/schema.sql`.
