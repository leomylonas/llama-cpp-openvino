# AGENTS.md

Guidance for LLM agents working in this repository.

## What this repo is

This repo produces **one artifact**: a Docker image
(`ghcr.io/leomylonas/llama-cpp-openvino`) that packages
[llama.cpp](https://github.com/ggml-org/llama.cpp) built with the OpenVINO CPU
backend, the native GGML CPU backend, the RPC backend, and a bundled
[llama-swap](https://github.com/mostlygeek/llama-swap) binary. There is no
application source code here — the entire product is the `Dockerfile` and its CI.

## Repository layout

```
.
├── Dockerfile                    # the whole build (multi-stage: build → runtime)
├── .github/workflows/build.yml   # build + push to GHCR on every commit
├── README.md                     # human-facing overview + usage
├── AGENTS.md                     # this file
├── CONTRIBUTING.md               # contribution + local-build guidance
└── LICENSE                       # MIT
```

## The single most important invariant

The image must expose these three binaries at these exact paths, because
downstream orchestrators override the entrypoint and call them directly:

| Path | Role |
|---|---|
| `/app/llama-server` | inference server / RPC coordinator |
| `/app/ggml-rpc-server` | RPC worker |
| `/usr/local/bin/llama-swap` | on-demand model swapper |

Because the entrypoint is overridden, **all shared-library resolution must be in
`ENV` (`LD_LIBRARY_PATH`), never an entrypoint wrapper script.** If you move
binaries or change base images, re-verify `LD_LIBRARY_PATH` still covers `/app`
(llama.cpp libs), the OpenVINO runtime, and TBB.

## Build design notes

- Multi-stage: `openvino/ubuntu24_dev` compiles; `openvino/ubuntu24_runtime`
  ships. Keep the runtime stage slim — do not pull build tooling into it.
- Key cmake flags — do not drop these without reason:
  - `-DGGML_OPENVINO=ON` — the reason this image exists.
  - `-DGGML_RPC=ON` — enables `ggml-rpc-server`; required for sharding.
  - `-DLLAMA_CURL=ON` — keeps `llama-server`'s `--hf-*` download support.
- Backend selection is **runtime**, via `GGML_OPENVINO_DEVICE` (default `CPU`).
  Unsetting it uses the native GGML CPU backend. Do not hard-code a backend that
  removes this choice.
- `OPENVINO_VERSION`, `LLAMA_CPP_REF`, `LLAMA_SWAP_VERSION`, `BUILD_JOBS` are
  `ARG`s. Prefer bumping these args over hard-coding versions inline.

## Conventions

- Keep the `Dockerfile` heavily commented — it *is* the documentation.
- Pin external versions via `ARG` defaults; when bumping, update the README's
  build-args table and the "Built against …" line to match.
- Scope is deliberately narrow: this repo builds an image. Do not add
  application code, Helm charts, or Kubernetes manifests here — the consuming
  infrastructure lives elsewhere.

## Validating a change

There is no test suite; validation is a build. A change is "good" when:

1. `docker build -t llama-cpp-openvino:test .` succeeds.
2. All three binaries exist and run `--help`:
   ```bash
   docker run --rm --entrypoint /app/llama-server        llama-cpp-openvino:test --help
   docker run --rm --entrypoint /app/ggml-rpc-server     llama-cpp-openvino:test --help
   docker run --rm --entrypoint /usr/local/bin/llama-swap llama-cpp-openvino:test --help
   ```
3. A quick smoke inference against a small GGUF returns tokens.

The build compiles llama.cpp from source and is slow (many minutes); expect that
and do not assume a hang.
