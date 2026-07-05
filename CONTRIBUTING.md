# Contributing

Thanks for your interest! This repo is small and single-purpose: it builds one
Docker image that packages llama.cpp (OpenVINO + native + RPC backends) with
llama-swap bundled. Contributions that keep that scope tight are welcome.

## Scope

In scope:

- Improvements to the `Dockerfile` (build flags, base-image bumps, smaller
  runtime layers, correctness/robustness).
- CI improvements (`.github/workflows/build.yml`).
- Documentation fixes.

Out of scope (belongs upstream or in a consuming repo):

- Application/inference code — send that to
  [llama.cpp](https://github.com/ggml-org/llama.cpp).
- Kubernetes manifests, Helm charts, or deployment tooling.

## Local build

```bash
docker build -t llama-cpp-openvino:dev .
```

Useful build args (see the README table for defaults):

```bash
docker build \
  --build-arg LLAMA_CPP_REF=b4400 \
  --build-arg LLAMA_SWAP_VERSION=v235 \
  --build-arg BUILD_JOBS=8 \
  -t llama-cpp-openvino:dev .
```

The build compiles llama.cpp from source and takes several minutes.

## Before opening a PR

There is no unit-test suite; validate by building and smoke-testing:

1. The image builds cleanly.
2. All three entrypoints run `--help`:
   ```bash
   docker run --rm --entrypoint /app/llama-server         llama-cpp-openvino:dev --help
   docker run --rm --entrypoint /app/ggml-rpc-server      llama-cpp-openvino:dev --help
   docker run --rm --entrypoint /usr/local/bin/llama-swap llama-cpp-openvino:dev --help
   ```
3. A short inference against a small GGUF returns tokens.

If you bump a pinned version, update the README's build-args table and the
"Built against …" line so the docs stay accurate. See [AGENTS.md](AGENTS.md) for
the build's key invariants (binary paths, `LD_LIBRARY_PATH`, cmake flags).

## Commit / PR style

- Keep commits focused; explain *why* in the body when changing build flags or
  base images.
- One logical change per PR where practical.

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE).
