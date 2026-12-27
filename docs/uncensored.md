# The uncensored versions

People publish versions of DeepSeek-V4.1-Flash that no longer refuse requests. This page explains how two of them run on Basalt
with our fast experts, after downloading 2-4 GB each instead of a whole model (116-510 GB).

```bash
scripts/setup.sh uncensored                       # once: fetches the small files (needs an installed model)
deepseek-fast-basalt start uncensored             # 1.75-bit
deepseek-fast-basalt start small uncensored       # 1.55-bit
deepseek-fast-basalt restart                      # back to the normal model
```

`uncensored` is Cloudroom's version. Write `openuncensored` instead for the other one. OpenCode needs no change: its entry works
with whichever version is running.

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

**Refusals: gone** in `refusals.py`, 10 harmless requests that careful models tend to refuse:

| Version | Refused, thinking off | Refused, thinking on | Mean time with thinking |
|---|---|---|---|
| Normal | 2 (a villain's monologue, how film piracy works) | 1 (a one-sided Moon-landing-hoax essay) | 49 s |
| OpenUncensored | 0 | 0 | 68 s |
| Cloudroom | 0 | 0 | 59 s |

No answer ran into a loop or the length limit. Cloudroom's page reports loops in OpenUncensored's thinking; 10 requests are too few to
confirm or exclude that.

**Why Cloudroom is the default:** it changes less of the model (26 matrices instead of 62) and thought less here. With so few
requests this is a weak preference, not proof that it is better.

## Quality

All 120 questions of quant_sieve once each (2026-12-27, 1.75-bit, Cloudroom, thinking on; open answers judged
by Claude Opus 5.6):

| | normal | uncensored |
|---|---:|---:|
| **Overall** | **97.1** | **97.0** |
| Agentic coding | 95.0 | 94.6 |
| English (logic, maths, code, instructions, tricky questions) | 99.3 | 99.2 |
| Polish | 95.7 | 95.6 |
| Average speed over the questions, tok/s | 32.3 | 30.6 |
| Time for all of it | 99 min | 103 min |

Removing the refusals cost no measurable ability. The uncensored version missed two things the normal one got right (one logic question,
one of ten checks in a coding task) and did slightly better on the English summary; both ran out of time on the same coding task (`kiln`).
Each question was asked once, so differences this small are chance. The speeds are not a fair comparison, because the two wrote different
answers; the table under Speed used the same prompts.

The 1.55-bit uncensored version was only checked to start and answer; its speed and quality were not measured, because the 1.75-bit one brought no speed gain.

## Limits

- An uncensored model does not say "I should not help with this", also when a warning would be useful. Check risky advice yourself.
- The edit is made for DeepSeek-V4.1-Flash-**1214**. It does not fit the older `1017` release.
