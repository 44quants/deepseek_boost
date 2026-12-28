# Turbo: about 1.6 times faster

```bash
deepseek-fast-basalt start turbo                    # also: start turbo uncensored, start turbo small
TURBO_SKIP=3 deepseek-fast-basalt start turbo       # a little faster still, with a small loss of quality
```

Without the word `turbo` nothing changed: the same engine, the same settings and the same answers as before.

## Results (2026-12-28, 1.75-bit model, clock cap on)

| Test | Normal | **Turbo** | Turbo, `TURBO_SKIP=3` |
|---|---|---|---|
| 16 different prompts, each asked once | 26.5 tok/s | **42.3** | 46.3 |
| 12 coding, maths and physics tasks | 43.1 tok/s, 12/12 | **68.4, 12/12** | 73.2, 12/12 |
| The same with thinking on | 37.6 tok/s, 12/12 (26 December) | **56.7, 12/12** | 65.6, 12/12 |
| Divergence from the full-precision model | 0.3263 | **0.3290** (no measurable change) | 0.3329 (small, but measurable) |
| Same next word as the full-precision model | 85.02% | **85.06%** | 85.06% |
| 120 questions of quant_sieve: score | 98.2 | **97.2** (no measurable difference, see below) | not run |
| The same: answering time | 104 min | **67 min** | not run |

For scale: the 1.55-bit model has a divergence of 0.4456 and picks the same word 81.55% of the time.

**quant_sieve:** both modes solved all 12 coding-agent tasks and every other question with a fixed answer. Only the 14 open questions (Polish letters,
translations, summaries), judged by Claude Opus 5.6, differ. They were asked twice: with the first answers turbo scored 98.0 and normal mode 97.8, with the second
ones 97.2 and 98.2. So a difference of one point is chance. The second answers were judged without the model names and count in the table. Turbo also wrote 16% fewer
tokens (144 against 171 thousand), mostly in one task, which is part of the time saved and may differ in another run.

**With `uncensored`** it is as fast, but it got stuck in a loop on one question in 2 of 8 tries: [uncensored.md](uncensored.md#together-with-turbo-2026-12-28).

**With the 1.55-bit model** (`start small turbo`): 39.0 tok/s on the same 16 prompts, asked once (`varied-v155-turbo`). Another program was working on the computer
during this test, so the real speed may be higher and the comparison with the 1.75-bit model (42.3) is open. To be measured again. Its quality with turbo was not
tested, and `start small turbo uncensored` was not tested at all.

**Not tested:** long agent sessions in OpenCode, and Blender. The divergence test uses English encyclopedia text only.

## How it works

For every token and layer the model scores 384 experts and uses the best 6. Often the sixth and the seventh are almost equal. If one of them is
already on a GPU and the other has to come from the RAM or the SSD, turbo takes the one on the GPU. It adds 0.1 to the scores of the experts
that a GPU holds; the scores run from about 0.5 to 3. The model file stays the same.

This is an engine option, `--route-prior 0.1`, that is off by default because it changes the output. So the same question can get a
differently worded answer. Reading prompts is not affected: only writing gets faster.

`TURBO_SKIP=3` also leaves out an expert if it is only on the SSD and is among the three least important of the six. The engine's own version of
this option skips experts in the RAM too, which costs more quality; the restriction to the SSD is our change (`BASALT_TAIL_FILE_ONLY=1`).

## What was compared

Speed is the time of one step in the quality test. Divergence is the difference from "normal", with the 95% range.

| Setting | Speed | Extra divergence |
|---|---|---|
| **Prefer GPU experts, 0.1 (turbo)** | 1.56x | +0.003 (-0.002 to +0.008) |
| + skip the least important one of six | 1.63x | +0.002 (-0.003 to +0.007), but the same word 0.5 points less often |
| + skip the two least important | 1.60x | +0.009 (+0.003 to +0.014) |
| **+ skip the three least important, only from the SSD (`TURBO_SKIP=3`)** | 1.94x | +0.007 (+0.003 to +0.010) |
| + skip the three least important, always | 2.18x | +0.018 (+0.010 to +0.027) |
| The 1.55-bit model instead | 0.94x | +0.119 (+0.087 to +0.157) |

- **An idea that failed:** a smaller bonus of 0.05 for experts in the RAM, so that the SSD is avoided first. It was slower than turbo
  (30.8 against 32.6 tok/s in a short test), because it gave the CPU more work. Removed.
- **The newer engine alone** gave 24.4 instead of 22.9 tok/s in one short test. That is too small and too short a test to be sure.

To judge another setting: `scripts/quality.sh LABEL [engine options]`, then `scripts/quality_compare.py BASELINE LABEL`.

## Why not 300 tokens per second

The goal was 10 times the speed. This computer cannot do that with this model:

- **Step time.** The logged steps fit this formula with a typical error of 1.7 ms (`tools/limits/steptime.py`):
  25.6 ms + 2.4 per token checked + 0.58 per expert on the CPU + 1.6 per expert from the SSD. With no waiting for experts at all, a step still
  takes about 33 ms, half of the usual 67 in that log. 300 tok/s would need 6-10 ms.
- **Better placement.** Even a cache that knows the future would still miss 42 experts per step on the GPUs, against 89 now
  (`tools/limits/clairvoyant.py`).
- **More RAM.** The formula gives only 10-20% for 128 GB. Earlier versions of these documents called it the largest possible gain; that was wrong.
- **Longer drafts.** Checking the tokens of 8 steps at once needs 1,581 different experts instead of 425, and every wrong guess is wasted work.
- **A second SSD.** All SSDs share one link to the processor, and the current one already fills it.

What others report for one user: [140 tok/s](https://github.com/jwillberg/deepseek-v4.1-flash-1214-rtxpro6000-basalt) on a 96 GB RTX PRO 6000 with 512 GB of
RAM, and at most [96 tok/s](https://www.onprem.ai/en/ai-llm-models/deepseek-v4.1-flash/) on four of those cards with another engine.

**Tokens per second are not everything.** In quant_sieve DeepSeek at 32 tok/s finished the 120 questions in 104 minutes (turbo: 67), and qwen3.8:27b at 101 tok/s
needed 155, because it wrote three times as many tokens. For easy questions, thinking off saves more time than turbo: the 12 tasks took
146 s without thinking and 352 s with it, and both runs got 12/12.

## The engine

Turbo uses a second engine folder, `$DEEPSEEK_ROOT/engine-next`: Basalt-Ampere commit `fb32b5bcd` (27 December) with
`patches/basalt-3090-turbo.patch`. That is the same patch as before, moved to the newer version, plus the SSD-only skip.
`scripts/setup.sh engine-turbo` builds it. Turbo keeps its saved prompts in its own folders, so the first OpenCode chat with it reads
its instructions once more.

Since 27 December the original Basalt has its own versions of two of our changes (exact-size RAM places, and PCIe copies while the SSD is in use).
When they reach Basalt-Ampere, test whether our patch is still needed.

To remove turbo: delete `engine-next`, `conversations*-turbo`, `kld` and `quality` in `$DEEPSEEK_ROOT`.
