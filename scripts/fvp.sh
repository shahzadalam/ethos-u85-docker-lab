#!/usr/bin/env bash
set -euo pipefail
phase="startup"
trap 'status=$?; if ((status != 0)); then echo "FVP failed during $phase (exit $status)" >&2; fi' EXIT
echo "Starting Corstone-320 simulator checks"
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath "$1")
bin="$out/artifacts"
logs="$out/logs"
phase="firmware checks"
mkdir -p "$logs"
(cd "$bin" && sha256sum -c SHA256SUMS)
python3 "$lab/scripts/check_artifacts.py" "$out"

phase="simulator discovery"
# Follow the pinned ExecuTorch setup_path.sh. A sourced vendor setup script
# can exit the calling shell before any simulator command runs.
if [[ -n ${FVP_ROOT:-} ]]; then
    root=$(realpath "$FVP_ROOT")
    echo "Looking for the simulator under $root/models"
    exe="$root/models/Linux64_GCC-9.3/FVP_Corstone_SSE-320"
    if [[ ! -x "$exe" ]]; then
        exe=$(find "$root/models" -name FVP_Corstone_SSE-320 -executable -print -quit)
    fi
    [[ -n "$exe" && -f "$exe" ]] || { echo "No executable FVP_Corstone_SSE-320 in $root/models" >&2; exit 2; }
    export PATH="$(dirname "$exe"):$PATH"
    export LD_LIBRARY_PATH="$root/python/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
else
    exe=$(command -v FVP_Corstone_SSE-320) || { echo 'Set FVP_ROOT or enable the FVP on PATH.' >&2; exit 2; }
fi
echo "Simulator executable: $exe"
phase="shared library checks"
# Resolve the installed Linux binary with the same paths as the actual run.
# Some releases use a wrapper script, for which ldd cannot enumerate libraries.
if command -v ldd >/dev/null; then
    deps="$logs/fvp-libraries.txt"
    LC_ALL=C ldd "$exe" >"$deps" 2>&1 || true
    if grep -Fq '=> not found' "$deps"; then
        echo "Missing FVP shared libraries (see logs/fvp-libraries.txt):" >&2
        grep -F '=> not found' "$deps" >&2
        exit 127
    fi
fi
phase="version check"
if ! "$exe" --version 2>&1 | tee "$logs/fvp-version.txt"; then
    echo 'Version check failed. Trying the actual inference command.' >&2
fi
cd "$logs"
for n in 128 256 512; do
    phase="inference on $n MACs"
    elf="$bin/mv2-ethos-u85-$n.elf"
    log="u85-$n.log"
    echo "Running mv2-ethos-u85-$n.elf for ethos-u85-$n on Corstone-320 num_macs:$n" | tee "$log"
    "$exe" -a "$elf" -C "mps4_board.subsystem.ethosu.num_macs=$n" \
        -C mps4_board.visualisation.disable-visualisation=1 -C vis_hdlcd.disable_visualisation=1 \
        -C mps4_board.telnetterminal0.start_telnet=0 -C mps4_board.uart0.out_file=- \
        -C mps4_board.uart0.shutdown_on_eot=1 --timelimit "${FVP_TIMEOUT:-600}" 2>&1 | tee -a "$log"
    grep -q 'Program complete, exiting.' "$log" || { echo "Incomplete inference on $n"; exit 1; }
done
phase="report generation"
python3 "$lab/scripts/report.py" "$out"
