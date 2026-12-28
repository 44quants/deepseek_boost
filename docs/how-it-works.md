# How it works

## Why DeepSeek is slow on this computer

DeepSeek-V4.1-Flash is a mixture-of-experts model. Each of its 40 layers has 384 experts, and each token uses 6 of them per
layer. The model does not fit in the GPUs, or even in GPUs and RAM together, so the speed depends on where the needed experts
are:

| Place | Size here | Speed |
|---|---|---|
| GPU memory | 2x 24 GB | Fastest |
| RAM | 62 GiB | An expert is computed by the CPU (about 0.6 ms each) or copied to a GPU over PCIe |
| SSD | the rest | About 2.5 ms to read one expert |

The old llama.cpp setup had 214 GB of experts (3-bit), about 15 MB each, and reached 3.8 tok/s. It would have needed about ten
times more speed from the same hardware. Three things together gave that:

1. **Smaller experts.** The STQ format stores them in 1.75 bits per weight on average: 111.4 GiB in total, 7.4 MiB each.
2. **A better engine.** Basalt keeps the most used experts on the GPUs, spreads the rest over the second GPU, the CPU and the
   SSD, and uses DeepSeek's own small drafting model (DSpark). The drafter guesses the next few tokens and the big model checks
   them together, so one step gives about 2-5 tokens.
3. **Our patch**, which wastes less memory and keeps the right experts on the GPUs.

The Engram table (about 150 GiB, a lookup memory that is part of the model) stays on the SSD and is read row by row. It uses no
RAM (`--ple-io direct`).

## Where everything is while it runs (1.75-bit, default settings)

| Place | Contents |
|---|---|
| Main card (GPU 1) | Attention and other dense weights 8.3 GiB, drafter 2.4 GiB, conversation memory, about 37 experts per layer (11.4 GiB) |
| Second card (GPU 0) | About 71 experts per layer; also the desktop |
| RAM | About 151 experts per layer (44.9 GiB, locked) |
| SSD | Everything else, about 160 experts per layer; read when needed |

## What the patch changes

File: `patches/basalt-3090-final.patch`, for Basalt-Ampere commit `3c7a824a8`. Most of our change is in
`src/core/expert_tier*.cpp`. It is active only when some experts have to stay on the SSD, the model uses mixed expert sizes, and
there is a second card in `peer` mode.

