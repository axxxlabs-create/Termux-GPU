# Termux-GPU

Rootless Vulkan acceleration for llama.cpp on Android using the Android ICD wrapper.

## Install

```bash
pkg install curl -y && curl -fL https://raw.githubusercontent.com/axxxlabs-create/Termux-GPU/main/axai-gpu.sh -o "$HOME/axai-gpu.sh" && bash "$HOME/axai-gpu.sh" install
```

## Usage

```bash
axai-gpu detect
axai-gpu models
axai-gpu run
axai-gpu cpu
axai-gpu bench 0 99
axai-gpu diag
```

Models and datasets are stored under `$PREFIX/var/ai/models/` and `$PREFIX/var/ai/datasets/`. Benchmark logs are under `$PREFIX/var/ai/benchmarks/`.

## Benchmark: Mali-G57 MC2

MediaTek MT6835; Vulkan 1.3.219; driver 38.1.0; 3623 MiB reported shared memory (not dedicated VRAM). Model: DeepSeek-R1-Distill-Qwen-1.5B Q4_K_M. Three threads, batch 32, pp128, tg64, two repetitions. Results transcribed from the prior benchmark summary; raw logs not independently revalidated for this commit.

| GPU layers | Prompt tokens/s | Generation tokens/s |
|---:|---:|---:|
| 0 | 3.68 | 0.27 |
| 2 | 3.92 | 0.27 |
| 4 | 3.92 | 0.17 |
| 8 | 3.90 | 0.22 |
| 12 | 4.06 | 0.26 |
| 16 | 4.23 | 0.32 |
| 20 | 4.35 | 0.44 |
| 28 | 4.66 | 1.63 |
| 99 | 4.72 | 2.86 |

Full offloading was fastest in this reported sweep: 10.59x the zero-layer Vulkan generation result. This is not a verified speedup over native CPU inference, which previously achieved 2.1–5.0 tokens/s interactively. Run `axai-gpu bench 0 99` for a clean comparison using `--device none` (requires compatible llama.cpp). Each benchmark exits before the next begins. Sustained thermal stability and memory usage remain unverified.

## Recommended GPU profile

```bash
GPU_LAYERS=99 AI_THREADS=2 AI_CONTEXT=512 AI_BATCH=16 AI_UBATCH=16 AI_TOKENS=128 axai-gpu run
```

The wrapper is selected per process with `VK_DRIVER_FILES`. No root or SELinux changes required. Stop other inference workers before benchmarking. Full offloading is a request, not a guarantee of speed or stability.


## Tested devices

| Device | Model | OS | SoC | GPU | Status |
|---|---|---|---|---|---|
| Motorola Moto G Play (2026) | XT2615V | Android 16 | MediaTek MT6835 | Mali-G57 MC2 | Vulkan enumeration and llama.cpp GPU benchmark reported successful |

Termux F-Droid 0.118.3; llama-cpp and llama-cpp-backend-vulkan 1.2.0; pipetto-crypto-vulkan-icd-wrapper 0.0.2. Device and software details are from the reported test environment. Only this device has been tested in the documented workflow; other devices are unverified. The AIO installer itself has not been confirmed end-to-end on the phone.

## Version 1.1.0 — Mali Safe Mode

Default profile: 99 GPU layers, 2 threads, context 512, batch and microbatch 16, output 128, LLAMA_ARG_REPACK=0.

| Benchmark | Prompt t/s | Generation t/s |
|---|---:|---:|
| pp32/tg16 | 2.37 | 3.49 |
| pp64/tg32 | 2.41 | 3.48 |

Both results were reported directly from the device. The first returned exit code 0. Interactive model loading and exit also succeeded; interactive generation and sustained thermal stability remain unverified. Workloads differ from the original benchmark, so speedups are not controlled comparisons.

Run `axai-gpu repair` to repeat setup, `axai-gpu auto` for GPU with CPU restart on nonzero process exit, or `axai-gpu bench 99` for the safe benchmark. Use `AI_BENCH_DIR=/path/to/previous/results axai-gpu bench 99` to resume matching benchmark configurations. Successful primary runs are skipped; reduced-workload retries are recorded separately. CPU fallback starts a new session and requires --device none. Android killing the entire Termux process cannot be recovered by this script. Installer checks GGUF header only; no full checksum verification. Version 1.1.0 source committed; end-to-end device testing pending.

## 1.2.0 — Adaptive hardware selection

Latest reported matched workload comparison (pp64/tg32, 2 threads, batch/microbatch 16):

| Backend | Mean prompt t/s | Mean generation t/s |
|---|---:|---:|
| CPU (--device none) | 28.17 | 5.825 |
| Vulkan (99 layers) | 2.405 | 3.33 |

CPU generation was 74.9% faster in this short test. These values are from the prior benchmark summary, not independently revalidated against raw logs for this commit.

`axai-gpu auto` tunes on first use of each model, then caches the winning backend and thread count. `axai-gpu tune` repeats tuning; `axai-gpu profile` displays the selected mode, threads and generation tokens/s. Candidates are 1–4 threads, CPU and full Vulkan offload (if detected), with matched pp64/tg32 and two repetitions. Selection maximizes generation throughput, not energy efficiency or prompt throughput. Raw candidate logs and TSV results are saved under `$PREFIX/var/ai/benchmarks/`; profiles under `$PREFIX/var/ai/profiles/`. Profiles are keyed by model path, size, modification time, SoC, architecture, package versions and repacking setting, not a full model hash. Default cooldown is 30 seconds. Stop other inference workers before tuning.

Auto mode retries the alternate backend once on nonzero exit, except exit 130/143. It does not restore chat history or recover if Android kills the parent shell. Fallback uses two threads. Explicit `run` and `cpu` bypass tuning. Installation retains the 1.1.0 repair and smoke-test workflow. The installer and new tuning code require on-device validation; no sustained thermal or power measurements are claimed.
