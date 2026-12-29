# Scripts

`config.sh` holds the paths and settings for all of them. Results go to `results/`, logs to `$DEEPSEEK_ROOT/logs`.

## Daily use and installation

| Script | Use |
|---|---|
| `deepseek.sh start [small] [turbo] [uncensored]\|stop\|restart\|status\|log` | **Controls the model** on port 8080. `start` caps the GPU clocks and checks free RAM and the port. In the PATH as `deepseek-fast-basalt` |
| `setup.sh STEP...` | Installs everything: `engine`, `engine-turbo`, `test`, `model`, `model-small`, `uncensored`, `verify` |
| `fetch_uncensored.py` | Used by `setup.sh uncensored`: fetches only the changed matrices of the uncensored versions ([docs/uncensored.md](../docs/uncensored.md)) |
| `blender-ai.sh [file.blend]` | Opens Blender, in a sandbox, so that the model can control it ([docs/blender.md](../docs/blender.md)). In the PATH as `blender-ai` |
| `config.sh` | Paths and engine settings. Not run directly |
| `serve-basalt.sh [engine options]` | Starts only the engine, on port 8091, without the clock cap. The other scripts use it. `EDITS=FILE` loads replacement matrices, `PROMPT_CACHE_GIB=N` saves prompts on disk |

To put it in the PATH on another computer: `ln -s "$PWD/scripts/deepseek.sh" ~/.local/bin/deepseek-fast-basalt`

On the original computer, `deepseek-slow-llama` controls the old llama.cpp server. It is not part of this repository.

## Benchmarks

These start and stop their own server on port 8091. **They do not cap the GPU clocks:** after a reboot run
`sudo nvidia-smi -lgc 210,1400` first.

| Script | Use | Time |
|---|---|---|
| `varied.sh LABEL` | The honest speed test: 16 different prompts, each asked once, with a power log | 4 min |
| `hard.sh LABEL` | 12 coding, maths and physics tasks with checked answers. `BENCH_ARGS="--think --max 6000"` turns thinking on | 3-6 min |
| `quality.sh LABEL` | How far the predictions are from the full-precision model, at 5,100 text positions; `TURBO=1` tests turbo. The most sensitive quality test here; `CHUNKS=60` also finds small losses (15-20 min) | 7 min |
| `quality_compare.py BASELINE LABEL...` | Compares `quality.sh` runs and says whether a difference is measurable. Needs no GPU | seconds |
| `sweep.sh LABEL` | Quick comparison: a few prompts, asked twice. The second pass is faster than real use | 1-3 min |
| `compare.sh` | Runs `sweep.sh` for several settings, one per input line: `LABEL ENV=value \| engine options` | per line as above |

These need a server that is already running:

| Script | Use |
|---|---|
| `bench_hard.py URL LABEL [--think] [--max N]` | The tasks behind `hard.sh`; model-written code runs in a sandbox (needs `bubblewrap`) |
| `bench_api.py URL LABEL [--think] [--max N] [--only code,math,...]` | The 7 short checks behind `sweep.sh`; works with any OpenAI-compatible server |
| `trace_prompts.py URL DUMP OUT.json [max_tokens]` | The 16 prompts behind `varied.sh`; also records expert lookups for `tools/cache-sim` |
| `refusals.py URL LABEL [--think]` | 10 harmless requests that careful models tend to refuse |
| `loops.py URL LABEL [TRIES] [TEMPERATURE]` | How often the thinking runs away: one question that provokes it, asked 20 times. 20-30 minutes |
| `growchat.py` | One chat that grows to about 242,000 tokens: reading and writing speed at each size, and whether a fact from the start is still found. 11 minutes |
| `longctx.py URL FILE CHARS` | Long-prompt test: hides a fact in a source file, asks for it, then asks a follow-up question |

## Power diagnostics

| Script | Use |
|---|---|
| `powerlog.sh OUT.csv` | Writes GPU power, temperature and clocks and CPU temperature about four times a second, until stopped |
| `isolate-load.sh cpu\|gpu0\|gpu1 [seconds]` | Loads one part of the PC to find what cuts the power. **Never run so far; it may switch the PC off** |
