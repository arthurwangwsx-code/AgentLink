#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -z "$(git status --porcelain --untracked-files=no)" || {
  echo "Tracked source is dirty. Commit reviewed source before issuing an evidence receipt." >&2
  exit 2
}
ispec workspace resources -- run --source-root "$PWD" --access write --checkout-lock on \
  --expected-gib 8 --cpu-slots 2 --memory-gib 4 --task-name flutter-agent-quality-receipts \
  --wait-seconds 90 -- bash -c '
    set -euo pipefail
    umask 077
    src=$(git rev-parse HEAD)
    mkdir -p "$PWD/build/qa"
    run=$(mktemp -d "$PWD/build/qa/run-${src:0:12}.XXXXXX")
    sdk=$(command -v flutter)
    python3.11 -m unittest discover -s tool -p test_qa_gate.py
    "$sdk" analyze >"$run/analyze.log" || { cat "$run/analyze.log"; exit 1; }
    code=0
    "$sdk" test --machine >"$run/flutter.jsonl" 2>"$run/flutter.stderr" || code=$?
    test "$src" = "$(git rev-parse HEAD)" && git diff --quiet && git diff --cached --quiet
    python3.11 tool/quality_receipts.py --evidence-root "$run" --report flutter.jsonl \
      --source "$src" --exit-code "$code" >"$run/receipts.json"
    python3.11 tool/qa_gate.py --receipts "$run/receipts.json" --evidence-root "$run" \
      --source "$src" --scope dev --ai-brief >"$run/gate.json" || {
        cat "$run/gate.json"
        exit 2
      }
    cat "$run/gate.json"
    printf "Evidence: %s\n" "$run"
  '
