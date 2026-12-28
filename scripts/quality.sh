#!/usr/bin/env bash
# quality.sh LABEL [engine options]   how far the model's predictions are from the full-precision model: 5,100 fixed text positions
# Works like the benchmarks (own server process, no clock cap: see scripts/README.md). About 7 minutes; CHUNKS=100 for a stricter test.
# Results: $DEEPSEEK_ROOT/quality/LABEL/rows.tsv. Compare runs row by row with: quality_compare.py BASELINE LABEL...
# Needs the public reference file (6.6 GB), fetched on the first run. It was made from release 1017, not 1214, so only
# differences between two runs mean something, not the absolute numbers.
set -euo pipefail
D=$(dirname "$(readlink -f "$0")"); . "$D/config.sh"; LB=$1; shift; Q=$DEEPSEEK_ROOT/quality; REF=$DEEPSEEK_ROOT/kld/dsv41-bf16-base.kld
export LD_LIBRARY_PATH=$CUDA_HOME/lib64
if [ ! -f "$REF" ]; then
  mkdir -p "$(dirname "$REF")"; URL=https://huggingface.co/datasets/jesdga/basalt-kld-bases/resolve/main
  curl -L --fail -C - -o "$REF.part" "$URL/$(basename "$REF")"
  echo "$(curl -sL "$URL/SHA256SUMS" | awk '/dsv41/{print $1}')  $REF.part" | sha256sum -c --quiet; mv "$REF.part" "$REF"
fi
if [ -n "${TURBO:-}" ]; then BASALT=$ENGINE_TURBO; set -- --route-prior "${TURBO_PRIOR:-0.1}" "$@"; fi
mkdir -p "$Q"
systemd-run --user --scope --quiet --collect --unit=deepseek-basalt --same-dir -- choom -n 800 -- nice -n 5 \
  "$BASALT/.venv/bin/python" "$BASALT/tools/ppl_gate.py" --model "$MODEL" --architecture other --engine-bin "$BASALT/bin/basalt" \
  --base "$REF" --chunks "${CHUNKS:-20}" --t 3 --progress 5 --out "$Q/$LB" \
  --gpu "$GPUS" --gpu-mode peer --kv fp8 --ple-io direct --max-context 8192 --ram-reserve-mib "$RAM_RESERVE" "${TUNED[@]}" "$@" \
  > "$Q/$LB.log" 2>&1 || { tail -5 "$Q/$LB.log"; exit 1; }
grep -E '^(PPL|KLD|same)|decode ms' "$Q/$LB.log"
