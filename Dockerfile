FROM ubuntu:24.04 AS base
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates python3 python3-venv python-is-python3 libgomp1 libgl1 libx11-6 libxext6 \
    libxrender1 libxt6 libsm6 libice6 libxcb1 libxkbcommon0 libfontconfig1 libxft2 \
    && rm -rf /var/lib/apt/lists/*
ARG LAB_UID=1000
ARG LAB_GID=1000
RUN groupmod -o -g "$LAB_GID" ubuntu && usermod -o -u "$LAB_UID" -g "$LAB_GID" ubuntu \
    && mkdir /opt/lab && chown ubuntu:ubuntu /opt/lab /home/ubuntu
ENV HOME=/home/ubuntu PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /lab

FROM base AS analyze
USER ubuntu
ENV MLIA_RUNTIME_HOME=/opt/lab/runtime
COPY requirements-*.txt scripts/pin.py /lab/
RUN python3 -m venv /opt/lab/ml && /opt/lab/ml/bin/pip install -r requirements-mlia.txt \
    && /opt/lab/ml/bin/python pin.py /opt/lab/ml \
    && /opt/lab/ml/bin/mlia backend install vela --noninteractive \
    && python3 -m venv /opt/lab/compiler && /opt/lab/compiler/bin/pip install -r requirements-vela.txt \
    && /opt/lab/compiler/bin/vela --version && /opt/lab/compiler/bin/flatc --version
COPY . /lab/
CMD ["bash","scripts/models.sh","/out"]

FROM base AS firmware
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    git curl wget build-essential cmake ninja-build pkg-config python3-dev util-linux unzip xz-utils \
    zlib1g-dev libtinfo6 libssl-dev rsync file patch \
    && rm -rf /var/lib/apt/lists/*
USER ubuntu
ENV GIT_AUTHOR_NAME="Lab Builder" GIT_COMMITTER_NAME="Lab Builder" \
    GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_EMAIL=lab@example.invalid \
    CMAKE_BUILD_PARALLEL_LEVEL=1 MAX_JOBS=1
ENV EXECUTORCH_ROOT=/opt/lab/executorch
COPY scripts/checkout.sh /lab/scripts/
RUN bash scripts/checkout.sh
COPY scripts/toolchain.sh /lab/scripts/
RUN bash scripts/toolchain.sh
COPY . /lab/
CMD ["bash","scripts/firmware.sh","/out"]

# Keep the expensive checkout and compiled libraries in the builder cache.
# labmodels is the selected run's artifacts directory, supplied by lab.sh.
FROM firmware AS link-runners
RUN mkdir -p /home/ubuntu/out/artifacts /home/ubuntu/out/logs
COPY --from=labmodels --chown=ubuntu:ubuntu /manifest.json /mv2-ethos-u85-*.pte /home/ubuntu/out/artifacts/
RUN python3 scripts/check_artifacts.py /home/ubuntu/out --pte-only && \
    bash scripts/firmware.sh /home/ubuntu/out

# The local exporter writes this small subset directly to the run directory.
FROM scratch AS firmware-files
COPY --from=link-runners /home/ubuntu/out/artifacts/*.elf /home/ubuntu/out/artifacts/SHA256SUMS /artifacts/
COPY --from=link-runners /home/ubuntu/out/logs/ /logs/

FROM base AS simulator
# The Linux x86-64 FVP dynamically links the GCC atomic runtime.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libatomic1 \
    && python3 -c 'import ctypes; ctypes.CDLL("libatomic.so.1")' \
    && rm -rf /var/lib/apt/lists/*
USER ubuntu
COPY . /lab/
CMD ["bash","scripts/fvp.sh","/out"]
