# The power cuts

**Rule: never run this model without the GPU clock cap, not even for a single chat or agent.** `deepseek-fast-basalt start` (`scripts/deepseek.sh`) sets it at the first start after a boot.
Later starts need no password: the script remembers in which boot it set the cap. Remove the cap only with `deepseek-fast-basalt uncap`,
otherwise the script does not know that it is gone. For tuning the power supply (below), `deepseek-fast-basalt start turbo nocap` starts
without the cap: it warns, asks you to type "yes", and leaves the clocks as they are. Started without a terminal and with no cap set, it refuses to start.

```bash
sudo nvidia-smi -lgc 210,1400     # cap both cards at 1400 MHz; gone after a reboot
deepseek-fast-basalt uncap        # remove the cap (runs: sudo nvidia-smi -rgc)
```

The benchmark scripts do **not** set the cap. After a reboot, run the first command before any benchmark.

## What happened

2026-12-26, under heavy load:

| Time | Event |
|---|---|
| about 21:18 | The PC switched off instantly during a benchmark (both GPUs and the CPU busy) |
| 21:19 | On again. Limits set: 250 W per GPU (`-pl 250`), 150 W for the CPU |
| 22:16 | Switched off again, just as instantly. The last power reading was written at 22:16:17 |
| later | Clock cap set. More than an hour of repeated heavy runs, **no further cut** |

Last recorded values before the second cut (`results/logs/power-crash-2216.csv`):

| | Value |
|---|---|
| GPU 0 / GPU 1 | 187 W / 210 W |
| GPU temperatures | 58 / 49 °C |
| CPU | 65 °C, 4.9 GHz |
| System logs | No errors |

With the cap, both GPUs together drew at most 339 W (about 275 W on average) and the CPU reached 76 °C.

**2026-12-31, under light load:** we tried whether one agent, with one request at a time, can do without the cap. It can't. The PC switched off at
02:15, eight minutes after the start, again instantly and with no errors in the system logs. In the first minute both GPUs together had drawn up to
445 W; the later readings are lost. So the cap is not only for benchmarks.

## The likely cause (not proven)

The power supply is a be quiet! Dark Power Pro P11 1000 W, six years old. It is not one 1000 W output: its 12 V supply is
[split into four rails of 32, 32, 40 and 40 A](https://techpowerup.com/review/be-quiet-dark-power-pro-11-1000w/2.html), about
384-480 W each. Overloading a single rail can switch everything off.

RTX 3090 cards draw very short spikes far above their average;
[about 570 W for a millisecond](https://forums.tomshardware.com/threads/3090-power-spikes.3701780) has been reported. This model
starts and stops both GPUs and the CPU many times per second, which is harder on a power supply than a steady load.

That explains why the power limit did not help (`-pl` reacts too slowly) and why the clock cap did: a lower clock also lowers
the voltage and the spikes. Other causes are still possible: ageing of the supply, a cable, or the PCIe riser that one of the
cards uses. The cards also run with [gpu-unlock](https://github.com/Zagitta/gpu-unlock), which lets them do FP16/BF16 matrix maths
at full speed. It was active during the first two cuts and may make the spikes higher; this was not tested.

## To do: join the power supply's rails

**Status: not done yet.** This may let the cards run without the clock cap. It is not certain, because the cause is not proven.

The Dark Power Pro 11 came with an "overclocking key" that
[joins its four 12 V rails into one](https://techpowerup.com/review/be-quiet-dark-power-pro-11-1000w/2.html). There are two parts, and one is enough:
a **switch** to mount at the back of the case, or a small **jumper wire** that joins the rails permanently. Both go into the connector marked
"Overclocking Key" on the power supply. If the part is lost, ask be quiet! for one; do not bridge the contacts yourself.

### 1. Hardware

- [ ] Finish running tests, shut the PC down, switch the power supply off at the back and unplug it.
- [ ] Plug in the jumper or the switch. be quiet! says to change this [only while the power supply is off](https://manualmachine.com/bequietl/darkpowerpro11850watx24/7653061-user-manual).
- [ ] Give **each 3090 its own separate cables** from the power supply, one per 8-pin plug where possible, not one cable with two plugs. This matters
      more with joined rails: the supply then no longer limits each group of cables separately.
- [ ] Check that every plug is fully in, also on the riser of the second card.
- [ ] Power on. With the switch, make sure it is set to one rail.

### 2. Test in small steps

The PC may still switch off, so save your work and close everything first. Do not use `deepseek-fast-basalt start` for these tests, because it sets the
cap to 1400 again. `varied.sh` starts its own server and does not touch the clocks. It takes about 4 minutes and saves the power readings.

```bash
cd /path/to/deepseek_boost
sudo nvidia-smi -lgc 210,1400 && scripts/varied.sh psu-1400      # the control: must behave as before
sudo nvidia-smi -lgc 210,1600 && scripts/varied.sh psu-1600
sudo nvidia-smi -lgc 210,1800 && scripts/varied.sh psu-1800
sudo nvidia-smi -rgc          && scripts/varied.sh psu-nocap     # no cap at all
```

- [ ] Compare the speeds. The model often waits for the CPU and the SSD, so the gain may be small. If it is, keep the cap: less heat, noise and risk.
- [ ] If no cap is clearly faster, repeat the last line for at least an hour in total. The first cuts did not come at once, so one good run proves
      nothing.
- [ ] Then try real use, with your work saved: `deepseek-fast-basalt uncap`, then `deepseek-fast-basalt start turbo nocap`.
- [ ] Afterwards set the cap again with `sudo nvidia-smi -lgc 210,1400`, until the hour without a cap has passed.

**If it switches off again:** the last seconds are in `$DEEPSEEK_ROOT/logs/power-psu-*.csv`. Go back to 1400 MHz, which has held so far, and suspect
the cables, the riser or the supply's age.

**If it holds:** write the result here, and use `SKIP_CLOCK_CAP=1` or change the cap in `scripts/deepseek.sh`.

`scripts/isolate-load.sh cpu|gpu0|gpu1` loads one part at a time, to find which one triggers a cut. It has never been run, and
the CPU part needs `stress-ng`.

## Optional: set the cap at every boot

Not tested here. Save as `/etc/systemd/system/gpu-clock-cap.service`, then `sudo systemctl enable --now gpu-clock-cap`:

```ini
[Unit]
Description=Cap GPU clocks at 1400 MHz

[Service]
Type=oneshot
ExecStart=/usr/bin/nvidia-smi -lgc 210,1400

[Install]
WantedBy=multi-user.target
```

After that, `SKIP_CLOCK_CAP=1 deepseek-fast-basalt start` starts without asking for the password. The cap also slows down other GPU
programs, including games.
