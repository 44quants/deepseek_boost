#!/usr/bin/env bash
# DeepSeek-V4.1-Flash-1214 K128A (expert-pruned) on 2x RTX 3090 with the installed llama.cpp.
# Reuses the Engram table of the UD-IQ3_XXS download. Same desktop safety limits as serve.sh.
set -euo pipefail
R=${UNSLOTH_ROOT:-$HOME/unsloth}
CTX=${CTX:-16384} UBATCH=${UBATCH:-512} THREADS=${THREADS:-8} PORT=${PORT:-8091}
exec systemd-run --user --scope --quiet --collect --unit=deepseek-k128a \
  -p CPUQuota=1400% -p ManagedOOMMemoryPressure=kill --same-dir -- \
  choom -n 800 -- nice -n 10 "$R/llama.cpp/build/bin/llama-server" \
  --host 127.0.0.1 --port "$PORT" --alias deepseek-k128a \
  --model "$R/models/K128A/DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_M-00001-of-00007.gguf" \
  --ple "$R/models/DeepSeek-V4.1-Flash-1214-GGUF/UD-IQ3_XXS/DeepSeek-V4.1-Flash-1214-UD-IQ3_XXS-00007-of-00007.gguf" \
  --override-tensor "per_layer_token_embd.weight=CPU" --lazy-mode on \
  --fit on --fit-target "${FIT:-1024,512}" \
  --ctx-size "$CTX" --ubatch-size "$UBATCH" --parallel 1 -fa on \
  -t "$THREADS" -tb 14 --jinja "$@"
