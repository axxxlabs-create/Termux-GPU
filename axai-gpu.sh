#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
export LLAMA_ARG_REPACK=${LLAMA_ARG_REPACK:-0}
VERSION=1.1.0
: "${PREFIX:?Run inside Termux}"
ROOT="$PREFIX/var/ai"
ICD="$PREFIX/share/vulkan/icd.d/wrapper_icd.aarch64.json"
MODEL="${AI_MODEL:-$ROOT/models/deepseek/DeepSeek-R1-1.5B-Q4_K_M.gguf}"
mkdir -p "$ROOT/models" "$ROOT/datasets" "$ROOT/benchmarks"
gpu_env() { unset LD_PRELOAD VK_ICD_FILENAMES; export VK_DRIVER_FILES="$ICD"; }
need() { command -v "$1" >/dev/null || { echo "Missing $1; run $0 install" >&2; exit 1; }; }
check_model() { [[ -r "$MODEL" && $(head -c 4 "$MODEL") == GGUF ]] || { echo "Invalid or missing GGUF: $MODEL" >&2; exit 1; }; }
case "${1:-install}" in
 install|repair)
  LOG="$ROOT/install.log"
  exec > >(tee -a "$LOG") 2>&1
  echo "Setup started: $(date)"
  [[ "$(uname -m)" == aarch64 ]] || { echo "Only ARM64 tested"; exit 1; }
  export DEBIAN_FRONTEND=noninteractive
  retry() { local i; for i in 1 2 3; do "$@" && return 0; sleep 5; done; return 1; }
  dpkg --configure -a
  retry apt-get update
  packages=(curl llama-cpp llama-cpp-backend-vulkan vulkan-tools pipetto-crypto-vulkan-icd-wrapper)
  if ! apt-get check; then
    apt-get -s --no-remove -f install
    retry apt-get -y --no-remove -f install
  fi
  apt-get -s --no-remove install "${packages[@]}"
  retry apt-get -y --no-remove install "${packages[@]}"
  mkdir -p "$ROOT/models/deepseek" "$PREFIX/etc/axai"
  DEFAULT="$ROOT/models/deepseek/DeepSeek-R1-1.5B-Q4_K_M.gguf"
  URL="https://huggingface.co/bartowski/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf"
  if [[ ! -s "$DEFAULT" ]]; then
    retry curl -fL --retry 3 -C - "$URL" -o "$DEFAULT.part"
    [[ $(head -c 4 "$DEFAULT.part") == GGUF ]] || { echo "Invalid model download"; exit 1; }
    mv "$DEFAULT.part" "$DEFAULT"
  fi
  [[ $(head -c 4 "$DEFAULT") == GGUF ]] || { echo "Existing model invalid; preserved for manual inspection"; exit 1; }
  gpu_env
  MODE=cpu
  if [[ -r "$ICD" ]] && vulkaninfo --summary > "$ROOT/vulkan.log" 2>&1 && llama-cli --list-devices > "$ROOT/devices.log" 2>&1 && grep -q 'Vulkan[0-9]' "$ROOT/devices.log" && ! grep -Eqi 'llvmpipe|swiftshader|lavapipe' "$ROOT/devices.log"; then
    if llama-bench -m "$DEFAULT" -t 2 -b 16 -ub 16 -p 32 -n 16 -r 1 -ngl 99 > "$ROOT/gpu-smoke.log" 2>&1; then MODE=gpu; fi
  fi
  printf 'AI_MODE=%s\nGPU_LAYERS=99\nAI_THREADS=2\nAI_CONTEXT=512\nAI_BATCH=16\nAI_UBATCH=16\nAI_TOKENS=128\n' "$MODE" > "$PREFIX/etc/axai/gpu.conf.tmp"
  mv "$PREFIX/etc/axai/gpu.conf.tmp" "$PREFIX/etc/axai/gpu.conf"
  if [[ "$(realpath "$0")" != "$PREFIX/bin/axai-gpu" ]]; then
    install -m 755 "$0" "$PREFIX/bin/axai-gpu"
  fi
  echo "Setup complete. Selected mode: $MODE. Model header checked; GPU mode requires short benchmark pass."
  echo "Run: axai-gpu auto"
  echo "Logs: $LOG" ;;
 auto)
  shift
  if [[ -r "$PREFIX/etc/axai/gpu.conf" ]] && grep -qx 'AI_MODE=gpu' "$PREFIX/etc/axai/gpu.conf"; then
    if "$0" run "$@"; then exit 0; else
      rc=$?
      echo "GPU process failed ($rc) at $(date)" | tee -a "$ROOT/crashes.log" >&2
      if [[ "$rc" == 130 || "$rc" == 143 ]]; then exit "$rc"; fi
      echo "Restarting in CPU mode; chat history is not restored." >&2
      exec "$0" cpu "$@"
    fi
  else
    exec "$0" cpu "$@"
  fi ;;
 detect)
  gpu_env; need vulkaninfo; need llama-cli
  vulkaninfo --summary; llama-cli --list-devices ;;
 models) find "$ROOT/models" -type f -iname '*.gguf' ;;
 run|cpu)
  mode="$1"; shift; gpu_env; need llama-cli; check_model
  args=(-m "$MODEL" -t "${AI_THREADS:-2}" -c "${AI_CONTEXT:-512}" -b "${AI_BATCH:-16}" -ub "${AI_UBATCH:-16}" -n "${AI_TOKENS:-128}")
  if [[ "$mode" == cpu ]]; then
   exec llama-cli "${args[@]}" --device none -ngl 0 "$@"
  else
   exec llama-cli "${args[@]}" -ngl "${GPU_LAYERS:-99}" "$@"
  fi ;;
 bench)
  gpu_env; need llama-bench; check_model
  out="${AI_BENCH_DIR:-$ROOT/benchmarks/$(date +%Y%m%d-%H%M%S)}"; mkdir -p "$out"
  shift; layers=("$@"); if (( ${#layers[@]} == 0 )); then layers=(0 4 8 16 28 99); fi
  for n in "${layers[@]}"; do
   [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Invalid layer count'; exit 1; }
   extra=(); [[ "$n" != 0 ]] || extra=(--device none)
   echo "Testing $n layers"
   if llama-bench -m "$MODEL" -t "${AI_THREADS:-2}" -b "${AI_BATCH:-16}" -ub "${AI_UBATCH:-16}" -p 64 -n 32 -r 1 -ngl "$n" "${extra[@]}" 2>&1 | tee "$out/gpu-$n.log"; then
    echo 'PASS' | tee -a "$out/gpu-$n.log"
   else
    echo "FAILED; retrying minimum workload" | tee -a "$out/gpu-$n.log"
    if llama-bench -m "$MODEL" -t 2 -b 16 -ub 16 -p 32 -n 16 -r 1 -ngl "$n" "${extra[@]}" 2>&1 | tee "$out/gpu-$n-retry.log"; then
      echo "REDUCED PASS" | tee -a "$out/gpu-$n-retry.log"
    else
      echo "FAILED; stopping. Resume with AI_BENCH_DIR=$out" >&2; exit 1
    fi
   fi
   sleep "${AI_COOLDOWN:-30}"
  done
  echo "Results: $out" ;;
 diag)
  gpu_env; getprop ro.soc.model; getprop ro.hardware.vulkan; free -h
  dpkg -l | grep -E 'llama|vulkan' || true
  llama-cli --list-devices ;;
 version|--version) echo "$VERSION" ;;
 help|*) cat <<'HELP'
axai-gpu install     Install or repair packages, model and launcher
axai-gpu repair      Repeat setup safely
axai-gpu auto        Launch selected hardware mode
axai-gpu detect      Identify Vulkan hardware
axai-gpu models      List local GGUF models
axai-gpu run         GPU interactive chat (99 layers)
axai-gpu cpu         CPU-only interactive chat
axai-gpu bench       Sequential benchmark
axai-gpu bench 0 99  Compare CPU and full GPU
axai-gpu diag        System diagnostics
Set AI_MODEL to select a GGUF; GPU_LAYERS to adjust offloading.
CPU mode requires llama.cpp support for --device none.
HELP
 ;;
esac
