#!/usr/bin/env bash
# sweep.sh LABEL [extra basalt args...]   env: MODE GPUS CTX RAM_RESERVE BASALT MODEL
# Starts serve-basalt.sh, prints the placement, runs a warm-up pass and a measured pass, stops the server.
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd); . "$D/config.sh"; LABEL=$1; shift; L=$LOGS/sweep-$LABEL.log
systemctl --user stop deepseek-basalt.scope 2>/dev/null; sleep 4
"$D/serve-basalt.sh" "$@" > "$L" 2>&1 &
for i in $(seq 1 60); do sleep 3; curl -s http://127.0.0.1:8091/health 2>/dev/null | grep -q '"loaded": *true' && break
  if ! systemctl --user is-active -q deepseek-basalt.scope && [ "$i" -gt 2 ]; then echo "$LABEL DIED"; tail -8 "$L" | cut -c1-300; exit 1; fi; done
echo "##### $LABEL mode=${MODE:-peer} gpus=$GPUS ctx=${CTX:-32768} reserve=$RAM_RESERVE $*"
E=$(grep -oE '/home/[^ ]*engine.log' "$L" | head -1); grep -E 'expert homes|RAM floor|on SSD|VRAM expert tier [0-9]|cut' "$E" | cut -d' ' -f4- | cut -c1-260 | tail -8
T=${TESTS:-code,prose,polish}; N=${N:-500}
python3 "$D/bench_api.py" http://127.0.0.1:8091 "$LABEL-warmup" --only "$T" --max "$N" | tail -1
python3 "$D/bench_api.py" http://127.0.0.1:8091 "$LABEL" --only "$T" --max "$N" | cut -c1-120
grep ' done ' "$L" | tail -3 | cut -c1-230
free -m | awk '/Mem/{print "RAM available MiB:",$7}'; nvidia-smi --query-gpu=index,memory.free --format=csv,noheader | tr '\n' ' '; echo
[ -n "${KEEP:-}" ] || systemctl --user stop deepseek-basalt.scope
