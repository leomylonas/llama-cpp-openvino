# llama-cpp-openvino

A single, universal [llama.cpp](https://github.com/ggml-org/llama.cpp) container
image for **high-performance CPU inference**, built with Intel's
[OpenVINO](https://github.com/openvinotoolkit/openvino) backend, the native GGML
CPU backend, the RPC backend for cross-node sharding, and
[llama-swap](https://github.com/mostlygeek/llama-swap) bundled for on-demand,
single-endpoint model swapping.

One image runs everywhere — Intel or AMD, single-node or sharded, one model or
many — so there is no second image or inference stack to maintain.

```
ghcr.io/leomylonas/llama-cpp-openvino:latest
```

## Why

`llama.cpp` gained a native OpenVINO backend (upstream, `-DGGML_OPENVINO=ON`).
It consumes the **same GGUF files** as the native CPU backend and is selected at
runtime, so a single build can target either path:

- **OpenVINO** — helps on CPUs where AVX-512 is unavailable. E.g. Intel 13th-gen
  (Raptor Lake) has AVX-512 fused off (AVX2 + VNNI only), so OpenVINO's kernels
  are the faster path there.
- **Native GGML CPU** — typically fastest on CPUs with full AVX-512 (e.g. AMD
  Zen4), where OpenVINO adds no benefit.

Because both backends are compiled into the one image, you pick per workload via
an environment variable rather than maintaining two images. (OpenVINO's CPU
plugin runs on AMD x86 too via oneDNN — it is not hardware-locked — but the
AVX-512 split above is the practical reason to pair them as above. Benchmark to
confirm on your hardware.)

## What's inside

| Path | Role |
|---|---|
| `/app/llama-server` | OpenAI-compatible inference server / RPC coordinator |
| `/app/ggml-rpc-server` | RPC worker (holds offloaded layers for a sharded model) |
| `/usr/local/bin/llama-swap` | On-demand model swapper — one endpoint, many models |

Built against **llama.cpp v0.5.0** (`d2e54583c7452353eb35d40431281f6ee984332f`)
and **OpenVINO 2026.4.0** with `-DGGML_OPENVINO=ON`, `-DGGML_RPC=ON`, and
`-DLLAMA_CURL=ON`. The OpenVINO runtime ships inside the image, so **CPU inference
needs no host driver/device setup**.

## Usage

### Backend selection

Device is chosen at runtime via `GGML_OPENVINO_DEVICE` (defaults to `CPU` in the
image):

- **OpenVINO CPU:** leave `GGML_OPENVINO_DEVICE=CPU` (the default).
- **Native GGML CPU:** unset `GGML_OPENVINO_DEVICE` to bypass the OpenVINO
  backend entirely.

### Run a model server

```bash
docker run --rm -p 8080:8080 \
  -v /path/to/models:/models \
  ghcr.io/leomylonas/llama-cpp-openvino:latest \
  --model /models/your-model.gguf --host 0.0.0.0 --port 8080
```

The default entrypoint is `/app/llama-server`; override it to run the RPC worker
or llama-swap instead.

### Run an RPC worker (to shard a large model across machines)

```bash
docker run --rm -p 50052:50052 \
  --entrypoint /app/ggml-rpc-server \
  ghcr.io/leomylonas/llama-cpp-openvino:latest \
  --host 0.0.0.0 --port 50052 --cache
```

Point a coordinator at one or more workers:

```bash
/app/llama-server --model /models/big.gguf \
  --rpc worker-a:50052,worker-b:50052 --n-gpu-layers 999
```

### Run llama-swap (one endpoint, models on demand)

```bash
docker run --rm -p 8080:8080 \
  -v /path/to/config.yaml:/etc/llama-swap/config.yaml \
  -v /path/to/models:/models \
  --entrypoint /usr/local/bin/llama-swap \
  ghcr.io/leomylonas/llama-cpp-openvino:latest \
  --config /etc/llama-swap/config.yaml --listen :8080
```

Each llama-swap model's `cmd` launches `/app/llama-server` (standalone or with
`--rpc …`), so a single endpoint can serve both small local models and large
sharded ones, keeping one model resident at a time with a keep-warm `ttl`.

## Build

```bash
docker build --build-arg LLAMA_CPP_REF=d2e54583c7452353eb35d40431281f6ee984332f \
  -t ghcr.io/leomylonas/llama-cpp-openvino:latest .
```

Build args:

| Arg | Default | Purpose |
|---|---|---|
| `OPENVINO_VERSION` | `2026.4.0` | OpenVINO dev/runtime base image tag |
| `LLAMA_CPP_REF` | `d2e54583c7452353eb35d40431281f6ee984332f` | llama.cpp v0.5.0 commit to build |
| `LLAMA_SWAP_VERSION` | `v235` | llama-swap release to bundle |
| `BUILD_JOBS` | `$(nproc)` | parallel compile jobs |

CI (`.github/workflows/build.yml`) builds and pushes on every commit: the
default branch publishes `:latest`, every build gets an immutable `:sha-<short>`
tag, and each branch gets a branch-named tag.

## Related projects

- [llama.cpp](https://github.com/ggml-org/llama.cpp) — the inference engine
- [OpenVINO](https://github.com/openvinotoolkit/openvino) — Intel's inference runtime
- [llama-swap](https://github.com/mostlygeek/llama-swap) — on-demand model swapper
- [LiteLLM](https://github.com/BerriAI/litellm) — OpenAI-compatible router

## License

[MIT](LICENSE)
