#!/usr/bin/env bash
set -eo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath "$1")
bin="$out/artifacts"
logs="$out/logs"
if [[ -d /opt/fvp/models ]]; then
    export LD_LIBRARY_PATH="/opt/fvp/python/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    if [[ -f /opt/fvp/scripts/runtime.sh ]]; then source /opt/fvp/scripts/runtime.sh; fi
    exe=$(find /opt/fvp/models -name FVP_Corstone_SSE-320 -executable -print -quit)
    [[ -n $exe ]] || { echo 'FVP executable not found under /opt/fvp/models'; exit 2; }
    export PATH="$(dirname "$exe"):$PATH"
fi
command -v FVP_Corstone_SSE-320 >/dev/null || { echo 'Enable the Linux Corstone-320 FVP first.'; exit 2; }
(cd "$bin" && sha256sum -c SHA256SUMS)
python3 "$lab/scripts/check_artifacts.py" "$out"
FVP_Corstone_SSE-320 --version 2>&1 | tee "$logs/fvp-version.txt"
cd "$logs"
for n in 128 256 512; do
    elf="$bin/mv2-ethos-u85-$n.elf"
    log="u85-$n.log"
    echo "Running mv2-ethos-u85-$n.elf for ethos-u85-$n on Corstone-320 num_macs:$n" | tee "$log"
    FVP_Corstone_SSE-320 -a "$elf" -C "mps4_board.subsystem.ethosu.num_macs=$n" \
        -C mps4_board.visualisation.disable-visualisation=1 -C vis_hdlcd.disable_visualisation=1 \
        -C mps4_board.telnetterminal0.start_telnet=0 -C mps4_board.uart0.out_file=- \
        -C mps4_board.uart0.shutdown_on_eot=1 --timelimit "${FVP_TIMEOUT:-600}" 2>&1 | tee -a "$log"
    grep -q 'Program complete, exiting.' "$log" || { echo "Incomplete inference on $n"; exit 1; }
done
python3 "$lab/scripts/report.py" "$out"
