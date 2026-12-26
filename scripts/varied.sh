#!/usr/bin/env bash
# varied.sh LABEL [basalt args]: 16 different prompts, each asked once on a fresh server; speeds come from the server's own log
D=$(cd "$(dirname "$0")" && pwd); . "$D/config.sh"; LB=$1; shift; G=$LOGS; L=$G/varied-$LB.log; Z=$G/empty.bin; : > $Z
"$D/powerlog.sh" "$G/power-$LB.csv" & PL=$!; trap 'kill $PL; systemctl --user stop deepseek-basalt.scope' EXIT
"$D/serve-basalt.sh" "$@" > "$L" 2>&1 &
for i in $(seq 1 60); do sleep 3; curl -s http://127.0.0.1:8091/health 2>/dev/null | grep -q '"loaded": *true' && break; done
python3 "$D/trace_prompts.py" http://127.0.0.1:8091 $Z "$D/../results/varied-$LB.json" "${N:-400}" > /dev/null
python3 - "$L" "$D/../results/varied-$LB.json" "$LB" <<'P'
import re, sys, json, collections
s = [(int(a), float(b), float(c)) for a, b, c in re.findall(r"done .*?tg=(\d+) ([\d.]+)t/s.*?ssd=([\d.]+)%", open(sys.argv[1]).read())]
rows = json.load(open(sys.argv[2])); k = collections.defaultdict(list)
for r, x in zip(rows, s): k[r["kind"]].append(x)
f = lambda v: sum(a for a, _, _ in v) / sum(a / b for a, b, _ in v)
print(f"{sys.argv[3]}: ALL {f(s):.1f} tok/s over {sum(a for a, _, _ in s)} tokens |", " ".join(f"{n} {f(v):.1f}" for n, v in k.items()), "| ssd %.1f%%" % (sum(c for *_, c in s) / len(s)))
print("  each:", " ".join(str(b) for _, b, _ in s))
P
free -m | awk '/Mem/{print "  RAM available MiB:",$7}'
awk -F, 'NF==9{g=$2+$5; if(g>m)m=g; if($8>t)t=$8} END {printf "  both GPUs max %.0fW, CPU max %dC\n",m,t}' "$G/power-$LB.csv"
