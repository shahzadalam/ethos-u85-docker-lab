#!/usr/bin/env bash
# Runs in an isolated Docker build stage. No FVP installer or acceptance flag.
set -eo pipefail
# The CMake include layout requires the final directory to be named executorch.
test "${EXECUTORCH_ROOT##*/}" = executorch
rev=7b220c6f4ecc0a8b504a9c516e5643a2cf2d4376
git init -q "$EXECUTORCH_ROOT"
cd "$EXECUTORCH_ROOT"
git remote add origin https://github.com/pytorch/executorch.git
git fetch --depth 1 origin "$rev"
git checkout --detach FETCH_HEAD
test "$(git rev-parse HEAD)" = "$rev"
git submodule update --init --recursive --jobs 2
