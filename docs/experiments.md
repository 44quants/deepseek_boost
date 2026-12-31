# What was tried

All of this was done on 2026-12-26 and 27 on the computer described in [setup.md](setup.md). "Decode" is the speed of writing the
answer, without reading the prompt.

## Summary

| Step | Decode | Verdict |
|---|---|---|
| llama.cpp, 3-bit `UD-IQ3_XXS` (starting point) | 3.8 tok/s | Correct answers, too slow |
| llama.cpp, pruned model K128A (128 of 384 experts) | 59.6 tok/s | **Broken answers, rejected** |
| Basalt, unmodified, 1.75-bit | 15 | Good answers |
| + more RAM for experts | 18 | Kept |
| + exact-size places, no double copies | 20 | Kept |
| + PCIe copies and swaps on the main card | 22-23 | Kept |
| + swaps on both cards | 25 | Kept |
| + GPU clock cap (against power cuts), 16 fresh prompts | 26.5 | Kept; stricter test than the rows above |
| + newer CPU code, 45 GiB of RAM, tuned swapping | 27.6-28.3 | **Default** |
| The same with the 1.55-bit model | 29.4 | Optional; with turbo it is not faster than the 1.75-bit one ([turbo.md](turbo.md#with-the-155-bit-model)) |

## How speed was measured, and one trap

- **`varied.sh`** is the honest test: a fresh server, 16 different prompts (6 code, 4 Polish, 3 English, 2 reasoning, 1 agent),
  each asked once, up to 400 tokens each.
- **`sweep.sh` / `compare.sh`** ask 2-3 prompts twice and measure the second time. They were useful for comparing changes quickly.
- **The trap:** the engine moves the experts it just used onto the GPUs, so repeating a prompt makes it look much faster. One
  code prompt gave 31.7 tok/s the first time and 49.8 the second. Do not quote numbers from repeated prompts.
- Very short answers right after the start are slower too: with 50 tokens per answer the same setup gave 18 tok/s.
- A background download was using the same SSD during the Basalt runs up to 24.8 tok/s, so those are a little too low.
- The GPUs' tensor-core unlock was active in all runs; see [setup.md](setup.md#6-another-computer).
- `bench_hard.py` runs 12 tasks with checkable answers at temperature 0. Code is executed in a sandbox against tests.

## 1. Research: which routes exist

| Route | Finding | Decision |
|---|---|---|
| Tuning llama.cpp further | Already tuned before (2.65-3.1 tok/s at long contexts). By estimate, a smaller unpruned model might double it | Too slow |
| [dsx](https://github.com/lxe/dsx) (Rust, made for 2x 3090) | Reports 30-40+ tok/s, but with **128 GB RAM** | Not possible here |
| Magnitude | News reports of about 12 tok/s on one 3090 with 64 GB | Too slow |
| Pruned models (REAP and similar) | Small enough for the GPUs; authors and users report loops and lost knowledge | One was tested: K128A |
| `7catdev` EXL3 1.55-bit model | Withdrawn by its author because of poor quality | Not used |
| Basalt with a 1.75-bit STQ model | On others' PCs with 62-64 GB RAM: 16-21 tok/s (2x 5060 Ti, [#4860](https://github.com/jesdga95/basalt/issues/4860)), 31-37 on chat and prose (RTX 5090, patched, [#4192](https://github.com/jesdga95/basalt/issues/4192)) | **Chosen** |
| Q4 | About 2.3 times the bytes of 1.75-bit, so most experts would come from the SSD. Estimate: 3-5 tok/s | Not tried |

Basalt-Ampere is the Basalt fork for RTX 30-series cards.

## 2. The pruned model K128A: fast and useless

`wmcyywq/K128A-DeepSeek-V4.1-Flash-1214-Uncensored-GSQ-RCO-IQ1_M-Expert-Pruned-GGUF` (44 GB) keeps 128 of 384 experts, so it fits
in the two GPUs. It used the Engram table of the existing 3-bit download through llama.cpp's `--ple` option.

It ran at 59.6 tok/s, but only 2 of 7 checks passed: it called element 74 "helium", wrote broken Polish and repeated the same
lines endlessly in code and prose. The 3-bit model passed the same maths, logic, fact, Polish and JSON checks with the same
llama.cpp and Engram table, so the pruning is to blame. Start script: `archive/serve-k128a.sh`. The model was deleted.

**Lesson:** always read the answers. An early version of the checks scored this model 4 of 7, because it did not notice loops.

## 3. Basalt before the patch

| Label in `results/` | Settings | Decode (code / prose) |
|---|---|---|
| `basalt-175-peer-run1`, `run2` | Default RAM limits, 7 kinds of prompt | 14.9 and 15.4 |
| `split-r3` | `--gpu-mode split`, 8k context | **4.0**: no PCIe copies, 35-44% from the SSD |
| `peer-r3-8k` | 8k instead of 32k context, less RAM reserved | 14.8: a shorter context gains nothing |
| `peer-b43` | `--resident-budget-gib 43` | 17.8 (18.2 / 17.4) |
| `peer-b43-spec3` | Same, `--spec 3` (shorter drafts) | 17.3: no gain |
| `base-b42` | Budget 42, the baseline for the patch | 17.7 (18.3 / 17.1) |

The start log showed the main problem. With experts on the SSD, every place was as big as the largest expert (9.7 MiB against
7.4 on average), so about a quarter of the second card and of the RAM was wasted. Sizes in the 1.75-bit model: 10,754 of 15,360
experts are 7.07 MiB, the rest 7.6-9.71 MiB.

## 4. The patch, step by step

All with 42 GiB budget and 3 GiB RAM reserve.

| Label | Change | Decode (code / prose) |
|---|---|---|
| `tight-b42` | Exact-size places, first version | 18.2: **never became active** |
| `tight2-b42` | Second version, for a main card that only holds copies | 20.0 (20.3 / 19.8) |
| `w14`, `w19` | 14 and 19 CPU threads instead of 9 | 20.4 and 18.7: 19 is worse |
| `fetch9` | PCIe copies of RAM experts | 20.5 (24.6 / 17.5): **SSD reads went up** |
| `swap9` | Experts now change places through a spare RAM place instead of being dropped | 22.1 (24.0 / 20.5) |
| `swap12` | Same with 12 threads | 22.3 (24.6 / 20.4) |
| `swap9r` | `swap9` with 300 MiB instead of the default reserve on the second card | 22.7 (24.5 / 21.1) |
| `adapt` | The second card takes part in the swaps too; 12 threads | **24.8** (26.6 / 23.2) |
| `adapt2` | Same, other prompts | 22.7 (maths 24.5, Polish 18.1, prose 24.5) |

### Predicting changes with a simulator

`tools/cache-sim` replays 114,321 recorded lookups (2,859 steps, 16 prompts) against different policies. `python3
tools/cache-sim/sim.py` takes about a second. Experts used per step, summed over the 40 layers:

| Policy | GPU | RAM | SSD |
|---|---|---|---|
| Original places | 287 | 107 | 23.3 |
| Exact-size places | 300 | 103 | 14.3 |
| Both cards adapt | 328 | 76 | 13.6 |
| 1.55-bit model | 339 | 69 | 9.1 |

It showed that:

- letting both cards adapt was worth writing;
- one swap per layer per step is almost as good as unlimited swaps;
- the half-life and margin settings change little;
- a **start ranking made from our own prompts does not help**: on prompts it had not seen, SSD reads per step fell only from 16.2
  to 15.8 and from 14.9 to 14.5. Not used.

### Checked and left alone

- **CPU settings:** already in performance mode, no power limit.
- **CPU expert code:** already hand-tuned AVX2 and limited by computation, not memory. The later gain came from upstream's new code.

## 5. The 1.55-bit model and the final settings

The 1.55-bit model first refused to load: `no grouped expert kernels for gate/up ? (214)`. The fork did not know its lowest bit
rates. Three upstream commits were added (see [how-it-works.md](how-it-works.md)). After that the engine's accuracy test passed
with 0 failures.

| Label | Build and settings | All | Code | Reasoning | English | Polish |
|---|---|---|---|---|---|---|
| `varied-v175` | 1.75-bit, patch only, 42 GiB | 26.5 | 28.5 | 32.6 | 26.0 | 22.4 |
| `varied-v155` | 1.55-bit, + upstream commits, 42 GiB | 27.9 | 30.1 | 34.0 | 27.4 | 24.1 |
| `varied-v175-new` | 1.75-bit, + upstream commits, final settings | **27.6** | 29.6 | 33.4 | 26.4 | 24.0 |
| `varied-v155-new` | 1.55-bit, final settings | **29.4** | 31.3 | 35.0 | 29.2 | 25.3 |
| `varied-v175-t0` | As `v175-new`, temperature 0 | 28.3 | 30.8 | 35.2 | 27.0 | 24.0 |
| `varied-verify-new` | As `v175-new`, with the byte check on | 16.2 | | | | |

"Final settings" are 45 GiB budget, 2 GiB reserve, half-life 128 and margin 1. The gain of the new CPU code and of the settings
was not measured separately. The byte check compared 13,219 expert copies and found no difference.

### Quality test (`bench_hard.py`)

| Label | Correct | Decode |
|---|---|---|
| `hard-v175` | 12/12 | 42.5 tok/s |
| `hard-v155` | 12/12 | 45.8 tok/s |
| `hard-v175-think` (thinking on) | 12/12 | 37.6 tok/s |

These are faster than the mixed prompts because the drafter guesses structured text better. The old 3-bit model did not take
this test.

### Long prompts and OpenCode

| Test | First word after | Then |
|---|---|---|
| 13,775-token source file | 40 s | 24.2 tok/s |
| Follow-up question | 1.0 s | 33.0 tok/s |
| 30,954-token source files, 64k context | 71 s | 24.0 tok/s |
| Follow-up question | 1.0 s | 29.0 tok/s |
| OpenCode: fix two bugs, write and run tests | about 60 s for the first message, then 1-5 s | 20-33 tok/s |
| OpenCode: new chat after a restart, with [saved prompts](setup.md#saved-prompts) | 7.3 s | 21-35 tok/s |

The model found the planted fact in both long prompts. The whole OpenCode task took 97 seconds and was solved correctly.

**256k context (2026-12-27).** One chat that grew to 242,000 tokens (`scripts/growchat.py`, thinking off, image input on, Blender open):

| Chat length | Reading new text | Writing | Fact from the start found |
|---:|---:|---:|---|
| 51,000 | 409 tok/s | 21.1 tok/s | yes |
| 115,000 | 445 tok/s | 22.9 tok/s | yes |
| 182,000 | 341 tok/s | 26.6 tok/s | yes |
| 242,000 | 419 tok/s | 25.9 tok/s | yes |

Writing does not get slower as the chat grows, and a full chat takes only 0.24 GB. 256k and image input are therefore the defaults of `deepseek.sh` now.
The 16 mixed prompts ran at 26.4 tok/s with both on and Blender open (`varied-v175-256k-vision`), against 26.2 the same day with 32k and no images.

### A faster first answer (2026-12-27)

A new OpenCode chat took 70 s to its first word. What was tried, in this order (`results/logs/first-word-opencode.txt`):

| Idea | Result |
|---|---|
| A CUDA cache folder, which had fixed slow Ollama loads | No use here: the engine is compiled for the RTX 3090, so nothing is compiled at start |
| Loading the model faster | No room: 75 GB in 28 s is close to the 3.5 GB/s this motherboard's PCIe 3.0 slots give an SSD |
| Basalt's disk cache for prompts | Nothing was saved, because our `stop` ended the engine too early |
| The same with a proper stop | 20.5 s, or 1.7 s without OpenCode's title request |
| Also saving short prompts | **7.3 s with titles** |
| `--prompt-cache-every 2048`, for more checkpoints inside a prompt, so that another folder could reuse most of it | Refused at start: this engine has it only for another model, Qwen4 |

### Turbo (2026-12-28)

Letting the model prefer experts that a GPU already holds gave 42.3 instead of 26.5 tok/s on the 16 prompts, with a very small loss of quality (found on 2026-12-29 with a stricter test).
On the 120 questions of quant_sieve it needed 67 instead of 104 minutes, with the same quality.
All settings, the numbers and the limits of this computer: [turbo.md](turbo.md). Labels `varied-dec28-*`, `hard-dec28-*`; logs `quality-dec28.txt`,
`screen-dec28.txt` and `turbo-final-dec28.txt`.

### The uncensored versions (2026-12-27)

Two published uncensored versions run as our model plus a small file with replacement matrices. They are as fast as the normal model,
and refused none of 10 borderline requests (the normal model: 2 without and 1 with thinking). The method and the numbers are in
[uncensored.md](uncensored.md); labels `varied-v175-dec27`, `varied-unc-ou`, `varied-unc-cr`. The answers to the borderline requests are not published. On the 120 questions of quant_sieve the uncensored 1.75-bit scored 97.4 and the normal one 98.2; a second run moves such a score by up to a point.

## 6. Mistakes, so nobody repeats them

| What happened | Lesson |
|---|---|
| The options that made turbo possible were in the engine from the start and were not tried for two days | Read the engine's list of options before writing a patch |
| The fastest turbo setting looked best until the quality test showed a real loss; 12/12 on the tasks did not show it | Use `quality.sh`; the 12 tasks are too easy |
| Three instant power cuts, two of them during benchmarks | [power-cuts.md](power-cuts.md) |
| The first explanation, a simple overload, was wrong: the second cut came at about 400 W for both GPUs, with 250 W limits set | Log power to disk before drawing conclusions |
| A download paused with `kill -STOP` was treated as ended and failed after 60 GB | Let downloads run, or stop and resume them properly |
| The first simulator overflowed a 16-bit number, looped and used 50 GB of RAM until the system killed it | Limit memory for experiments: `ulimit -v` |
| The first patch version did nothing, and only the start log showed it | Check in the log that a change is active before measuring it |
| Speeds from repeated prompts looked like success | Use fresh prompts |
| The first test of saved prompts asked the same question twice, which is easier than real use | Test with another question |
| Saved prompts were first kept in one folder for all versions. The uncensored ones would have loaded notes made by the normal model; found by reading the engine's code before it happened | Ask what a cache uses to recognise its data |
| `restart` could fail with "Only 4 GiB of RAM is available", because the old engine's RAM comes back a moment later | `start` now waits up to 10 s for it |

## 7. Not done, ideas for later

- **128 GB of RAM** would remove the SSD from the loop. By the formula in [turbo.md](turbo.md#why-not-300-tokens-per-second) that gives only 10-20%, not the largest gain, as
  this document said before.
- Try a long OpenCode session with [turbo](turbo.md).
- Join the power supply's rails, then test without the clock cap: [checklist](power-cuts.md#to-do-join-the-power-supplys-rails). The cap's cost was not measured.
- Compare speed and power with the tensor-core unlock off ([power-cuts.md](power-cuts.md)).
- Upstream's faster GPU code for this format (`ac589272c`, PR #4116) is not in the patch.
- Give the 12 hard tasks to the old 3-bit model, and find harder tasks that separate the 1.75-bit and 1.55-bit models.
- Reuse saved prompts in another folder or on another day: `--prompt-cache-every` for DeepSeek in the engine, or an OpenCode plugin that moves the
  date and folder out of the system prompt.
- Offer the patch to the Basalt project. Nothing has been sent to them.

## 8. Where the raw data is

- `results/LABEL.json`: every prompt, answer and speed. `*-warmup.json` is the first pass of a `sweep.sh` run.
- `results/logs/cmp-LABEL.txt`: placement and speeds of a `sweep.sh` run. `varied-*.log`, `hard-*.log`: server logs.
- `results/logs/engine-steptimes-and-placement.log`: step times, placement and byte checks from all runs.
- `results/logs/first-word-opencode.txt`: the first-answer timings.
- `results/logs/power-*.csv`: power recordings, about four rows a second.

To repeat an older row, set the same values, for example `base-b42`:

```bash
STOCK=1 scripts/setup.sh engine          # the unpatched engine, in engine-stock
STOCK=1 RAM_RESERVE=3072 TESTS=code,prose N=400 scripts/sweep.sh base-b42 --resident-budget-gib 42
```

The middle versions of the patch (`tight2` to `swap9r`) were not kept separately.
