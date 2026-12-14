# Troubleshooting the Ethos-U85 Docker lab

Use the last successful stage to decide where to restart. Keep the failed log and the run directory. A failed simulator launch can reuse all three verified ELFs.

## Locate a run and its logs

From the repository root in WSL, select the actual directory printed by the build.

```bash
ls -dt runs/run-*/
read -r -p 'Run folder including runs/  ' run
ls -lh "$run" "$run/logs"
```

| Stage | Where to look |
|---|---|
| Build the firmware | `$run/docker-firmware.log` and the build logs in `$run/logs/` |
| Build the simulator container | `$run/docker-simulator.log` |
| Start the FVP and run inference | `$run/stage-simulator.log`, `$run/logs/fvp-libraries.txt` and `$run/logs/fvp-version.txt` when available |
| Check each inference | `$run/logs/u85-128.log`, `u85-256.log` and `u85-512.log` |
| Compare the three targets | `$run/index.html` and `$run/comparison.csv` |

**Missing `docker-fvp-v3.log`?** That filename came from a manual `tee` command. A relative filename goes into the shell's working directory. Look for it with `find . -name 'docker-fvp*.log'`. The lab saves simulator output in `stage-simulator.log` even without that extra capture. If the report exists, open it with `explorer.exe "$run"` from WSL. A completed folder is protected from another simulator run.

## Failures encountered and fixes

**ExecuTorch wheel failed.** The final pip traceback only identifies the failed command. Search earlier for the first CMake or compiler error. In this build, the CMake check at line 307 required a directory named `executorch`. The [checkout fix](https://github.com/shahzadalam/ethos-u85-docker-lab/commit/8f4415bc26a82fd69a332db3bc9f13affc7d8d8c) uses `/opt/lab/executorch`. A killed compiler needs a separate memory check.

**Docker reported a read-only filesystem or SIGBUS on export.** Check the Windows volume holding Docker's disk and the space in WSL. Save work and restart Docker Desktop. Confirm the engine can write again. The [BuildKit change](https://github.com/shahzadalam/ethos-u85-docker-lab/commit/722c1e04217012280f0d6056f37058d57ddedcb0) exports only ELFs, checksums and logs instead of loading the toolchain image. These symptoms alone do not identify the underlying storage fault.

If the model stage succeeded and the run still has its three PTEs and reports, use `bash lab.sh firmware "$run"`. This writes to a **new directory**. Select that new directory for simulation.

**Output stopped after the simulator image was built.** Look for `Launching simulator container` and `Starting Corstone-320 simulator checks`. The [launcher update](https://github.com/shahzadalam/ethos-u85-docker-lab/commit/21ff2649cd157eb4644e83c7f2de0e4f5e99e10d) invokes the mounted executable directly and reports the failing stage. The original short transcript did not identify the precise exit point.

**FVP exited with code 127 and `libatomic.so.1` missing.** The ELF checks had passed. The Linux loader failed before inference. The [simulator image fix](https://github.com/shahzadalam/ethos-u85-docker-lab/commit/0e78674397fcec5cc51ed47bece349b073cb0621) installs `libatomic1` and checks that it loads. Use the updated checkout and mount the full FVP installation. Retry only the simulator stage on a verified build without a finished report.

```bash
set -o pipefail
bash lab.sh fvp "$run" 2>&1 | tee "docker-fvp-$(date +%Y%m%d-%H%M%S).log"
```

`pipefail` makes the shell report a failed lab command even when `tee` succeeds. The timestamp preserves previous captures.

## How to recognize a successful run

In the [512-MAC example](reference/logs/docker-fvp-v3.log#L2227-L2254), the target matches the ELF, the runner loads 3,489,952 bytes, delegates once and reports 2,269,162 NPU cycles. The [final lines](reference/logs/docker-fvp-v3.log#L3273-L3280) show `Program complete, exiting.`, the UART end marker and then `Simulation stopped by user.` The launcher uses `shutdown_on_eot=1`, so that sequence is expected. A stop without completion needs investigation.

For the published run, use `python3 scripts/verify_run.py`. For a fresh run, check all three target logs and the newly generated comparison. Matching 1,000 scores on a single default input checks consistency. Labelled examples are needed to evaluate accuracy.

## Open firmware warnings

Both builds reported repeated definitions of `ETHOSU_MODEL` and `ETHOSU_ARENA`, a change to the `.ddr` section type, a `.sram` allocation diagnostic and a load segment with RWX permissions. The simulator completed despite these warnings. Inspect the effective compiler definitions, linker map and ELF program headers before claiming physical memory fit or deploying to a board. Keep the 1 GHz conversion limited to MLIA estimates.

## Other checks

| Symptom | What to check |
|---|---|
| Docker cannot connect | Start the engine, enable WSL integration and run `docker info` in this distribution. |
| Compiler killed or disk full | Inspect Docker memory and disk allocation. Use the model stage first. The firmware stage needs the full source checkout and native toolchains. |
| Git patching failure | The initial WSL log had six identity errors. Its helper printed “Patched” even after a failure. The container sets a build-only identity and checks the patch result. Inspect the first failure in the new log. |
| Missing scores or delegation | Check the target, PTE and ELF pairing, simulator timeout and UART log. A simulator shutdown after the completion marker is expected. |
| Unexpected compiler estimates | Inspect the MLIA JSON and dependency versions before changing the reference. Keep the old run for comparison. |
