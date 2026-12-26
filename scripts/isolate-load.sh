#!/usr/bin/env bash
# isolate-load.sh cpu|gpu0|gpu1 [seconds]: loads ONE part while logging power to disk, to find what cuts the power.
# It may restart the PC: save your work first. The log survives in $DEEPSEEK_ROOT/logs/isolate-*.csv
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd); . "$D/config.sh"; W=${1:?cpu, gpu0 or gpu1}; S=${2:-60}; L=$LOGS/isolate-$W-$(date +%H%M).csv
export PATH=$CUDA_HOME/bin:$PATH
"$D/powerlog.sh" "$L" & PL=$!; trap 'kill $PL 2>/dev/null' EXIT
case $W in
  cpu) command -v stress-ng >/dev/null || { echo "needs stress-ng"; exit 1; }
       # bursts, like the expert work: all cores on and off
       end=$((SECONDS + S)); while [ $SECONDS -lt $end ]; do stress-ng --matrix 10 --timeout 2 -q; sleep 0.3; done ;;
  gpu0|gpu1) M=${GPU_MODEL:?a small .gguf that fits one card}; B=${LLAMA_BENCH:?path to llama-bench}
       CUDA_VISIBLE_DEVICES=${W#gpu} timeout "$S" "$B" -m "$M" -ngl 99 -p 512 -n 128 -r 50 || true ;;
  *) echo "cpu, gpu0 or gpu1"; exit 1 ;;
esac
echo "$W finished without a restart; log: $L"; tail -1 "$L"
