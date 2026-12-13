"""Recompile MobileNetV2. Fail if the independent Vela path differs from MLIA."""
from pathlib import Path
from importlib.metadata import version
import hashlib
import json
import shlex
import subprocess
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
ET = ROOT / "vendor/executorch"
sys.path.insert(0, str(ET))
from arm_vela import vela_compile


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def normalize(plan):
    for v in plan["execution_plan"][0]["values"]:
        if v["val_type"] == "Double":
            v["val"]["double_val"] = float(np.float32(v["val"]["double_val"]))


def compile_model(run):
    subprocess.run(["sha256sum", "-c", "model/SHA256SUMS"], cwd=ROOT, check=True)
    check(version("ethos-u-vela") == "4.4.1", "Vela version changed")
    graph, = (ROOT / "model").glob("*.tosa")
    out = run / "artifacts"
    out.mkdir(exist_ok=True)
    manifest = []
    for mac in (128, 256, 512):
        target = f"ethos-u85-{mac}"
        obj = json.loads((ROOT / "model/plan.json").read_text())
        normalize(obj)
        delegate, = obj["execution_plan"][0]["delegates"]
        check(delegate["id"] == "EthosUBackend", "Incorrect delegate")
        for spec in delegate["compile_specs"]:
            value = bytes(spec["value"]).replace(b"ethos-u85-128", target.encode())
            spec["value"] = list(value)
            if spec["key"] == "compile_flags":
                args = shlex.split(value.decode())
        raw = run / f"vela-{mac}"
        raw.mkdir(exist_ok=True)
        subprocess.run(["vela", *args,
                        f"--output-dir={raw}", str(graph)], check=True)
        a, = raw.glob("*.npz")
        b, = (run / f"check-{mac}-performance").rglob("*.npz")
        with np.load(a, allow_pickle=False) as v, np.load(b, allow_pickle=False) as m:
            check(set(v) == set(m) and all(v[k].dtype == m[k].dtype and
                  v[k].shape == m[k].shape and v[k].tobytes() == m[k].tobytes()
                  for k in m), f"Vela disagrees with MLIA at {mac}")
            cmd, weights = m["cmd_data"].tobytes(), m["weight_data"].tobytes()
            scratch = int(m["scratch_fast_size"].item())
            check(scratch <= 384 * 1024, "Fast scratch exceeds 384 KiB")
        stream = vela_compile(graph.read_bytes(), args.copy())
        check(stream[64:64+len(cmd)] == cmd and weights in stream, "Invalid stream")
        obj["backend_delegate_data"][0]["data"] = list(stream)
        stem = f"mv2-{target}"
        src = raw / f"{stem}.json"
        src.write_text(json.dumps(obj, separators=(",", ":")))
        schema = ET / "program.fbs"
        subprocess.run(["flatc", "--binary", "-o", out, schema, src], check=True)
        pte = out / f"{stem}.pte"
        data = pte.read_bytes()
        check(data[4:8] == b"ET12" and data.count(stream) == 1 and
              data.index(stream) % 16 == 0, "Invalid ET12 payload")
        subprocess.run(["flatc", "--json", "--strict-json", "-o", raw,
                        schema, "--", pte], check=True)
        decoded = json.loads(src.read_text())
        normalize(decoded)
        check(decoded == obj, "PTE round trip failed")
        src.unlink()
        row = dict(target=mac, fast_scratch_bytes=scratch, pte_bytes=len(data),
                   pte_sha256=hashlib.sha256(data).hexdigest(),
                   delegate_sha256=hashlib.sha256(stream).hexdigest())
        print(row, flush=True)
        manifest.append(row)
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    compile_model(Path(sys.argv[1]).resolve())
