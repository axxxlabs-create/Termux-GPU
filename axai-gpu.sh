#!/data/data/com.termux/files/usr/bin/bash

pkg update -y && pkg upgrade -y
pkg install -y root-repo x11-repo glibc-repo
pkg update -y

set -euo pipefail
: "${PREFIX:?Run inside Termux}"
ROOT="$PREFIX/var/ai"
ICD="$PREFIX/share/vulkan/icd.d/wrapper_icd.aarch64.json"
MODEL="${AI_MODEL:-$ROOT/models/deepseek/DeepSeek-R1-1.5B-Q4_K_M.gguf}"
mkdir -p "$ROOT/models" "$ROOT/datasets" "$ROOT/benchmarks"
gpu_env() { unset LD_PRELOAD VK_ICD_FILENAMES; export VK_DRIVER_FILES="$ICD"; }
need() { command -v "$1" >/dev/null || { echo "Missing $1; run $0 install" >&2; exit 1; }; }
check_model() { [[ -r "$MODEL" && $(head -c 4 "$MODEL") == GGUF ]] || { echo "Invalid or missing GGUF: $MODEL" >&2; exit 1; }; }
case "${1:-help}" in
 install)
  apt-get -s install llama-cpp llama-cpp-backend-vulkan vulkan-tools pipetto-crypto-vulkan-icd-wrapper
  read -rp 'Proceed if the package changes above are acceptable? [y/N] ' answer
  [[ "$answer" == y || "$answer" == Y ]] || exit 0
  apt-get install llama-cpp llama-cpp-backend-vulkan vulkan-tools pipetto-crypto-vulkan-icd-wrapper
  install -m 755 "$0" "$PREFIX/bin/axai-gpu"
  "$PREFIX/bin/axai-gpu" detect ;;
 detect)
  gpu_env; need vulkaninfo; need llama-cli
  vulkaninfo --summary; llama-cli --list-devices ;;
 models) find "$ROOT/models" -type f -iname '*.gguf' ;;
 run|cpu)
  mode="$1"; shift; gpu_env; need llama-cli; check_model
  args=(-m "$MODEL" -t "${AI_THREADS:-3}" -c "${AI_CONTEXT:-1024}" -b "${AI_BATCH:-32}" -n "${AI_TOKENS:-256}")
  if [[ "$mode" == cpu ]]; then
   exec llama-cli "${args[@]}" --device none -ngl 0 "$@"
  else
   exec llama-cli "${args[@]}" -ngl "${GPU_LAYERS:-99}" "$@"
  fi ;;
 bench)
  gpu_env; need llama-bench; check_model
  out="$ROOT/benchmarks/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$out"
  shift; layers=("$@"); if (( ${#layers[@]} == 0 )); then layers=(0 4 8 16 28 99); fi
  for n in "${layers[@]}"; do
   [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Invalid layer count'; exit 1; }
   extra=(); [[ "$n" != 0 ]] || extra=(--device none)
   echo "Testing $n layers"
   if llama-bench -m "$MODEL" -t "${AI_THREADS:-3}" -b "${AI_BATCH:-32}" -p 128 -n 64 -r 2 -ngl "$n" "${extra[@]}" 2>&1 | tee "$out/gpu-$n.log"; then
    echo 'PASS' | tee -a "$out/gpu-$n.log"
   else
    echo 'FAILED; stopping benchmark' | tee -a "$out/gpu-$n.log"; exit 1
   fi
   sleep "${AI_COOLDOWN:-30}"
  done
  echo "Results: $out" ;;
 diag)
  gpu_env; getprop ro.soc.model; getprop ro.hardware.vulkan; free -h
  dpkg -l | grep -E 'llama|vulkan' || true
  llama-cli --list-devices ;;
 help|*) cat <<'HELP'
axai-gpu install     Install GPU packages and launcher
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
