# deepseek_boost

**Run DeepSeek-V4.1-Flash, a 748-billion-parameter model, at home: two RTX 3090s, 62 GB of RAM and a fast SSD.**

It writes about **27 tokens per second** on mixed text, or about **42 with [turbo](docs/turbo.md)**, with all 384 experts per layer in place.
Everything runs on your own computer, behind an OpenAI-compatible API.

This repository has the engine patch, scripts to install and run it, and every measurement, including what didn't work. It builds on
[Basalt-Ampere](https://github.com/dunkman/Basalt-Ampere), an open-source inference engine, and a 1.75-bit model from
[florian862-art](https://huggingface.co/florian862-art/DeepSeek-V4.1-Flash-1214-STQ-Basalt).

> **Before you start**
> - **Measured on one computer only.** Yours will differ, see [other computers](docs/setup.md#6-another-computer).
> - **It loads the power supply hard.** This PC switched off three times without a cap on the GPU clocks. The start script sets the cap, the benchmark
>   scripts don't: read [power-cuts.md](docs/power-cuts.md) first.
> - **The cards ran with [gpu-unlock](https://github.com/Zagitta/gpu-unlock)** in all measurements. It isn't required, but without it long prompts may
>   be read more slowly.

## What you need

| | |
|---|---|
| Graphics cards | Two RTX 30-series cards with 24 GB each |
| Memory | 64 GB, of which about 51 GB must be free at the start |
| Disk | NVMe SSD, about 3.5 GB/s, with 300 GB free for each model |
| System | Linux with systemd, the NVIDIA driver and CUDA. Tested on Arch Linux |

## Quick start

```bash
git clone https://github.com/44quants/deepseek_boost.git && cd deepseek_boost
export DEEPSEEK_ROOT=/path/on/fast/nvme      # add this line to your shell profile, too

scripts/setup.sh engine test                 # clone, patch and build the engine, about 4 minutes
scripts/setup.sh model                       # download the model, 300 GB
scripts/deepseek.sh start                    # http://127.0.0.1:8080/v1
```

The packages to install first, a check that it works, and the settings are in **[docs/setup.md](docs/setup.md)**.

## Results (2026-12-26 and 27)

| Test | llama.cpp, 3-bit | **1.75-bit (default)** | 1.55-bit (`small`) |
|---|---|---|---|
| 12 coding, maths and physics tasks | not run | **42.5 tok/s, 12/12 correct** | 45.8 tok/s, 12/12 correct |
| The same with thinking on | not run | **37.6 tok/s, 12/12 correct** | not run |
| 16 different prompts, each asked once | not run | **27.6-28.3 tok/s** | 29.4 tok/s |
| 5 short questions | 3.8 tok/s | not comparable | not comparable |

The llama.cpp column is where this project started. It used other prompts and a 3-bit model, so the two speeds show the way travelled, not an exact factor.

| | llama.cpp, 3-bit | **1.75-bit (default)** | 1.55-bit (`small`) |
|---|---|---|---|
| 120 questions of [quant_sieve](https://github.com/44quants/quant_sieve) (coding agents, logic, English, Polish) | not run | **98.2 of 100** | 96.5 |
| First word of a new OpenCode chat, with [saved prompts](docs/setup.md#saved-prompts) | not run | **7.3 s** (70 s without) | not run |

In quant_sieve DeepSeek solved every coding-agent task. For the longest one, `kiln`, the first limit of 15 minutes was too short; with 60 minutes
the 1.75-bit model needed 20 and the 1.55-bit one 36. The best Ollama model tested there, qwen3.8:27b, scored 92.4 and is about three times faster.

**Turbo (2026-12-28):** 42.3 tok/s on the 16 prompts and 68.4 on the 12 tasks (12/12 correct). The strict quality test shows a very small loss, 36 times smaller than that of the 1.55-bit model. The 120 questions of
quant_sieve took 67 instead of 104 minutes, with the same quality (97.2, a difference within chance): [docs/turbo.md](docs/turbo.md).
With turbo the 1.55-bit model is not faster than the 1.75-bit one (39-40 against 40-42 tok/s) and still less accurate, so use `start turbo` without `small`.

By kind of text (1.75-bit, same 16 prompts, without turbo): code 30, reasoning 33-35, English prose 26-27, Polish 24 tok/s.

## Daily use

```bash
deepseek-fast-basalt start          # 1.75-bit model, http://127.0.0.1:8080/v1, ready in about 35 s
deepseek-fast-basalt start small    # 1.55-bit model
deepseek-fast-basalt start turbo    # 1.75-bit, about 1.6 times faster; the choice of experts is slightly approximate
deepseek-fast-basalt start uncensored          # 1.75-bit, does not refuse requests; same speed
deepseek-fast-basalt start turbo uncensored    # both; the words can be combined freely, also with small
deepseek-fast-basalt status         # also: restart, log, help
deepseek-fast-basalt stop
```

It runs in the background, so the terminal can be closed. For the short name, link the script once:
`ln -s "$PWD/scripts/deepseek.sh" ~/.local/bin/deepseek-fast-basalt`

- The first start after a boot asks for the sudo password to **cap the GPU clocks at 1400 MHz**. Do not skip this: the PC lost power three times without
  the cap, once with a single agent. See [docs/power-cuts.md](docs/power-cuts.md).
- It needs about 51 GB of free RAM and nearly fills both cards, so stop other GPU programs (Ollama models) first.
- In OpenCode choose `deepseek-local/deepseek-v41-flash`. OpenCode sends about 11,000 tokens of instructions with
  every new chat. The first chat of the day in a folder takes about a minute to answer; after that a new chat starts answering in
  about 7 seconds, also after a restart ([saved prompts](docs/setup.md#saved-prompts)). Later messages take 1-5 seconds.

## Documentation

| File | Contents |
|---|---|
| [docs/setup.md](docs/setup.md) | From an empty disk to a running model, on this or another computer; OpenCode; problems and fixes |
| [docs/how-it-works.md](docs/how-it-works.md) | Why it was slow, how Basalt works, what the patch changes, every setting |
| [docs/turbo.md](docs/turbo.md) | The faster mode: results, how it works, what was compared, why 300 tok/s is out of reach here |
| [docs/uncensored.md](docs/uncensored.md) | The uncensored versions: how to install and switch them, how they run here without downloading a whole model, what we did and measured, how to add another |
| [docs/experiments.md](docs/experiments.md) | Everything that was tried, with numbers: what worked, what did not, mistakes, open ideas |
| [docs/blender.md](docs/blender.md) | Let the model build things in Blender: installation, use, safety, what was measured |
| [docs/power-cuts.md](docs/power-cuts.md) | The power cuts, the evidence, the clock cap, the power supply |

## Folders

| Folder | Contents |
|---|---|
| `scripts/` | Installation, daily use and benchmarks. Every script is described in [scripts/README.md](scripts/README.md) |
| `patches/` | `basalt-3090-final.patch` is the one in use, `basalt-3090-turbo.patch` the one for turbo. `tight-spill.patch` is only our own change, without the upstream commits |
| `results/` | Answers and speeds of the benchmarks as JSON (without the answers of the refusal test); `results/logs/` has engine logs and power recordings |
| `tools/cache-sim/` | Recorded expert lookups and a simulator that replays them against cache policies |
| `tools/limits/` | Two calculations behind [docs/turbo.md](docs/turbo.md): the time of a step, and the best possible placement of experts |
| `examples/blender-ai/` | OpenCode settings and working rules for a Blender project folder |
| `archive/` | The start script of the rejected pruned model |

The models (300 GB and 287 GB) and the built engine are not in the repository; `scripts/setup.sh` fetches and builds them.

## Credits

The engine is [Basalt](https://github.com/jesdga95/basalt) (MIT) and its RTX 30-series fork
[Basalt-Ampere](https://github.com/dunkman/Basalt-Ampere). The patch contains code from both, under their MIT licence,
including three upstream commits. Two of its ideas were described first in upstream issues
[#4192](https://github.com/jesdga95/basalt/issues/4192) and [#2978](https://github.com/jesdga95/basalt/issues/2978).

## Support

This is a personal project, and **support is best effort**: I read issues when I have time, and can't promise answers, fixes or dates. Results from
other computers, bug reports and pull requests are welcome.

It comes without any warranty. It puts a heavy load on graphics cards and power supplies, so you use it at your own risk. The project isn't
affiliated with DeepSeek, NVIDIA or the Basalt authors.

## Licence

[MIT](LICENSE), Copyright (c) 2026 Krzysztof Suchcicki, the same licence as Basalt, so that its authors can use the patches.
Notices for the included code: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Part of [44quants](https://github.com/44quants).