| Change | Switch | Effect |
|---|---|---|
| **Exact-size places.** With experts on the SSD, the original engine gives every expert a place as big as the largest one (9.7 MiB, while the average expert is 7.4). The patch sizes each place to its expert. Six places per layer stay full-size, so a big expert always fits somewhere | `BASALT_TIGHT_SPILL=1` | 67 instead of 54 experts per layer on the second card, 136 instead of 110 in RAM |
| **No double copies.** When RAM needs room, it first drops experts that the main card also holds | same | More different experts in fast memory |
| **PCIe copies.** RAM experts can be computed on the GPU through a small side buffer that pushes nothing else out. The original turns this off as soon as anything is on the SSD (upstream issue #4192) | `BASALT_SPILL_FETCH=1` | Less waiting for the CPU |
| **Both cards adapt.** The most used expert that is not on a GPU changes places with the least used one on either card, through one spare RAM place: at most one swap per layer per step. The original keeps the second card fixed in this situation | same as the first | The largest gain; see below |
| **Tuning.** How quickly old use is forgotten, and how much more an expert must be used to get in | `BASALT_HALF_LIFE=128`, `BASALT_ADMIT_MARGIN=1` | Small |
| **Replacement matrices.** Takes single matrices from a small extra file; this is how the uncensored versions run ([uncensored.md](uncensored.md)) | `BASALT_TENSOR_EDITS=FILE` | None without the file |

From upstream Basalt, taken into the same patch:

| Commit | What it adds |
|---|---|
| `0606a2949` | The lower bit rates (types 213-216) that the 1.55-bit model needs |
| `567fcf8e0` | Faster CPU code for 2-8 tokens at once |
| `468552bf6` | CPU code that decodes 16 values at a time instead of 8. It conflicted in one file, `stq_pair_avx2.cpp`, because the fork has no W18 format; it was merged by hand without W18 |

Except for replacement matrices, none of this changes the model's numbers. It only changes where experts are kept and how they are read.

### Diagnostic switches

| Switch | Use |
|---|---|
| `BASALT_STEP_TIMES=1` | Writes the average time of each part of a step to the engine log |
| `BASALT_TIER_VERIFY=40` | Every 40 steps, compares 400 random experts in GPU and RAM with the file, byte by byte. Slow |
| `BASALT_ROUTE_DUMP=FILE` | Records which experts each step uses, for `tools/cache-sim` |

## Engine options we use

| Option | Why |
|---|---|
| `--gpu 1,0 --gpu-mode peer` | Card 1 runs the model, card 0 computes the experts it holds. `split` was 4 tok/s |
| `--kv fp8` | 8-bit conversation memory |
| `--ple-io direct` | The Engram table stays on the SSD |
| `--resident-budget-gib 45` | RAM for experts |
| `--ram-reserve-mib 2048` | RAM left alone for the rest of the system |
| `--pool-workers 12` | CPU threads for experts |
| `--peer-reserve-mib 300` | Free memory kept on the second card |
| `--conversation-cache-dir`, `--conversation-cache-disk-mib 8192` | Saved prompts, see below. Only with `deepseek.sh` |
| `--conversation-cache-disk-min-tokens 256`, `--prompt-cache-root 256` | Saves short prompts too; the defaults are 8,192 and 2,048 tokens |

`serve-basalt.sh` also runs the server in its own systemd unit with a lower priority and marks it as the first program to stop
if memory runs out. Unlike llama.cpp's file cache, Basalt's RAM is locked: the system cannot take it back while the model runs.

## Saved prompts

Reading a prompt fills the model's conversation memory: its notes about every token so far. Those notes depend only on the text, so the same
beginning always gives the same notes. Basalt can write them to disk and load them back, but does not do so by default.

- **It is small and fast.** 11,269 tokens take about 20 MB and were loaded in 8 milliseconds. Reading them takes about 45 s.
- **It works from checkpoints.** The engine saves the state at the end of the system prompt and of the last turns. A new prompt must be the same up
  to a checkpoint. OpenCode puts the date and the folder near the end of its system prompt, so one changed word there means reading everything
  again, although about 98% of the text is the same.
- **It is written when the engine closes properly.** `deepseek.sh stop` therefore asks only the Python server to stop (the process whose parent is
  outside the systemd unit). The server tells the engine to finish, which saves first, in about 40 ms. `systemctl stop` signals both at once,
  and nothing is saved.
- **Each model has its own files**, because the notes of one model are wrong for another. The engine recognises a model by its `.basalt` file and
  does not look at `BASALT_TENSOR_EDITS`. The uncensored versions use the same file, so `serve-basalt.sh` gives each of them its own folder.

What is left of the 7.3 s: about 3 s to read the end of the title request, 4 s to write the title, and under 1 s for the question. How it was
measured and what to do about it: [setup.md](setup.md#saved-prompts).

## Where the time goes now

From the 1.75-bit run with the final settings (`results/logs/engine-steptimes-and-placement.log`). One step takes 81-108 ms and
gives 3-4 tokens.

| Part | Time per step |
|---|---|
| Waiting for the CPU's experts | 29-38 ms |
| Reading experts from the SSD | 22-28 ms |
| Waiting for the GPU to say which experts it needs | about 19 ms |
| Other measured parts | about 5 ms |
| Not measured separately | 7-18 ms |

So the next gain had to come from needing fewer experts from the CPU and the SSD. That is what [turbo](turbo.md) does.

## Quality

- The 1.75-bit model's author compares it with a reference version of the model: it picks the same next word 93.4% of the time
  on their general test and is weakest on rare trivia. The 1.55-bit model gets 92.95% on the same test, but is clearly weaker in
  Chinese, Japanese, Korean, Spanish, French and Russian. Polish is not listed. These are the author's numbers, not ours.
- In our tests both got 12/12 on coding, maths and physics tasks. The tasks were too easy to show a difference.
- On the 120 questions of quant_sieve the 1.75-bit model scored 98.2 and the 1.55-bit one 96.2 (agentic coding 100 and 100, English 99 and 98,
  Polish 97 and 94). The task `kiln` was repeated with a longer time limit. The 14 open questions were repeated after their grading was corrected, and judged by
  Claude Opus 5.6 without the model names. A second run moves the score by up to a point.
- The old 3-bit llama.cpp model did not take the same 12 tasks, so we cannot say which is smarter.
- Integrity: 13,219 expert copies in GPU and RAM were compared with the file after more than 53,000 swaps, with no difference.
