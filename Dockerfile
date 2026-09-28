# syntax=docker/dockerfile:1
# ==============================================================================
# llama.cpp — OpenVINO backend build (CPU device, RPC-capable, llama-swap bundled)
# ==============================================================================
# A single universal image that runs on both Intel and AMD x86 CPUs:
#   - GGML_OPENVINO backend built in (-DGGML_OPENVINO=ON); device pinned to CPU
#     at runtime via GGML_OPENVINO_DEVICE. The native GGML CPU backend is always
#     compiled in too, so the same binary serves either path (choose per run).
#   - RPC backend built in (-DGGML_RPC=ON) so the image can also run as a
#     ggml-rpc-server worker in a sharded deployment.
#   - llama-swap bundled for on-demand, single-endpoint model swapping.
#
# Binaries (consumers typically override the entrypoint and call these directly,
# so ALL runtime library paths are baked into ENV below, not an entrypoint shim):
#   /app/llama-server          inference server / RPC coordinator
#   /app/ggml-rpc-server       RPC worker
#   /usr/local/bin/llama-swap  on-demand model swapper (one OpenAI endpoint)
#
# Build:
#   docker build --build-arg LLAMA_CPP_REF=d2e54583c7452353eb35d40431281f6ee984332f \
#     -t ghcr.io/leomylonas/llama-cpp-openvino:latest .
#
# The OpenVINO runtime ships inside the image, so CPU inference needs no
# host-level driver/device setup.

# ------------------------------------------------------------------------------
# Builder — OpenVINO dev image carries headers + setupvars.sh
# ------------------------------------------------------------------------------
ARG OPENVINO_VERSION=2026.4.0
FROM openvino/ubuntu24_dev:${OPENVINO_VERSION} AS build

# The dev image runs as the unprivileged "openvino" user; need root to build.
USER root

ARG LLAMA_CPP_REF=d2e54583c7452353eb35d40431281f6ee984332f
ARG BUILD_JOBS

RUN apt-get update && apt-get install -y --no-install-recommends \
        git cmake ninja-build build-essential \
        libcurl4-openssl-dev ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
RUN git init . && \
    git remote add origin https://github.com/ggml-org/llama.cpp && \
    git fetch --depth 1 origin "${LLAMA_CPP_REF}" && \
    git checkout --detach FETCH_HEAD

# Source the OpenVINO environment, then configure + build. LLAMA_CURL keeps the
# server's --hf-* download support; GGML_RPC enables the rpc-server worker path.
RUN . /opt/intel/openvino/setupvars.sh && \
    cmake -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DGGML_OPENVINO=ON \
        -DGGML_RPC=ON \
        -DLLAMA_CURL=ON \
        -DLLAMA_BUILD_TESTS=OFF \
        -DLLAMA_BUILD_EXAMPLES=ON \
        -DCMAKE_INSTALL_PREFIX=/opt/llama.cpp && \
    cmake --build build --parallel ${BUILD_JOBS:-$(nproc)} && \
    cmake --install build

# Some llama.cpp versions do not install every binary via `cmake --install`;
# copy any built binaries/libs across so /opt/llama.cpp is complete.
RUN mkdir -p /opt/llama.cpp/bin /opt/llama.cpp/lib && \
    find build/bin -maxdepth 1 -type f -executable -exec cp -n {} /opt/llama.cpp/bin/ \; && \
    find build -maxdepth 3 -name '*.so*' -exec cp -n {} /opt/llama.cpp/lib/ \; || true

# ------------------------------------------------------------------------------
# Runtime — slim OpenVINO runtime image (CPU plugin + TBB included)
# ------------------------------------------------------------------------------
FROM openvino/ubuntu24_runtime:${OPENVINO_VERSION} AS runtime

USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
        libcurl4 libgomp1 ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

# Lay the llama.cpp binaries + libs out at /app.
COPY --from=build /opt/llama.cpp/bin/ /app/
COPY --from=build /opt/llama.cpp/lib/ /app/

# llama-swap — single-endpoint model router/swapper. Launches /app/llama-server
# on demand per requested model.
ARG LLAMA_SWAP_VERSION=v235
RUN curl -fsSL \
      "https://github.com/mostlygeek/llama-swap/releases/download/${LLAMA_SWAP_VERSION}/llama-swap_${LLAMA_SWAP_VERSION#v}_linux_amd64.tar.gz" \
      | tar -xz -C /usr/local/bin llama-swap \
    && chmod +x /usr/local/bin/llama-swap

# Consumers override the entrypoint, so resolve every shared library via ENV:
#   /app                     → llama.cpp's own libggml*/libllama
#   OpenVINO runtime + TBB   → the OpenVINO backend's dependencies
ENV LD_LIBRARY_PATH=/app:/opt/intel/openvino/runtime/lib/intel64:/opt/intel/openvino/runtime/3rdparty/tbb/lib \
    OpenVINO_DIR=/opt/intel/openvino/runtime/cmake \
    GGML_OPENVINO_DEVICE=CPU

# Optional: uncomment to persist compiled OpenVINO graphs across restarts for
# faster warm starts (point at a persistent path).
# ENV GGML_OPENVINO_CACHE_DIR=/models/.ov_cache

WORKDIR /app
EXPOSE 8080
# Default entrypoint for ad-hoc use; orchestrators typically override this.
ENTRYPOINT ["/app/llama-server"]
