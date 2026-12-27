# The power cuts

**Rule: never run this model without the GPU clock cap.** `deepseek-fast-basalt start` (`scripts/deepseek.sh`) sets it at the first start after a boot.
Later starts need no password: the script remembers in which boot it set the cap. Remove the cap only with `deepseek-fast-basalt uncap`,
otherwise the script does not know that it is gone. Started without a terminal and with no cap set, it refuses to start.

```bash
sudo nvidia-smi -lgc 210,1400     # cap both cards at 1400 MHz; gone after a reboot
deepseek-fast-basalt uncap        # remove the cap (runs: sudo nvidia-smi -rgc)
```

The benchmark scripts do **not** set the cap. After a reboot, run the first command before any benchmark.

## What happened (2026-12-26)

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
at full speed. It was active during both cuts and may make the spikes higher; this was not tested.

## What should still be done

1. **Join the four rails into one** with the supply's "overclocking key" (a switch or jumper), with the PC off and unplugged.
2. **Use two separate cables per 3090**, not one cable with two plugs.
3. Then test without the cap, with saved work and `scripts/powerlog.sh FILE.csv` running.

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
