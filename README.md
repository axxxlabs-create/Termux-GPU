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
GPU_LAYERS=99 AI_THREADS=3 AI_CONTEXT=1024 AI_BATCH=32 AI_TOKENS=256 axai-gpu run
```

The wrapper is selected per process with `VK_DRIVER_FILES`. No root or SELinux changes required. Stop other inference workers before benchmarking. Full offloading is a request, not a guarantee of speed or stability.


## Tested devices

| Device | Model | OS | SoC | GPU | Status |
|---|---|---|---|---|---|
| Motorola Moto G Play (2026) | XT2615V | Android 16 | MediaTek MT6835 | Mali-G57 MC2 | Vulkan enumeration and llama.cpp GPU benchmark reported successful |

Termux F-Droid 0.118.3; llama-cpp and llama-cpp-backend-vulkan 1.2.0; pipetto-crypto-vulkan-icd-wrapper 0.0.2. Device and software details are from the reported test environment. Only this device has been tested in the documented workflow; other devices are unverified. The AIO installer itself has not been confirmed end-to-end on the phone.
