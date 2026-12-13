#!/usr/bin/env bash
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath -m "${1:?Specify an empty output folder}")
mkdir -p "$out"/{reports,logs}
cd "$lab"
sha256sum -c model/SHA256SUMS
model="$lab/model/output_tag1_TOSA-1.0+INT+int16.tosa"
cd "$out"
for n in 128 256 512; do
    for kind in compatibility performance; do
        echo "MLIA | $n MACs | $kind"
        mlia check "$model" --target-profile "$lab/profiles/u85-$n-mid.toml" \
          --backend vela "--$kind" --json --output-dir "$out/check-$n-$kind" \
          > "reports/$n-$kind.json" 2> "logs/check-$n-$kind.log" ||
          { cat "logs/check-$n-$kind.log" >&2; exit 1; }
    done
done
python3 "$lab/scripts/metrics.py" "$out"
