"""Read one completed inference per MAC. Preserve archive and live counters separately."""
import csv
import json
import math
from pathlib import Path
import re
import sys

LAB = Path(__file__).resolve().parents[1]
TARGETS = (128, 256, 512)
EVENTS = dict(sr="SRAM_RD_DATA_BEAT_RECEIVED", sw="SRAM_WR_DATA_BEAT_WRITTEN",
              er="EXT_RD_DATA_BEAT_RECEIVED", ew="EXT_WR_DATA_BEAT_WRITTEN", idle="NPU_IDLE")


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def parse(s, mac, size):
    def one(pattern):
        values = re.findall(pattern, s)
        require(len(values) == 1, f"{mac} missing or duplicated {pattern}")
        return values[0]

    def count(pattern):
        return int(one(pattern + r"\s*(\d+)"))

    require(s.count("Program complete, exiting.") == 1 and
            not re.search(r"Found ERROR|Error: \(E\d+\)|uncaught exception|fatal error", s, re.I),
            f"{mac} incomplete or failed")
    require(count(r"num_macs\s*[:=]") == mac and
            set(re.findall(r"ethos-u85-(\d+)", s)) == {str(mac)}, "Target mismatch")
    require(count("Starting running") == count("NPU delegations:") == 1, "Expected one inference and delegation")
    require(count("model_pte_loaded_size:") == size, "PTE size mismatch")
    pmu = dict(calls=1, cycles=count(r"ethosu_pmu_cycle_cntr\s*:"), source="Live")
    require(pmu["cycles"] > 0, "No NPU activity")
    names = [k.strip() for k in one(r"Ethos-U PMU Events:\s*\[([^\]]+)\]").split(",")]
    for k, event in EVENTS.items():
        name = "ETHOSU_PMU_" + event
        require(names.count(name) == 1, f"Missing or duplicate event {name}")
        pmu[k] = count(fr"ethosu_pmu_cntr{names.index(name)}\s*:")
    values = re.findall(r"Output\[0\]\[(\d+)\]: \(float\) (\S+)", s)
    require([int(i) for i,v in values] == list(range(1000)), "Invalid output indices")
    scores = [float(v) for i,v in values]
    require(all(map(math.isfinite, scores)), "Non-finite output")
    return pmu, scores, count("Inference runtime:"), count("method_allocator_used:")


def rows(file):
    with file.open(newline="") as f:
        return list(csv.DictReader(f))


def evaluate(run, recorded=False):
    refs = json.loads((LAB / "reference/pte-manifest.json").read_text())
    summary = rows(run / "reports/summary.csv")
    require(summary == rows(LAB / "reference/reports/summary.csv"), "MLIA summary changed")
    require(len(summary) == 3 and [int(r["mac"]) for r in summary] == list(TARGETS), "Bad targets")
    if not recorded:
        require(json.loads((run / "artifacts/manifest.json").read_text()) == refs, "PTE data changed")
    results, counters = [], {}
    for ref, row in zip(refs, summary):
        mac = ref["target"]
        data = (run / f"logs/u85-{mac}.log").read_text()
        size = ref["pte_bytes"]
        p, scores, timer, method = parse(data, mac, size)
        if recorded:
            p["source"] = "WSL"
        counters[mac] = p
        cycles = int(float(row["cycles_total"]))
        if mac == 128:
            first, base = scores, cycles
        delta = max(abs(a-b) for a,b in zip(first,scores))
        require(delta == 0, f"{mac} vs 128 max absolute score difference {delta}")
        results.append(dict(MACs=mac, MLIA_total_cycles=cycles, MLIA_estimated_ms=cycles/1e6,
            MLIA_relative_speedup=round(base/cycles,4), FVP_PMU_cycles=p["cycles"],
            FVP_relative_cycle_ratio=round(counters[128]["cycles"]/p["cycles"],4),
            delegations=1, SRAM_read_beats=p["sr"], SRAM_write_beats=p["sw"],
            external_read_beats=p["er"], external_write_beats=p["ew"], idle=p["idle"],
            simulated_CPU_timer=timer, pte_bytes=size, method_bytes=method, scores=len(scores),
            max_abs_diff_vs_128=delta))
        print(f"{mac:3} MACs   MLIA {cycles/1e6:.3f} ms   FVP {p['cycles']:,} PMU cycles")
    print("All 1,000 printed scores match. Accuracy requires labelled inputs.")
    return results, counters


def main():
    archived = sys.argv[1:] == ["--reference"]
    run = LAB / "reference" if archived else Path(sys.argv[1]).resolve()
    results, counters = evaluate(run, archived)
    html = (LAB / "reference/index.html").read_text()
    if archived:
        require(rows(run / "comparison.csv") == [{k:str(v) for k,v in row.items()} for row in results],
                "Archived comparison is stale")
        require(json.loads(re.search(r"const archive=(.*?);",html)[1]) ==
                {str(k):v for k,v in counters.items()}, "Archived HTML counters disagree")
        return
    require(run != LAB / "reference", "Reference cannot be overwritten")
    with (run / "comparison.csv").open("w",newline="") as f:
        w = csv.DictWriter(f,fieldnames=results[0])
        w.writeheader()
        w.writerows(results)
    tag = '<script id="saved" type="application/json">'
    require(tag+"{}" in html, "Missing report marker")
    html = html.replace(tag+"{}",tag+json.dumps(counters)).replace(
        "2026-12-13 &nbsp;", "Local run &nbsp;").replace(
        "Imported counters.", "Local or imported counters.").replace(
        "Output agreement needs a new check after importing logs.",
        "The local run passed the 1,000-score check. Recheck outputs after replacing logs.")
    (run / "index.html").write_text(html)


if __name__ == "__main__":
    main()
