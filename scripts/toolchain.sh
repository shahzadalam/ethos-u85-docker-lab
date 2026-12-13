#!/usr/bin/env bash
# Runs in an isolated Docker build stage. No FVP installer or acceptance flag.
set -eo pipefail
cd /opt/lab
rev=7b220c6f4ecc0a8b504a9c516e5643a2cf2d4376
git init -q et
cd et
git remote add origin https://github.com/pytorch/executorch.git
git fetch --depth 1 origin "$rev"
git checkout --detach FETCH_HEAD
test "$(git rev-parse HEAD)" = "$rev"
git submodule update --init --recursive --jobs 2
# Host build compatibility changes, confined to this checkout.
sed -i 's/hexdigits\[16\] = "0123456789ABCDEF"/hexdigits[] = "0123456789ABCDEF"/' third-party/flatcc/include/flatcc/portable/grisu3_print.h
header=backends/apple/coreml/runtime/inmemoryfs/memory_buffer.hpp
grep -qF '#include <cstdint>' "$header" || sed -i '/^#include "range.hpp"/i #include <cstdint>' "$header"
# Upstream scripts specify -j explicitly. Keep the build usable on WSL.
sed -i 's/-j$(nproc)/-j1/g' backends/arm/scripts/{build_executor_runner,build_executorch}.sh
# An unsuccessful patch must propagate to the caller.
sed -i '/git am -3/s/^[ ]*/        { /; /git am -3/s/$/ || return 1; }/' backends/arm/scripts/utils.sh
sed -i 's/COMMAND_ECHO STDOUT/COMMAND_ECHO STDOUT COMMAND_ERROR_IS_FATAL ANY/g' backends/arm/scripts/corstone_utils.cmake
python3 -m venv /opt/lab/et-env
source /opt/lab/et-env/bin/activate
python -m pip install 'torch==2.9.0+cpu' --index-url https://download.pytorch.org/whl/cpu
bash install_executorch.sh --minimal
# Firmware consumes the compiled PTE. No second export or TOSA reference build.
(
    ARCH=x86_64
    OS=Linux
    target_toolchain=arm-none-eabi-gcc
    root_dir="$PWD/examples/arm/ethos-u-scratch"
    setup_path_script="$root_dir/setup_path"
    mkdir -p "$root_dir"
    source backends/arm/scripts/utils.sh
    source backends/arm/scripts/toolchain_utils.sh
    select_toolchain
    setup_toolchain
    clear_setup_path
    setup_path_toolchain
)
source examples/arm/ethos-u-scratch/setup_path.sh
arm-none-eabi-gcc --version
bash backends/arm/scripts/build_executorch.sh --et_build_root="$PWD/arm_test" --build_type=Release
