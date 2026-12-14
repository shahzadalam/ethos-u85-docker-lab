# Lab guide and evidence

## Predict, run, explain

1. Set a 5 ms NPU budget. Predict the smallest array, then use section 01 of the report. Only 512 qualifies on the compiler estimate. At 7 ms, 256 qualifies with about 0.186 ms left. Ask whether that margin is enough under real system load.
2. Compare coverage and memory use. The compatibility result covers the 100 operators in the supplied TOSA region. It cannot establish whole-application offload or system memory fit. Verify the ELF map, arenas, stack, I/O and CPU work separately.
3. Compare the cycle ratios within each series. Going from 256 to 512 reduces simulated NPU cycles by 36%, while external read beats increase by about 1.6%. Investigate memory traffic and layout conversion. A controlled bandwidth experiment would help test this hypothesis.
4. Inspect the transpose in the layer table. What would happen if preprocessing already produced the preferred layout? Include the cost of any CPU preprocessing in an end-to-end comparison.
5. For real validation, collect labelled inputs, a software reference, accuracy, repeated timing, power and memory data on representative hardware. The two highest printed scores tie on this default input.

## What is pinned

- MobileNetV2 graph and sanitized ET12 execution plan in [model](model). The original delegate bytes were removed from the plan. The TOSA file carries the quantized model. Checksums cover both inputs.
- MLIA 0.14.2, Ethos-U plugin 0.3.1, Vela 4.4.1. The plugin normally requires a different Vela version. [pin.py](scripts/pin.py) changes the dependency metadata in an isolated local runtime wheel and regenerates its hashes. This is a custom integration. A stock plugin installation may give different estimates. No modified wheel is included.
- [ExecuTorch 7b220c6](https://github.com/pytorch/executorch/tree/7b220c6f4ecc0a8b504a9c516e5643a2cf2d4376), Arm GNU 13.3.Rel1, Cortex-M85 and Corstone-320. The firmware image builds from the pinned checkout. It uses upstream toolchain helpers separately so that learners supply their own FVP. See [toolchain.sh](scripts/toolchain.sh) for local changes, including host compatibility fixes, serial build settings and propagation of patch failures.
- [Profiles](profiles) keep memory settings fixed. The analysis rejects changed graphs, tool versions, MAC targets, core clock, memory settings or expected estimates. This is a regression lab for one graph. A different model also needs a matching plan, input contract and new reference results.

## What each check means

[Compilation](scripts/compile.py) compares all Vela raw arrays against MLIA, verifies the command and weight blocks, checks scratch capacity and round-trips ET12 through FlatBuffers. [Reference hashes](reference/pte-manifest.json) apply to the regenerated, sanitized PTEs. The earlier [packaging transcript](reference/logs/pack.log) covers the original PTEs and packaged ELFs. The original [WSL source build](reference/logs/build.log) created new ELFs separately. The old log contains no SHA-256 attestation of those specific rebuilt ELFs.

[Runtime validation](scripts/report.py) requires one complete run per target, the expected loaded PTE size, one NPU delegation, named PMU events, positive NPU cycles and 1,000 matching finite printed scores. It reads event names before interpreting counter indices. The CPU timer was 447,798 for every archived run. Avoid using that figure to rank targets. The HTML importer is intended for exploration. Use the Python validation for a full check.

The archived logs retain the compiler and simulator evidence, including build warnings. Local paths and machine names were sanitized. Shell prompts, duplicate grep output and a cancelled repeat command were excluded. The UART end-of-transmission byte is written as [EOT]. The recorded FVP release was absent from the transcript. A fresh run saves its version in the logs.

## Troubleshooting

| Symptom | What to check |
|---|---|
| Docker cannot connect | Start the engine, enable WSL integration and run `docker info` in this distribution. |
| Docker Desktop reports `read-only file system` or `SIGBUS` during image export | Check free space on the Windows volume holding the Docker disk and in WSL. Save work, restart Docker Desktop and test a small writable container. Preserve the cache. Once writes work, use `bash lab.sh firmware` with the previous run folder. If writes still fail, collect Docker Desktop diagnostics before rebuilding. |
| Compiler killed or disk full | Inspect Docker memory and disk allocation. Use the model stage first. The firmware stage needs the full source checkout and native toolchains. |
| Git patching failure | The initial WSL log had six identity errors. Its helper printed “Patched” even after a failure. The container sets a build-only identity and checks the patch result. Inspect the first failure in the new log. |
| Memory macro or linker warnings | The WSL build redefined ETHOSU_MODEL and ETHOSU_ARENA and reported .ddr, .sram and RWX segment diagnostics. Verify effective definitions, linker placement and timing settings before claiming memory fit or hardware performance. |
| The simulator image builds but no counters appear | Use `set -o pipefail` before piping to `tee`. Check the run's `stage-simulator.log` and `logs/fvp-version.txt`. The launcher uses the mounted executable and bundled Python libraries directly. A successful run must produce both `index.html` and `comparison.csv`. Retry with the same firmware folder. |
| Missing FVP shared library | The simulator image installs libatomic1 and tests loading libatomic.so.1 during its build. Mount the complete FVP installation with its bundled libraries. Check `logs/fvp-libraries.txt` for missing dependencies of the executable. Libraries loaded later by plugins can still fail at runtime. |
| Missing scores or delegation | Check the target, PTE and ELF pairing, simulator timeout and UART log. A simulator shutdown after the completion marker is expected. |
| Unexpected compiler estimates | Inspect the MLIA JSON and dependency versions before changing the reference. Keep the old run for comparison. |

Run the parser tests from the project root with `python3 -m unittest discover -s tests`. Generated runs are excluded from Git. Review local logs before publishing them.

## Sources and notices

The ExecuTorch schema and Arm Vela adapter in [vendor/executorch](vendor/executorch) are from the pinned upstream commit and retain the [upstream license](vendor/executorch/LICENSE). Profiles retain their Arm Apache-2.0 notices and were adjusted for this lab. [Apache-2.0 terms](https://www.apache.org/licenses/LICENSE-2.0). The model and execution plan come from the maintainer's MobileNetV2 export. Upstream model, toolchain and simulator terms remain applicable. The project contains no FVP distribution or prebuilt Docker image.

[Arm's Corstone-320 exercise](https://learn.arm.com/learning-paths/embedded-and-microcontrollers/visualizing-ethos-u-performance/6-run-model/) · [ExecuTorch Arm examples](https://github.com/pytorch/executorch/tree/7b220c6f4ecc0a8b504a9c516e5643a2cf2d4376/examples/arm)
