"""Verify the published Docker run without Docker, network access or the FVP."""
import hashlib
import json
import re

from report import LAB, TARGETS, parse, require, rows


def verify():
    reference = LAB / "reference"
    raw = (reference / "logs/docker-fvp-v3.log").read_bytes()
    html = (LAB / "result.html").read_text(encoding="utf-8")

    def embedded(key):
        blocks = re.findall(fr'<script id="{key}" type="application/json">(.*?)</script>', html, re.S)
        require(len(blocks) == 1, f"Expected a single {key} block in result.html")
        return json.loads(blocks[0])

    digest = hashlib.sha256(raw).hexdigest()
    require(f'id="ev-hash">{digest}</code>' in html, "Published log SHA-256 mismatch")
    log = raw.decode("utf-8")
    require(embedded("ev-data") == log, "Embedded transcript differs from the published log")
    print(f"Docker log matches result.html (SHA-256 {digest})")
    runs = re.split(r"(?m)(?=^Running mv2-ethos-u85-)", log)[1:]
    saved = embedded("saved")
    records = [r for r in embedded("records") if r["engine"] == "mlia"]
    summary = rows(reference / "reports/summary.csv")
    manifest = json.loads((reference / "pte-manifest.json").read_text())
    for group in (runs, saved, records, manifest, summary):
        require(len(group) == len(TARGETS), "Expected three configurations")
    baseline = None
    for mac, run, ref, row, record in zip(TARGETS, runs, manifest, summary, records):
        require(mac == ref["target"] == record["mac"] == int(row["mac"]), "Target mismatch")
        pmu, scores, _, _ = parse(run, mac, ref["pte_bytes"])
        native = (reference / f"logs/u85-{mac}.log").read_text()
        counters, expected, _, _ = parse(native, mac, ref["pte_bytes"])
        require(pmu == counters == saved[str(mac)], f"{mac} PMU mismatch")
        if baseline is None:
            baseline = scores
        require(scores == expected == baseline, f"{mac} output mismatch")
        require(record["vela"] == row["vela"] == "4.4.1" and
                record["clock_hz"] == int(row["clock_hz"]) == 10**9 and
                record["cycles_total"] == float(row["cycles_total"]), f"{mac} MLIA mismatch")
        ms = record["cycles_total"] / record["clock_hz"] * 1000
        line = f"{mac} MACs   MLIA {ms:.3f} ms   FVP {pmu['cycles']:,} PMU cycles"
        require(log.splitlines().count(line) == 1, f"{mac} summary mismatch")
        print(line)
    print("Verified all three runs against native WSL counters and 1,000 scores each.")


if __name__ == "__main__":
    verify()
