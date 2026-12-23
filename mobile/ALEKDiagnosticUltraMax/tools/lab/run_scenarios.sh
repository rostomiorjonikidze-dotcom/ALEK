#!/bin/bash
# ყველა სცენარი პარალელურად. run_scenarios.sh <შედეგების საქაღალდე> [1/N ნიმუში] [დამატებითი პარამეტრები]
cd "$(dirname "$0")"; O="$1"; mkdir -p "$O"; rm -f "$O"/part*.jsonl "$O"/part*.log; K=${2:-1}; shift 2; N=$(nproc); T=$((N*K))
for i in $(seq 0 $((N-1))); do .build/release/alek-lab scenarios --shard $((i*K))/$T --report "$O/part$i.jsonl" "$@" > "$O/part$i.log" 2>&1 & done; wait
cat "$O"/part*.jsonl | python3 -I python/summary.py "$O/summary.json"
