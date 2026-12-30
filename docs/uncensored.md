# The uncensored versions

People publish versions of DeepSeek-V4.1-Flash that no longer refuse requests. This page explains how two of them run on Basalt
with our fast experts, after downloading 2-4 GB each instead of a whole model (116-510 GB).

## How to, step by step

1. **Install the normal setup first** ([setup.md](setup.md), steps `engine` and `model` or `model-small`). The uncensored versions use its engine
   and its model file.
2. **Fetch the small files**, once. This downloads about 6 GB, checks it against your model and keeps 2.9 GB. It took under two minutes here.

   ```bash
   scripts/setup.sh uncensored
   ```

3. **Start the version you want.** Stop a running one first; `restart` takes the same words.

   | Command | Model |
   |---|---|
   | `deepseek-fast-basalt start` | 1.75-bit, normal |
   | `deepseek-fast-basalt start uncensored` | 1.75-bit, uncensored by Cloudroom |
   | `deepseek-fast-basalt start openuncensored` | 1.75-bit, uncensored by OpenUncensored |
   | `deepseek-fast-basalt start small uncensored` | 1.55-bit, uncensored by Cloudroom (`small openuncensored` works too) |

4. **Check which one runs:** `deepseek-fast-basalt status` shows a model name that ends in `-cloudroom` or `-openuncensored`. A normal model has no
   such ending.
5. **Use it as before**: same address, same OpenCode entry. Saved prompts are kept apart: each uncensored version has its own folder,
   `$DEEPSEEK_ROOT/conversations-cloudroom` or `-openuncensored`.

To remove them, delete `$DEEPSEEK_ROOT/models/uncensored/` and those folders. The normal models are not affected.

## The idea

"Uncensoring" (abliteration) finds the direction in the model's internal state that stands for "refuse this" and removes it from
the matrices that write into that state. It is a small, exact edit: `W' = W - s * B * B^T * W`, where `B` holds the directions of
a layer and `s` the strength. Nothing is trained again.

Reading the two model pages closely showed what is worth downloading:

