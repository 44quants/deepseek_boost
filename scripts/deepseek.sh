#!/usr/bin/env bash
# deepseek-fast-basalt: control the fast local DeepSeek-V4.1-Flash (patched Basalt engine, 2x RTX 3090).
#
# Usage:
#   deepseek-fast-basalt start                           1.75-bit (recommended; ready in about 35 s)
#   deepseek-fast-basalt start turbo                     1.75-bit, about 1.6 times faster (docs/turbo.md)
#   deepseek-fast-basalt start uncensored                1.75-bit, uncensored
#   deepseek-fast-basalt start turbo uncensored          1.75-bit, both
#   deepseek-fast-basalt start small                     1.55-bit (smaller file, weaker in some languages and trivia)
#   deepseek-fast-basalt start small turbo               1.55-bit with turbo
#   deepseek-fast-basalt start small uncensored          1.55-bit, uncensored
#   deepseek-fast-basalt start small turbo uncensored    1.55-bit, both
#   deepseek-fast-basalt start turbo nocap               UNSAFE, only for tuning the power supply: no GPU clock cap, asks you to confirm
#       The words work in any order. "uncensored" is Cloudroom's version; "openuncensored" is the other one (docs/uncensored.md)
#   deepseek-fast-basalt stop           Stop it (frees the GPUs and RAM)
#   deepseek-fast-basalt restart        Stop + start (takes the same words as start)
#   deepseek-fast-basalt status         Model, health, GPU memory, RAM
#   deepseek-fast-basalt log            Follow the server log, with the speed of every answer (Ctrl-C to quit)
#   deepseek-fast-basalt uncap          Remove the GPU clock cap (for games); the next start sets it again
#   deepseek-fast-basalt help           This text
#
# Options, set before the command: CTX=262144 (context length), RAM_GIB=45 (RAM the model may lock), PORT=8080,
#   PROMPT_CACHE_GIB=8 (disk space for prompts already read; 0 = off), VISION=dynamic (reads images; off = text only),
#   THINK_LIMIT=32000 (after so many tokens the thinking ends and the answer starts, against endless loops; 0 = off; on by default only with turbo)
# Example: RAM_GIB=40 deepseek-fast-basalt start
#
# The first start after a boot asks for the sudo password: it caps the GPU clocks, because without the cap the PC lost power
# three times, once with a single agent. Remove the cap only with "uncap", or a later start will not know that it is gone.
# API: http://127.0.0.1:8080/v1   Docs: README.md and docs/ in the deepseek_boost repository
set -uo pipefail
D=$(dirname "$(readlink -f "$0")"); . "$D/config.sh"
ME=$(basename "$0"); export PORT=${PORT:-8080} CTX=${CTX:-262144} RAM_GIB PROMPT_CACHE_GIB=${PROMPT_CACHE_GIB:-8}
URL=http://127.0.0.1:$PORT; UNIT=deepseek-basalt.scope; LOG=$LOGS/server.log

