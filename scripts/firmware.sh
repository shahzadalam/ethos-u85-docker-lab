#!/usr/bin/env bash
set -eo pipefail
out=$(realpath "$1")
cmp /lab/reference/pte-manifest.json "$out/artifacts/manifest.json"
source /opt/lab/et-env/bin/activate
cd "$EXECUTORCH_ROOT"
source examples/arm/ethos-u-scratch/setup_path.sh
git rev-parse HEAD > "$out/logs/executorch-revision.txt"
arm-none-eabi-gcc --version > "$out/logs/toolchain.txt"
python -m pip list --format=freeze > "$out/logs/firmware-packages.txt"
for n in 128 256 512; do
    stem="mv2-ethos-u85-$n"
    pte="$out/artifacts/$stem.pte"
    log="$out/logs/build-$n.log"
    bash backends/arm/scripts/build_executor_runner.sh --et_build_root="$PWD/arm_test" \
        --pte="$pte" --target="ethos-u85-$n" --build_type=Release \
        --system_config=Ethos_U85_SYS_DRAM_Mid --memory_mode=Dedicated_Sram_384KB \
        --output="$out/build/$n" 2>&1 | tee "$log"
    if grep -Ei 'fatal:|patch failed|Patch failed at|error: could not apply' "$log"; then
        echo "Review $log for Git patch errors." >&2
        exit 1
    fi
    cp "$out/build/$n/arm_executor_runner" "$out/artifacts/$stem.elf"
done
cd "$out/artifacts"
sha256sum *.elf *.pte > SHA256SUMS
python3 /lab/scripts/check_artifacts.py "$out"
