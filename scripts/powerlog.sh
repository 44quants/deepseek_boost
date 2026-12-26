#!/usr/bin/env bash
# powerlog.sh OUT.csv: GPU power/temp, CPU temp and mean clock about 4x a second, flushed to disk; stop with kill
P=$(grep -l x86_pkg_temp /sys/class/thermal/thermal_zone*/type | head -1); P=${P%type}temp
while :; do
  g=$(nvidia-smi --query-gpu=power.draw,temperature.gpu,clocks.gr --format=csv,noheader,nounits | tr '\n' ',' | tr -d ' ')
  c=$(cat /sys/devices/system/cpu/cpu[0-9]/cpufreq/scaling_cur_freq | awk '{s+=$1} END {printf "%d", s/NR/1000}')
  echo "$(date +%T.%N | cut -c1-12),$g$(($(cat "$P")/1000)),$c" >> "$1"; sync -d "$1"; sleep 0.2
done
