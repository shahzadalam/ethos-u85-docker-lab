#!/usr/bin/env bash
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath -m "$1")
mkdir -p "$out/logs"
PATH="/opt/lab/ml/bin:$PATH" bash "$lab/scripts/analyze.sh" "$out"
PATH="/opt/lab/compiler/bin:$PATH" python3 "$lab/scripts/compile.py" "$out" 2>&1 | tee "$out/logs/compile.log"
cmp "$lab/reference/pte-manifest.json" "$out/artifacts/manifest.json"
echo 'All three compiled PTEs match the sanitized reference.'
