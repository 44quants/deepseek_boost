#!/usr/bin/env bash
# serve-basalt.sh [extra basalt args]: the engine with the settings from config.sh, on 127.0.0.1:${PORT:-8091}.
# The benchmarks use this one; for daily use start deepseek.sh, which also caps the GPU clocks and checks free RAM.
# Basalt page-locks its expert RAM: the kernel cannot reclaim it. RAM_RESERVE stays free for the desktop.
# EDITS=FILE loads replacement matrices from a small file (the uncensored versions), ALIAS=NAME is the name the server reports.
# Stop with: systemctl --user stop deepseek-basalt.scope
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/config.sh"
export PATH=$CUDA_HOME/bin:$PATH LD_LIBRARY_PATH=$CUDA_HOME/lib64
if [ -n "${EDITS:-}" ]; then export BASALT_TENSOR_EDITS=$EDITS; fi
LOSSY=()                            # TURBO=1: when the choice is close, the router prefers experts that a GPU holds (docs/turbo.md)
if [ -n "${TURBO:-}" ]; then LOSSY=(--route-prior "${TURBO_PRIOR:-0.1}"); fi
if [ -n "${TURBO:-}" ] && [ "${TURBO_SKIP:-0}" -gt 0 ]; then      # also skip low-ranked experts, only if they are on the SSD
  LOSSY+=(--route-tail-skip "$TURBO_SKIP"); export BASALT_TAIL_FILE_ONLY=1
fi
THINK=()                            # THINK_LIMIT=N ends the thinking after N tokens, so a loop still leads to an answer (docs/turbo.md)
if [ "${THINK_LIMIT:-0}" -gt 0 ]; then THINK=(--reasoning-budget-tokens "$THINK_LIMIT"); fi
SAVED=()                            # PROMPT_CACHE_GIB=N keeps prompts on disk, so they are read only once (docs/setup.md)
if [ "${PROMPT_CACHE_GIB:-0}" -gt 0 ]; then
  # the engine tells saved prompts apart by the model file and does not know about EDITS, so those get their own folder
  KEPT=$DEEPSEEK_ROOT/conversations${EDITS:+-$(basename "$EDITS" .safetensors)}${TURBO:+-turbo}
  SAVED=(--conversation-cache-dir "$KEPT" --conversation-cache-disk-mib $((PROMPT_CACHE_GIB * 1024))
         --conversation-cache-disk-min-tokens 256 --prompt-cache-root 256)
fi
exec systemd-run --user --scope --quiet --collect --unit=deepseek-basalt \
  -p ManagedOOMMemoryPressure=kill --same-dir -- \
  choom -n 800 -- nice -n "${NICE:-5}" "$BASALT/bin/basalt" serve "$MODEL" \
  --host 127.0.0.1 --port "${PORT:-8091}" ${ALIAS:+--alias "$ALIAS"} \
  --gpu "$GPUS" --gpu-mode "${MODE:-peer}" \
  --kv fp8 --ple-io direct --max-context "${CTX:-32768}" \
  --ram-reserve-mib "$RAM_RESERVE" "${TUNED[@]}" "${LOSSY[@]}" "${THINK[@]}" "${SAVED[@]}" "$@"