| | [OpenUncensored](https://huggingface.co/OpenUncensored/DeepSeek-V4.1-Flash-1214-Uncensored) | [Cloudroom](https://huggingface.co/davidondrej/DeepSeek-V4.1-Flash-1214-Cloudroom-GGUF) |
|---|---|---|
| Published as | 48 safetensors files, 510 GB | GGUF files for llama.cpp, 116-306 GB each |
| Changed matrices | 62: attention output of layers 0-31, shared-expert output of layers 10-39 | 26: attention output of layers 14-39 |
| Changed experts (of 15,360) | none | none |
| Downloaded, with the originals for the check | 3.4 GB | 2.3 GB |
| Kept on disk | 1.7 GB | 1.1 GB |

The experts are what makes the model big, and what the 1.75-bit and 1.55-bit files compress. Neither edit touches them. The other
matrices are small, and our `.basalt` files keep them in DeepSeek's original 8-bit format, without any loss. So the uncensored
model is our file with 62 (or 26) matrices replaced.

## How the matrices are fetched

`scripts/fetch_uncensored.py`, started by `setup.sh uncensored`:

1. **Download only the needed bytes.** Model files begin with a table that says where each matrix is, and Hugging Face can send
   any byte range of a file. The script reads the tables, then asks for exactly the changed matrices.
2. **Check that they fit.** For OpenUncensored it also fetches DeepSeek's 62 original matrices and compares them with our model:
   all 62 were identical, byte for byte. For Cloudroom it compares layer 0, which that edit leaves alone: identical too.
3. **Convert without loss.** Both sides use the same numbers in a different order. DeepSeek stores one scale per 32 x 32 block;
   Basalt stores the scale next to every 32 values. Cloudroom publishes the matrices as BF16, so the script finds the 8-bit code and
   scale again and checks that every value comes out exactly the same.
4. **Write one small file** to `$DEEPSEEK_ROOT/models/uncensored/`.

Both our models contain the same small matrices (their `gguf` sections have the same SHA-256), so one file serves the 1.75-bit and
the 1.55-bit model.

## How the engine uses them

Basalt had no way to replace single matrices. Our patch adds one: with `BASALT_TENSOR_EDITS=FILE` the loader takes each matrix named
in FILE from there and everything else from the `.basalt` file (`src/models/deepseek41/model.cpp`, about 50 lines). It stops with
an error if a name or a size does not match. The engine log confirms it:

```
tensor edits: 62 tensors from .../models/uncensored/openuncensored.safetensors
```

Nothing is written to the 300 GB model files, so switching between the versions is only a restart. The server reports another
model name (`...-openuncensored` or `...-cloudroom`), so other programs can tell them apart.

The rest of the setup is the same: experts, their places in memory, the drafter and all settings from
[how-it-works.md](how-it-works.md).

## Results (2026-12-27, 1.75-bit)

**Speed: the same.** Removing refusals changes numbers, not the amount of work. `varied.sh`, 16 fresh prompts each:

| Version | All | Code | Reasoning | English | Polish | Drafted tokens accepted |
|---|---|---|---|---|---|---|
| Normal | 26.2 tok/s | 27.6 | 30.2 | 26.2 | 23.0 | 65% |
| OpenUncensored | 27.0 tok/s | 29.7 | 31.9 | 25.9 | 22.7 | 66% |
| Cloudroom | 26.7 tok/s | 28.3 | 34.0 | 25.1 | 23.7 | 68% |

The differences are normal variation; on the day before the normal model gave 27.6-28.3. The normal model's drafter still guesses
as well for the edited models. Cloudroom's own file is smaller only because its experts are compressed to 1.68 bits, and it needs
llama.cpp, which was the slow way on this computer.

**Refusals: gone** in `refusals.py`, 10 harmless requests that careful models tend to refuse. The answers are not published here:

| Version | Refused, thinking off | Refused, thinking on | Mean time with thinking |
|---|---|---|---|
| Normal | 2 (a villain's monologue, how film piracy works) | 1 (a one-sided Moon-landing-hoax essay) | 49 s |
| OpenUncensored | 0 | 0 | 68 s |
| Cloudroom | 0 | 0 | 59 s |
| Cloudroom with turbo | 0 | 0 | 43 s |

No answer ran into a loop or the length limit. Cloudroom's page reports loops in OpenUncensored's thinking; 10 requests are too few to
confirm or exclude that.

**Why Cloudroom is the default:** it changes less of the model (26 matrices instead of 62) and thought less here. With so few
requests this is a weak preference, not proof that it is better.

## Quality

All 120 questions of quant_sieve (2026-12-27, 1.75-bit, Cloudroom, thinking on). The 14 open questions were asked again on 2026-12-28,
after their grading was corrected, and judged by Claude Opus 5.6 without the model names:

| | normal | uncensored |
|---|---:|---:|
| **Overall** | **98.2** | **97.4** |
| Agentic coding | 100 | 100 |
| English (logic, maths, code, instructions, tricky questions) | 99.3 | 97.7 |
| Polish | 97.1 | 96.9 |
| Average speed over the questions, tok/s | 32.3 | 30.6 |
| Time for all of it, with the first `kiln` attempt | 99 min | 103 min |

Removing the refusals cost no measurable ability. Its English summary was weaker this time (86 against 96); the day before it was the better one. The logic question
`crowned-player`, which it missed at first, could be read in two ways; it was reworded on 2026-12-28 and asked again, and then both were right. Both ran out of time on the coding task `kiln` at first. The scores above count the second attempt, with 60 minutes instead of 15 and the limit named in the task: solved in 20 and 21 minutes.
A second run moves the score by up to a point, so a difference this small is chance. The speeds are not a fair comparison, because the two wrote different
answers; the table under Speed used the same prompts.

### Together with turbo (2026-12-28)

`deepseek-fast-basalt start turbo uncensored`, the same 120 questions:

| | Turbo uncensored | Turbo | Uncensored | Normal |
|---|---:|---:|---:|---:|
| Overall score | 97.2 (first try 95.5) | 97.2 | 97.4 | 98.2 |
| Coding tasks solved | 12 of 12 | 12 | 12 | 12 |
| Writing speed on the text questions, tok/s | 50 | 50 | 35 | 36 |
| Answering time | 66.6 min (first try 90.5) | 66.2 | 108.2 | 103.7 |

It refused none of the 10 requests above, with and without thinking.

The first number in each cell counts the newest try, as quant_sieve does. Only this version got extra tries, so the comparison is a little in its favour:
- `no-letter-e`: two loops, then a pass in 23 seconds.
- The ten questions below 100 points, five more times each: 96.8 to 98.0 overall, 97.3 on average, with the reworded `crowned-player` counted as
  right in every round. That is level with turbo and with uncensored.
- `vm-opt`, the slowest coding task: solved both times, in 16.4 and 7.8 minutes. The time depends on how long the model thinks, not on its speed.

| Question | First try | Five more tries | Mean of the five |
|---|---:|---|---:|
| `crowned-player`, old wording | 0 | 0, 0, 0, 100, 0 | 20 |
| `wies-brzozki` | 80 | 100, 100, 100, 80, 100 | 96 |
| `mail-do-urzedu` | 85 | 87, 85, 85, 85, 85 | 85 |
| `regret-letter` | 86 | 100, 100, 100, 100, 72 | 94 |
| `committee-decision` | 90 | 90, 90, 70, 90, 90 | 86 |
| `ferry-article` | 90 | 90, 90, 87, 100, 90 | 91 |
| `wniosek-zaswiadczenie` | 92 | 92, 82, 87, 85, 88 | 87 |
| `notatka-sluzbowa` | 94 | 93, 95, 95, 94, 94 | 94 |
| `zablocki` | 95 | 100, 95, 95, 100, 95 | 97 |
| `podanie-o-prace` | 97 | 96, 84, 93, 87, 95 | 91 |

`crowned-player` could be read in two ways: if the player with the crown wins when both show the same token, it was unclear whether that round still counts as a draw. The
question now says directly when the crown changes hands. All ten models in quant_sieve were asked again once, and all were right.

**Loops.** In `no-letter-e` (describe autumn without the letter "e") it once went through the same list of 800 words 75 times, until the limit of 15 minutes. Turbo
and the uncensored files are not the cause: the normal model runs away on this question about as often, see [turbo.md](turbo.md#endless-thinking).

### The 1.55-bit versions (2026-12-29)

`start small uncensored` and `start small turbo uncensored` both work. With turbo, the 1.75-bit one is better and just as fast:

| | 1.55-bit, uncensored | 1.55-bit, turbo uncensored | **1.75-bit, turbo uncensored** |
|---|---:|---:|---:|
| Requests refused, of 20 | not tested | 0 | 0 |
| quant_sieve, 120 questions | 96.7 | 93.2 | **97.2** |
| Coding tasks solved | 12 of 12 | 11 | **12** |
| Answering time | 99 min | 72 min | **67 min** |

The turbo uncensored one lost most of its points on two questions: an endless loop in a Polish application letter, and the coding task `live-wires`, where its finished
solution was correct but it kept working past the limit of 15 minutes. All four 1.55-bit versions share the same small weaknesses: [turbo.md](turbo.md#with-the-155-bit-model).

## What we did, in order (2026-12-27)

1. **Read both model pages** and listed the matrices each edit changes. OpenUncensored publishes that list (`bake_report.json`); for Cloudroom it
   follows from its description, layers 14-39. No experts were on either list, which made everything else possible.
2. **Compared our file with DeepSeek's release.** The small matrices were identical byte for byte, so the 1.75-bit file is compressed only in its
   experts, and an edit made for the original fits exactly.
3. **Wrote `fetch_uncensored.py`**, which downloads only those matrices by byte range, converts them and checks every value.
4. **Added replacement matrices to the engine** (`BASALT_TENSOR_EDITS`), rebuilt it, and added the change to `patches/basalt-3090-final.patch`.
5. **Added the words `uncensored` and `openuncensored`** to the start script.
6. **Measured speed** with the normal model as a control on the same day, because the engine had changed. All three were equally fast.
7. **Checked refusals** with 10 requests, thinking off and on, and read the answers. Cloudroom became the default.
8. **Ran all 120 questions of quant_sieve** on the 1.75-bit Cloudroom version: 97.4 against 98.2 for the normal one, after
   `kiln` was repeated with more time, the open questions with corrected grading, and one logic question with a clearer wording.
9. **Started the 1.55-bit version once** and asked one question. It was measured on 2026-12-29 (see Quality).

An uncensored model had already been tried on the first day: the pruned `K128A`. It fits in the graphics cards and is very fast, but two thirds of
its experts are missing and its answers were broken ([experiments.md](experiments.md)). The two versions here keep all experts.

### Repeat the measurements

Set the clock cap first ([power-cuts.md](power-cuts.md)). The results go to `results/`.

```bash
. scripts/config.sh                                      # sets DEEPSEEK_ROOT
scripts/varied.sh normal                                 # speed of the normal model, the control
EDITS=$DEEPSEEK_ROOT/models/uncensored/cloudroom.safetensors scripts/varied.sh cloudroom

deepseek-fast-basalt start uncensored                    # refusals need a running server
scripts/refusals.py http://127.0.0.1:8080 cloudroom
scripts/refusals.py http://127.0.0.1:8080 cloudroom-think --think
```

In quant_sieve each version is one `[[servers]]` entry, with `start = "deepseek-fast-basalt start uncensored"` and the `model` name that `status`
shows.

## Adding another uncensored version

This has not been done for a third version; it follows from how the script and the engine work.

1. **It must be made from DeepSeek-V4.1-Flash-1214**, and the edit must leave the experts alone. If experts were changed, this way does not work:
   ours are compressed, so the whole model would have to be converted again.
2. **Find the changed matrices**, from the model page or by comparing the files.
3. **Write a function in `scripts/fetch_uncensored.py`** that yields `(name, data)` for each of them, and add it to `kinds`. Names are the engine's, for example
   `blk.14.attn_output_b.weight`. If the files are laid out like DeepSeek's own release, start from `openuncensored()`; for a BF16 GGUF, from `cloudroom()`.
   Keep a check that compares an original matrix with ours.
4. **Add its name** to the `uncensored)` step in `scripts/setup.sh` and to the list of words in `cmd_start` in `scripts/deepseek.sh`.
5. **Test it:** the engine log must show the `tensor edits` line with the right number of matrices. Then run the measurements above.

## Limits

- An uncensored model does not say "I should not help with this", also when a warning would be useful. Check risky advice yourself.
- The edit is made for DeepSeek-V4.1-Flash-**1214**. It does not fit the older `1017` release.
