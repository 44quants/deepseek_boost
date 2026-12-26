#!/usr/bin/env bash
# compare.sh: runs sweep.sh for each line on stdin: "LABEL ENV=.. ENV=.. | extra basalt args", one short summary each
D=$(cd "$(dirname "$0")" && pwd); . "$D/config.sh"
while IFS='|' read -r head args; do
  set -- $head; label=$1; shift
  [ -n "$label" ] || continue
  env BASALT_STEP_TIMES=1 "$@" timeout 280 "$D/sweep.sh" "$label" $args > "$LOGS/cmp-$label.txt" 2>&1 < /dev/null
  echo "=== $label $* $args"
  grep -E "^\{|decode|DIED" "$LOGS/cmp-$label.txt" | grep -v warmup | grep -oE "'test': '[a-z]*'|'tps': [0-9.]*|decode [0-9.]* tok/s|DIED" | tr '\n' ' '; echo
  E=$(ls -t $HOME/.cache/basalt/*/engine.log | head -1); grep steptimes "$E" | tail -"${LINES_T:-2}" | cut -d' ' -f5- | cut -c1-230
done