CAP=$LOGS/clock-cap.boot
capped() { [ "$(cat "$CAP" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ]; }

running() { systemctl --user is-active -q "$UNIT"; }
health() { curl -s --max-time 3 "$URL/health" 2>/dev/null | grep -q '"loaded": *true'; }

# The PC can switch off within minutes, so a person has to agree, every time.
confirm_nocap() {
  if capped; then echo "The 1400 MHz cap is still set. Remove it first: $ME uncap"; return 1; fi
  [ -t 0 ] || { echo "nocap needs a person to confirm it: run it in a terminal."; return 1; }
  echo "WARNING: starting without the GPU clock cap. This PC switched off three times that way, once after"
  echo "8 minutes with a single agent. Save your work first. See docs/power-cuts.md."
  local answer; read -rp 'Type "yes" to start anyway: ' answer
  [ "$answer" = yes ] || { echo "Not started."; return 1; }
}

cmd_start() {
  local a edits='' nocap=''
  for a in "$@"; do case $a in
    small) export MODEL=$MODEL_155 ;;
    uncensored) edits=cloudroom ;;
    openuncensored) edits=openuncensored ;;
    turbo) export TURBO=1 BASALT=$ENGINE_TURBO THINK_LIMIT=${THINK_LIMIT:-32000} ;;
    nocap) nocap=1 ;;
    *) echo "unknown word: $a (known: small, uncensored, turbo, nocap, in any combination)"; return 1 ;;
  esac; done
  if [ -n "$edits" ]; then
    export EDITS=$UNCENSORED/$edits.safetensors ALIAS; ALIAS=$(basename "$MODEL" .basalt)-$edits
    [ -f "$EDITS" ] || { echo "No file $EDITS. Run: $D/setup.sh uncensored"; return 1; }
  fi
  if [ -n "${TURBO:-}" ]; then
    export ALIAS=${ALIAS:-$(basename "$MODEL" .basalt)}-turbo
    [ -x "$BASALT/bin/basalt" ] || { echo "No turbo engine in $BASALT. Run: $D/setup.sh engine-turbo"; return 1; }
  fi
  if running; then echo "already running"; cmd_status; return 0; fi
  [ -x "$BASALT/bin/basalt" ] || { echo "No engine in $BASALT. Run: $D/setup.sh engine"; return 1; }
  [ -f "$MODEL" ] || { echo "No model at $MODEL. Run: $D/setup.sh model (or model-small)"; return 1; }
  if ss -ltn | grep -q ":$PORT "; then
    echo "Port $PORT is used by another program (see: ss -ltnp). Stop it, or start with another PORT"; return 1
  fi
  local free; for _ in $(seq 1 20); do      # right after a stop, the RAM takes a moment to come back
    free=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo)
    [ "$free" -lt $((RAM_GIB + 6)) ] || break; sleep 0.5
  done
  if [ "$free" -lt $((RAM_GIB + 6)) ]; then
    echo "Only $free GiB of RAM is available; need $((RAM_GIB + 6)). Close some programs or start with RAM_GIB=$((free > 12 ? free - 6 : 6))."; return 1
  fi
  # docs/power-cuts.md; the cap is gone after a reboot, so remember in which boot it was set
  if [ -n "$nocap" ]; then
    confirm_nocap || return 1
  elif [ -z "${SKIP_CLOCK_CAP:-}" ] && ! capped; then
    echo "Capping GPU clocks at 1400 MHz (undo later: $ME uncap)"
    local ask=; [ -t 0 ] || ask=-n        # without a terminal nobody can type a password
    sudo $ask nvidia-smi -lgc 210,1400 >/dev/null || {
      echo "Clock cap failed, not starting. Run this once in a terminal: $ME start"; return 1; }
    cat /proc/sys/kernel/random/boot_id > "$CAP"
  fi
  setsid -f "$D/serve-basalt.sh" --vision "${VISION:-dynamic}" > "$LOG" 2>&1 < /dev/null
  echo "starting ${ALIAS:-$(basename "$MODEL" .basalt)}, about 35 s"
  for i in $(seq 1 90); do
    sleep 2
    if health; then echo "serving on $URL"; return 0; fi
    if [ "$i" -gt 2 ] && ! running; then echo "FAILED - last log lines:"; tail -8 "$LOG" | cut -c1-300; return 1; fi
  done
  echo "still loading after 3 minutes? check: $ME log"; return 1
}

# Asks only the server to stop: it lets the engine save its prompts first. systemctl alone would end both at once.
ask_to_stop() {
  local cg pid; cg=/sys/fs/cgroup$(systemctl --user show -P ControlGroup "$UNIT")
  for pid in $(cat "$cg/cgroup.procs" 2>/dev/null); do
    grep -qx "$(awk '/^PPid/{print $2}' "/proc/$pid/status" 2>/dev/null)" "$cg/cgroup.procs" || kill "$pid" 2>/dev/null
  done
  for _ in $(seq 1 60); do running || return 0; sleep 0.5; done
}

cmd_stop() {
  if running; then ask_to_stop; fi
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
  start) cmd_start "${@:2}" ;;
  stop) cmd_stop ;;
  uncap) running && { echo "The model is running. Stop it first."; exit 1; }
    sudo nvidia-smi -rgc && rm -f "$CAP" ;;
  restart) cmd_stop && cmd_start "${@:2}" ;;
  status) cmd_status ;;
  log|logs) exec tail -n 40 -f "$LOG" ;;
  help|-h|--help) sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) echo "unknown command: $1"; sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
