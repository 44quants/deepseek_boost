#!/usr/bin/env bash
# deepseek-fast-basalt: control the fast local DeepSeek-V4.1-Flash (patched Basalt engine, 2x RTX 3090).
#
# Usage:
#   deepseek-fast-basalt start          Start the 1.75-bit model (recommended; ready in about 35 s)
#   deepseek-fast-basalt start small    Start the 1.55-bit model (a little faster, weaker in some languages and trivia)
#   deepseek-fast-basalt stop           Stop it (frees the GPUs and RAM)
#   deepseek-fast-basalt restart        Stop + start (also takes: small)
#   deepseek-fast-basalt status         Model, health, GPU memory, RAM
#   deepseek-fast-basalt log            Follow the server log, with the speed of every answer (Ctrl-C to quit)
#   deepseek-fast-basalt uncap          Remove the GPU clock cap (for games); the next start sets it again
#   deepseek-fast-basalt help           This text
#
# Options, set before the command: CTX=65536 (context length), RAM_GIB=45 (RAM the model may lock), PORT=8080
# Example: RAM_GIB=40 deepseek-fast-basalt start
#
# The first start after a boot asks for the sudo password: it caps the GPU clocks, because the PC lost power twice under this
# load without the cap. Remove the cap only with "uncap", or a later start will not know that it is gone.
# API: http://127.0.0.1:8080/v1   Docs: README.md and docs/ in the deepseek_boost repository
set -uo pipefail
D=$(dirname "$(readlink -f "$0")"); . "$D/config.sh"
ME=$(basename "$0"); export PORT=${PORT:-8080} CTX=${CTX:-65536} RAM_GIB
URL=http://127.0.0.1:$PORT; UNIT=deepseek-basalt.scope; LOG=$LOGS/server.log

CAP=$LOGS/clock-cap.boot
capped() { [ "$(cat "$CAP" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ]; }

running() { systemctl --user is-active -q "$UNIT"; }
health() { curl -s --max-time 3 "$URL/health" 2>/dev/null | grep -q '"loaded": *true'; }

cmd_start() {
  case "${1:-}" in "") ;; small) export MODEL=$MODEL_155 ;; *) echo "unknown model: $1 (only: small)"; return 1 ;; esac
  if running; then echo "already running"; cmd_status; return 0; fi
  [ -x "$BASALT/bin/basalt" ] || { echo "No engine in $BASALT. Run: $D/setup.sh engine"; return 1; }
  [ -f "$MODEL" ] || { echo "No model at $MODEL. Run: $D/setup.sh model (or model-small)"; return 1; }
  if ss -ltn | grep -q ":$PORT "; then
    echo "Port $PORT is used by another program. If it is the slow server, stop it with: deepseek-slow-llama stop"; return 1
  fi
  local free; free=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo)
  if [ "$free" -lt $((RAM_GIB + 6)) ]; then
    echo "Only $free GiB of RAM is available; need $((RAM_GIB + 6)). Close some programs or start with RAM_GIB=$((free > 12 ? free - 6 : 6))."; return 1
  fi
  # docs/power-cuts.md; the cap is gone after a reboot, so remember in which boot it was set
  if [ -z "${SKIP_CLOCK_CAP:-}" ] && ! capped; then
    echo "Capping GPU clocks at 1400 MHz (undo later: $ME uncap)"
    local ask=; [ -t 0 ] || ask=-n        # without a terminal nobody can type a password
    sudo $ask nvidia-smi -lgc 210,1400 >/dev/null || {
      echo "Clock cap failed, not starting. Run this once in a terminal: $ME start"; return 1; }
    cat /proc/sys/kernel/random/boot_id > "$CAP"
  fi
  setsid -f "$D/serve-basalt.sh" > "$LOG" 2>&1 < /dev/null
  echo "starting $(basename "$MODEL" .basalt), about 35 s"
  for i in $(seq 1 90); do
    sleep 2
    if health; then echo "serving on $URL"; return 0; fi
    if [ "$i" -gt 2 ] && ! running; then echo "FAILED - last log lines:"; tail -8 "$LOG" | cut -c1-300; return 1; fi
  done
  echo "still loading after 3 minutes? check: $ME log"; return 1
}

cmd_stop() {
  systemctl --user stop "$UNIT" 2>/dev/null
  for _ in $(seq 1 20); do running || { echo "stopped"; return 0; }; sleep 1; done
  echo "still stopping..."; return 1
}

cmd_status() {
  running || { echo "not running"; return 1; }
  if health; then
    { curl -s "$URL/health"; echo; } | sed -nE 's/.*"max_context": *([0-9]+).*"model": *"([^"]*)".*/model:     \2\ncontext:   \1 tokens/p'
    echo "api:       $URL/v1 healthy"
  else echo "api:       loading, not ready yet"; fi
  echo "gpu used:  $(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '{s+=$1} END {print s}') MiB total"
  awk '/MemAvailable/{printf "ram free:  %d GiB\n", $2/1048576}' /proc/meminfo
}

case "${1:-help}" in
  start) cmd_start "${2:-}" ;;
  stop) cmd_stop ;;
  uncap) running && { echo "The model is running. Stop it first."; exit 1; }
    sudo nvidia-smi -rgc && rm -f "$CAP" ;;
  restart) cmd_stop && cmd_start "${2:-}" ;;
  status) cmd_status ;;
  log|logs) exec tail -n 40 -f "$LOG" ;;
  help|-h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) echo "unknown command: $1"; sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
