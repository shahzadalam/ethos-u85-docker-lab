#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
mode=${1:-reference}
if [[ $mode == reference ]]; then
    sha256sum -c model/SHA256SUMS
    exec python3 scripts/report.py --reference
fi
case "$mode" in
    models|build|all|firmware|fvp) ;;
    *) echo 'Usage: bash lab.sh [reference|models|build|all|firmware RUN_DIRECTORY|fvp RUN_DIRECTORY]'; exit 2 ;;
esac
[[ $(uname -m) == x86_64 ]] || { echo 'Use Linux x86-64 or Ubuntu WSL2 on x86-64.'; exit 2; }
docker info >/dev/null || { echo 'Start Docker and enable WSL integration if applicable.'; exit 2; }
if [[ $mode == all || $mode == fvp ]]; then
    fvp=${FVP_ROOT:-$HOME/executorch/examples/arm/ethos-u-scratch/FVP-corstone320}
    [[ -d $fvp/models ]] || { echo 'Set FVP_ROOT to an installed Corstone-320 directory containing models/.'; exit 2; }
    fvp=$(realpath "$fvp")
fi
if [[ $mode == firmware ]]; then
    # Reuse only validated model data. Preserve the previous attempt and all its logs.
    prev=$(realpath "${2:?Pass a run folder with completed model compilation}")
    cmp reference/pte-manifest.json "$prev/artifacts/manifest.json"
    python3 scripts/check_artifacts.py "$prev" --pte-only
    test -s "$prev/reports/summary.csv" || { echo 'Missing MLIA summary'; exit 2; }
    mkdir -p runs
    out=$(mktemp -d "$root/runs/run-XXXXXXXX")
    mkdir "$out/artifacts" "$out/logs"
    cp "$prev/artifacts/"{manifest.json,mv2-ethos-u85-{128,256,512}.pte} "$out/artifacts/"
    cp -r "$prev/reports" "$out/"
    printf '%s\n' "$prev" > "$out/model-run.txt"
elif [[ $mode == fvp ]]; then
    out=$(realpath "${2:?Pass the folder from bash lab.sh build}")
    [[ -s $out/artifacts/SHA256SUMS && ! -e $out/index.html ]] || { echo 'Use a completed build without an existing live report.'; exit 2; }
else
    mkdir -p runs
    out=$(mktemp -d "$root/runs/run-XXXXXXXX")
fi
echo "Run folder: $out"
export_firmware() {
    # Only load the small analysis and simulator images into Docker Desktop.
    local dest="$out/export"
    docker buildx build --progress=plain --platform linux/amd64 \
        --build-arg LAB_UID="$(id -u)" --build-arg LAB_GID="$(id -g)" \
        --build-context "labmodels=$out/artifacts" --target firmware-files \
        --output "type=local,dest=$dest" . 2>&1 | tee "$out/docker-firmware.log"
    mv "$dest"/artifacts/mv2-ethos-u85-{128,256,512}.elf "$out/artifacts/"
    mv "$dest"/logs/* "$out/logs/"
    (cd "$out/artifacts" && sha256sum -c "$dest/artifacts/SHA256SUMS")
    python3 scripts/check_artifacts.py "$out"
    mv "$dest/artifacts/SHA256SUMS" "$out/artifacts/"
    rmdir "$dest/artifacts" "$dest/logs" "$dest"
    echo "Firmware verified in $out/artifacts"
    printf 'To run the simulator, use bash lab.sh fvp %q\n' "$out"
}
stage() {
    local name=$1
    shift
    local tag="ethos-u85-lab:$name"
    docker build --progress=plain --platform linux/amd64 --build-arg LAB_UID="$(id -u)" \
        --build-arg LAB_GID="$(id -g)" --target "$name" -t "$tag" . 2>&1 | tee "$out/docker-$name.log"
    echo "Checking $tag image"
    docker image inspect "$tag" --format '{{.Id}}' > "$out/image-$name.txt"
    echo "Launching $name container"
    docker run --rm --platform linux/amd64 -v "$out:/out" "$@" "$tag" 2>&1 | tee "$out/stage-$name.log" || {
        local rc=$?
        echo "$name stage failed (exit $rc). See $out/stage-$name.log" >&2
        return "$rc"
    }
}
if [[ $mode != fvp && $mode != firmware ]]; then
    stage analyze
    if [[ $mode == models ]]; then exit 0; fi
fi
if [[ $mode != fvp ]]; then
    export_firmware
    if [[ $mode != all ]]; then exit 0; fi
fi
stage simulator --network none -e FVP_ROOT=/opt/fvp -v "$fvp:/opt/fvp:ro" -e FVP_TIMEOUT="${FVP_TIMEOUT:-600}"
if [[ ! -s "$out/index.html" || ! -s "$out/comparison.csv" ]]; then
    echo "Simulator exited without a report. Check $out/stage-simulator.log" >&2
    exit 1
fi
echo "Open $out/index.html"
