# Sizing Arm Ethos-U85 for MobileNetV2

**Which is the smallest NPU that fits a 5 ms inference budget?** Use the same quantized graph on 128, 256 and 512 MAC configurations. Start with the archived evidence, change the budget to 7 ms, then check how the compiler's prediction compares with Corstone-320 simulator counters.

[Download the interactive report](https://github.com/shahzadalam/ethos-u85-docker-lab/raw/refs/heads/main/result.html) · [Execution log](reference/logs/docker-fvp-v3.log#L3276-L3279) · [Troubleshooting](TROUBLESHOOTING.md) · [Lab guide](LAB.md)

## Recorded Docker run

The same MobileNetV2 graph ran on three Corstone-320 FVP configurations using Docker. Run `run-eVC9vPGO` used [Fast Models 11.27.25](reference/logs/docker-fvp-v3.log#L120-L126). The screenshot below shows the 512-MAC run in the report.

[![Docker report showing all three cycle counts and the 512-MAC launch, PTE load, delegation, PMU count and completion](docs/docker-run.png)](reference/logs/docker-fvp-v3.log#L2254)

Open [result.html](result.html) using **Download raw file** and open the saved file in a browser. Under **02 Execution log**, select a target. Each highlighted count links to the corresponding UART line on GitHub. The complete log is also searchable offline.

Under **04 Scaling efficiency**, compare the ideal 4× gain with the observed 2.57× cycle ratio. Try the investigation exercise and use the external read counters to explain what you would test next.

**Recorded output** · [128 MACs](reference/logs/docker-fvp-v3.log#L156) · [256 MACs](reference/logs/docker-fvp-v3.log#L1205) · [512 MACs](reference/logs/docker-fvp-v3.log#L2254)

```text
128 MACs   MLIA 11.173 ms   FVP 5,834,679 PMU cycles
256 MACs   MLIA 6.814 ms   FVP 3,546,257 PMU cycles
512 MACs   MLIA 3.917 ms   FVP 2,269,162 PMU cycles
All 1,000 printed scores match. Accuracy requires labelled inputs.
```

## What changes when MAC count increases?

| MACs | MLIA total cycles | Estimated NPU time at 1 GHz | FVP NPU PMU cycles | MLIA ratio | FVP ratio |
|---:|---:|---:|---:|---:|---:|
| 128 | 11,172,527 | 11.173 ms | 5,834,679 | 1.000× | 1.000× |
| 256 | 6,814,196 | 6.814 ms | 3,546,257 | 1.640× | 1.645× |
| 512 | 3,916,855 | 3.917 ms | 2,269,162 | 2.852× | 2.571× |

Each ratio uses the 128-MAC count from its own column as the baseline. The three Docker runs completed one delegate invocation each and matched on all 1,000 printed scores for the default input. **The FVP is a functional simulator.** Its counters cannot establish hardware latency. The compiler models DRAM Mid, 384 KiB dedicated SRAM and 1 GHz. The original logs do not establish equivalent FVP timing.

## Start with the evidence

Use Bash on Linux x86-64 or Ubuntu under WSL2. Work in the Linux filesystem. Python 3 and standard GNU tools are enough for this check.

```bash
git clone https://github.com/shahzadalam/ethos-u85-docker-lab.git
cd ethos-u85-docker-lab
bash lab.sh reference
python3 scripts/verify_run.py
```

The first check validates the model hashes, native UART logs and comparison files. The second checks the embedded log against the published transcript and its SHA-256, then compares the loaded PTE sizes, delegations, PMU counters, scores and MLIA estimates with the reference files. It works offline.

[Native WSL report](reference/index.html) · [Comparison CSV](reference/comparison.csv) · [Build and execution logs](reference/logs) · [Operator and compatibility reports](reference/reports)

## Run the experiment

Use Docker with Buildx and Linux containers, or Docker Desktop with WSL integration. Check that `docker buildx version` works. The initial builds need internet access and substantial disk and RAM for PyTorch, ExecuTorch and submodules. The firmware build uses one compiler job at a time. Use a normal Linux user with Docker access. Keep your simulator installation outside the checkout.

| Command | What runs | Requires FVP |
|---|---|---|
| `bash lab.sh reference` | Check recorded results offline | No |
| `bash lab.sh models` | Run six MLIA checks, independently compile with Vela and package three PTEs | No |
| `bash lab.sh build` | Repeat the model stage, build the Arm runtime and link three fresh ELFs | No |
| `bash lab.sh firmware RUN_DIRECTORY` | Reuse three verified PTEs from a previous run and build the ELFs in a new folder | No |
| `bash lab.sh all` | Build everything and execute all three configurations, then generate HTML and CSV | Yes |

**First try the model stage.** This starts at the supplied TOSA export. The original ExecuTorch plan retains the input and output quantization parameters. The NPU delegate is regenerated for every MAC count. Training, calibration and PyTorch export are outside this lab.

```bash
bash lab.sh models
```

If a firmware build stops after model compilation, rerun just the firmware stage. When the original command was logged to `docker-build.log`, the following reads its run folder. The retry checks all three PTE hashes and copies the PTEs and analysis reports to a fresh folder. The old run stays intact.

```bash
previous=$(sed -n 's/^Run folder: //p' docker-build.log | head -1)
bash lab.sh firmware "$previous"
```

The firmware stage passes the selected PTEs to BuildKit as a named context. It links the runners inside the builder and exports only the three ELFs, checksums and logs. This avoids loading the full toolchain image into Docker Desktop. The source checkout and compiled libraries can still take substantial space in the builder cache. The script checks each ELF against its PTE and then prints the exact command for FVP execution.

**For the full run**, obtain the Linux x86-64 Corstone-320 FVP from Arm, review its terms and install it using [Arm's instructions](https://learn.arm.com/learning-paths/embedded-and-microcontrollers/mlek/fvp/). Set `FVP_ROOT` to the installation directory containing `models/`. The container mounts it read-only and runs the simulator with networking disabled. The FVP is supplied by the learner.

For an existing ExecuTorch lab installation in WSL, run the following from this repository.

```bash
source ~/executorch/examples/arm/ethos-u-scratch/setup_path.sh
export FVP_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "$(command -v FVP_Corstone_SSE-320)")")")")"
test -d "$FVP_ROOT/models" && bash lab.sh all
```

If your installation already lives at `~/executorch/examples/arm/ethos-u-scratch/FVP-corstone320`, simply run `bash lab.sh all`.

Each new build prints its unique `runs/run-…` folder. Open that folder's `index.html` for local counters. The folder also holds `comparison.csv`, `artifacts/`, `logs/`, `reports/`, build transcripts and Docker image IDs. If the launch fails after a build, set `run` to the printed folder or select the latest build as below. Check the selected directory first.

```bash
run=$(ls -dt runs/run-*/ | head -1)
echo "$run"
FVP_TIMEOUT=1800 bash lab.sh fvp "$run"
```

If your FVP needs a host-specific setup, use `bash lab.sh build` and then `bash scripts/fvp.sh "$run"` with that build's folder and the FVP on your host PATH. Each ELF is checked against the PTE and run with the matching MAC count. Only a completed three-target comparison produces a new HTML report.

## Verification status

The archived firmware builds and simulator runs came from Ubuntu WSL. The six analysis checks and three PTE builds also passed inside Docker on WSL. The new PTEs only differ from the original files in the anonymized debug path. The ExecuTorch wheel and Arm runtime libraries built in Docker on WSL. The Docker firmware build exported all three ELFs and verified the embedded PTEs. The Docker run completed on the mounted Corstone-320 FVP (Fast Models 11.27.25). For each MAC configuration, the PMU counters and all 1,000 printed scores matched the native WSL reference. The shared log abbreviates the home directory and displays the UART end-of-transmission byte as [EOT]. External build dependencies and the local FVP version can change results. See [lab notes](LAB.md) before interpreting differences.
