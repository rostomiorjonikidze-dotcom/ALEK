#!/usr/bin/env bash
# MIMO AI SCHOOL — Vercel build: კოდის ამოშლა, ბიბლიოთეკები npm-იდან, Apache-2.0 პერსონაჟები Companion Space-იდან
set -euo pipefail
if ls src.part* >/dev/null 2>&1; then cat src.part* > src.tgz && tar xzf src.tgz && rm -f src.tgz src.part*; fi
mkdir -p .deps && cd .deps && echo "{\"name\":\"deps\",\"private\":true}" > package.json
npm i --no-audit --no-fund --silent @mintplex-labs/piper-tts-web@1.0.5 @supabase/supabase-js@2.121.0 pdfjs-dist@4.10.38 mammoth@1.8.0 jszip@3.10.1 @fontsource/noto-sans-georgian@5.3.2 @fontsource/noto-serif-georgian@5.3.2 sharp@0.35.6
cd ..
V=public/vendor; mkdir -p $V/piper $V/pdfjs $V/fonts
N=.deps/node_modules
cp $N/@mintplex-labs/piper-tts-web/dist/*.js $V/piper/
# ONNX: ერთი ნაკადი (worker-ები COEP/CSP-ით იბლოკება) — სტაბილურია ყველა ბრაუზერში
sed -i 's/ort.env.wasm.numThreads = navigator.hardwareConcurrency;/ort.env.wasm.numThreads = 1;/' $V/piper/piper-tts-web.js
grep -q "numThreads = 1" $V/piper/piper-tts-web.js
cp $N/@supabase/supabase-js/dist/umd/supabase.js $V/supabase.js
cp $N/pdfjs-dist/build/pdf.min.mjs $N/pdfjs-dist/build/pdf.worker.min.mjs $V/pdfjs/
cp $N/mammoth/mammoth.browser.min.js $N/jszip/dist/jszip.min.js $V/
for w in 400 500 700; do cp $N/@fontsource/noto-sans-georgian/files/noto-sans-georgian-georgian-$w-normal.woff2 $V/fonts/sans-ka-$w.woff2; cp $N/@fontsource/noto-sans-georgian/files/noto-sans-georgian-latin-$w-normal.woff2 $V/fonts/sans-latin-$w.woff2; done
for w in 500 700; do cp $N/@fontsource/noto-serif-georgian/files/noto-serif-georgian-georgian-$w-normal.woff2 $V/fonts/serif-ka-$w.woff2; done
cp $N/@fontsource/noto-sans-georgian/LICENSE $V/fonts/OFL.txt
# Companion Space (Apache-2.0), დაფიქსირებული commit
SHA=71065596cdfca4eaf9f1d6aff29650281f0eee30
mkdir -p .cs && cd .cs && git init -q && git remote add origin https://github.com/Johnson-Durui/Companion-Space.git
git sparse-checkout init --no-cone && printf '/assets/avatars/packs/*/anchor.webp\n/assets/avatars/packs/*/stills/\n/assets/avatars/packs/tutor-luzhixing/rig25d/\n/assets/avatars/packs/tutor-jimingge/rig25d/\n/assets/avatars/packs/tutor-yuwanci/rig25d/\n/assets/avatars/packs/tutor-xuechuan/rig25d/\n/LICENSE\n/NOTICE\n/assets/avatars/LICENSES.md\n' > .git/info/sparse-checkout
git fetch -q --depth 1 --filter=blob:none origin $SHA && git checkout -q FETCH_HEAD
cd ..
mkdir -p public/assets/tutors public/licenses
cp .cs/LICENSE public/licenses/Companion-Space-LICENSE.txt; cp .cs/NOTICE public/licenses/Companion-Space-NOTICE.txt; cp .cs/assets/avatars/LICENSES.md public/licenses/avatars-LICENSES.md
cp tools/prepare-assets.mjs .deps/ && (cd .deps && node prepare-assets.mjs ../.cs/assets/avatars/packs ../public/assets/tutors)
echo "build ok"; du -sh public
