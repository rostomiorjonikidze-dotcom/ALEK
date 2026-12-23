#!/bin/bash
# საბოლოო არქივი git-ში შენახული ფაილებიდან (აწყობის ნარჩენების გარეშე). make_zip.sh <ALEK_DIAGNOSTIC_ULTRA_MAX_FINAL.zip>
set -e; cd "$(dirname "$0")/.."; [ -z "$(git status --porcelain .)" ] || { echo "ჯერ შეინახე ცვლილებები (git commit)"; exit 1; }
OUT=$(realpath -m "$1"); T=$(git rev-parse --show-prefix); cd "$(git rev-parse --show-toplevel)"
git archive --format=zip -9 --prefix=ALEK_DIAGNOSTIC_ULTRA_MAX/ -o "$OUT" "HEAD:${T%/}"; ls -la "$OUT"
