#!/usr/bin/env bash
# Local DeepSeek-V4.1-Flash on 2x RTX 3090 (patched Basalt). OpenAI-compatible API on http://127.0.0.1:8080/v1
#   scripts/deepseek.sh         1.75-bit version (recommended)
#   scripts/deepseek.sh small   1.55-bit version (a little faster, weaker in some languages and trivia)
# Also in the PATH as deepseek-fast (a link in ~/.local/bin). Stop: Ctrl+C, or: systemctl --user stop deepseek-basalt.scope
# CTX=65536 sets the context length, RAM_GIB=45 the RAM the model may lock.
set -euo pipefail
D=$(dirname "$(readlink -f "$0")"); . "$D/config.sh"
[ "${1:-}" = small ] && export MODEL=$MODEL_155
[ -x "$BASALT/bin/basalt" ] || { echo "No engine in $BASALT. Run: scripts/setup.sh engine"; exit 1; }
[ -f "$MODEL" ] || { echo "No model at $MODEL. Run: scripts/setup.sh model (or model-small)"; exit 1; }
export PORT=${PORT:-8080}
if ss -ltn | grep -q ":$PORT "; then
  echo "Port $PORT is already in use. This model may already be running, or the old llama.cpp server (stop that with: deepseek stop)."; exit 1
fi
FREE=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo)
if [ "$FREE" -lt $((RAM_GIB + 6)) ]; then
  echo "Only $FREE GiB of RAM is available; need $((RAM_GIB + 6)). Close some programs or start with RAM_GIB=$((FREE > 12 ? FREE - 6 : 6))."; exit 1
fi
# The PC lost power twice under this load with uncapped GPU clocks (docs/power-cuts.md). The cap is gone after a reboot.
if [ -z "${SKIP_CLOCK_CAP:-}" ]; then
  echo "Capping GPU clocks at 1400 MHz (undo later: sudo nvidia-smi -rgc)"
  sudo nvidia-smi -lgc 210,1400 >/dev/null || { echo "Clock cap failed, not starting."; exit 1; }
fi
export CTX=${CTX:-65536} RAM_GIB
exec "$D/serve-basalt.sh"
