from pathlib import Path
import hashlib
import json
import sys
root = Path(__file__).resolve().parents[1]
folder = Path(sys.argv[1]) / "artifacts"
for ref in json.loads((root / "reference/pte-manifest.json").read_text()):
    stem = "mv2-ethos-u85-" + str(ref["target"])
    pte = (folder / (stem + ".pte")).read_bytes()
    elf = (folder / (stem + ".elf")).read_bytes()
    if hashlib.sha256(pte).hexdigest() != ref["pte_sha256"]:
        raise ValueError("Unexpected PTE " + stem)
    if elf[:4] != b"\x7fELF" or elf[18:20] != b"\x28\x00" or elf.count(pte) != 1:
        raise ValueError("Expected Arm ELF with exactly one matching PTE " + stem)
    print("Verified", stem)
