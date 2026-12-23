#!/bin/bash
# OBDb-ის რეალური ჩანაწერების სრული შემოწმება (პარალელურად). გამოყენება: run_recordings.sh <jsonl> <report.json>
set -e; cd "$(dirname "$0")"; N=$(nproc); T=$(mktemp -d)
for i in $(seq 0 $((N-1))); do .build/release/alek-lab recordings "$1" --shard $i/$N --report $T/$i.json > $T/$i.log 2>&1 & done; wait
python3 -I python/merge_recordings.py "$2" $T/*.json
