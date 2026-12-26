#!/usr/bin/env bash
# hard.sh LABEL [basalt args]: bench_hard.py on a fresh server, plus the speed from the server's log
D=$(cd "$(dirname "$0")" && pwd); . "$D/config.sh"; LB=$1; shift; L=$LOGS/hard-$LB.log
trap 'systemctl --user stop deepseek-basalt.scope' EXIT
"$D/serve-basalt.sh" "$@" > "$L" 2>&1 &
for i in $(seq 1 60); do sleep 3; curl -s http://127.0.0.1:8091/health 2>/dev/null | grep -q '"loaded": *true' && break; done
python3 "$D/bench_hard.py" http://127.0.0.1:8091 "$LB" ${BENCH_ARGS:-}
python3 - "$L" <<'P'
import re, sys
s = [(int(a), float(b)) for a, b in re.findall(r"done .*?tg=(\d+) ([\d.]+)t/s", open(sys.argv[1]).read())]
print("speed %.1f tok/s over %d tokens; each:" % (sum(a for a, _ in s) / sum(a / b for a, b in s), sum(a for a, _ in s)), *(b for _, b in s))
P
