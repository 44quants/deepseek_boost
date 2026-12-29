# Setup from an empty disk

## 1. What you need

| | This computer | Needed |
|---|---|---|
| GPUs | 2x RTX 3090 24 GB, PCIe 3.0 x8 each, driver 620.85.02 | Two 24 GB RTX 30-series cards for the tested setup |
| RAM | 62 GiB DDR4 | About 51 GiB free at start |
| CPU | i9-10900K, 10 cores, AVX2 | AVX2; more cores help |
| Disk | Kingston KC3000 NVMe, about 3.5-3.9 GB/s | Fast NVMe with 300 GB free per model. It is read all the time while the model runs |
| System | Arch Linux (Omarchy), kernel 7.3.10 | Linux with systemd |

Tested tool versions: CUDA 13.5, GCC 16.2.1, CMake 4.5.1, Ninja 1.13.2, uv 0.13.12, liburing 2.15, hf 2.8.0.

```bash
# Arch Linux; the NVIDIA driver must already work (check with nvidia-smi)
sudo pacman -S --needed git cmake ninja gcc cuda uv liburing ffmpeg bubblewrap
uv tool install huggingface_hub      # the `hf` downloader
```

`bubblewrap` is only for `bench_hard.py`, which runs model-written code in a sandbox. `ffmpeg` is only for video input.

## 2. Install

```bash
git clone https://github.com/44quants/deepseek_boost.git
cd deepseek_boost
# another computer: set the paths first, in scripts/config.sh or like this
export DEEPSEEK_ROOT=/path/on/fast/nvme CUDA_HOME=/usr/local/cuda

scripts/setup.sh engine test     # clone, patch, build (3m43s here), then the number-format accuracy test
scripts/setup.sh model           # 300 GB download, then the SHA-256 check
scripts/setup.sh model-small     # optional: the 1.55-bit model, 287 GB
scripts/setup.sh engine-turbo    # optional: the newer engine for "start turbo" (docs/turbo.md)
scripts/setup.sh uncensored      # optional: the uncensored versions of the models above, 2.9 GB (docs/uncensored.md)
```

`setup.sh` pins the exact engine commit and the exact model revisions, so a later upstream change cannot alter the result.
It is safe to run again: finished steps are skipped or resumed. `engine test` was run from nothing on 2026-12-26. If a model file is
already complete, the `model` steps only check its SHA-256 (about 10 minutes). Their download part has not been run through
`setup.sh` itself; it uses the same `hf` command as the original download.

What it does, if you prefer to do it by hand:

```bash
git clone https://github.com/dunkman/Basalt-Ampere $DEEPSEEK_ROOT/engine && cd $DEEPSEEK_ROOT/engine
git checkout 3c7a824a8379f064be0337824e4f35287141f5be
git apply --index /path/to/deepseek_boost/patches/basalt-3090-final.patch
export PATH=$CUDA_HOME/bin:$PATH
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_CUDA_ARCHITECTURES=86 -DBASALT_MODELS=deepseek41
cmake --build build -j$(nproc)          # also makes .venv with pinned Python packages
bin/basalt doctor                       # should end with "no problems found"

hf download florian862-art/DeepSeek-V4.1-Flash-1214-STQ-Basalt DeepSeek-V4.1-Flash-1214-STQ-1.750bpw-v2.basalt \
  --revision 6b81219a3dbf5a4593e7514b4f1d121bd65fbe6d --local-dir $DEEPSEEK_ROOT/models
hf download florian862-art/DGX-Spark-DeepSeek-V4.1-1214-STQ-Exp DeepSeek-V4.1-Flash-1214-STQ-exp-test.basalt \
  --revision 3032cfcb890ee5a1db6a1c15026e1d9c589b2d16 --local-dir $DEEPSEEK_ROOT/models
```

| Model file | Bytes | SHA-256 |
|---|---|---|
| `...STQ-1.750bpw-v2.basalt` | 300,093,740,257 | `62ba6501ffaea903b00b5cd0ff85d67a793856a969cc2423c51b8d9518f57e75` |
| `...STQ-exp-test.basalt` | 286,504,195,291 | `b3444dcc6d7ea17c6f53e239605f663af3842f80601b18470d9db9f1b76fc55a` |

To control the model from anywhere as `deepseek-fast-basalt`:

```bash
ln -s "$PWD/scripts/deepseek.sh" ~/.local/bin/deepseek-fast-basalt
```

## 3. Start and check

```bash
scripts/deepseek.sh start                                # runs in the background; ready in about 35 s
curl -s http://127.0.0.1:8080/health                     # "loaded": true
curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"What is 17*23?"}],"max_tokens":300}'
```

The engine log (`~/.cache/basalt/*/engine.log`) must contain a line like this. Without it the patch is not active, and the
speed will be about 15-18 tok/s:

```
tight spill: 71 exact-size second-card homes and 151 RAM places a layer (44.9 GiB)
```

Stop that server, then measure. Each command starts and stops its own server on port 8091:

```bash
scripts/varied.sh mytest        # about 4 minutes; expect 27-29 tok/s
scripts/hard.sh mytest          # about 3 minutes; expect 12/12 and about 40 tok/s
```

## 4. Use it from OpenCode

Tested with OpenCode 2.6.7 on a small bug-fixing task. In `~/.config/opencode/opencode.json`, under `providers`:

```json
"deepseek-local": {
  "name": "DeepSeek V4.1 Flash (local)",
  "package": "@opencode/ai/providers/openai-compatible",
  "settings": { "baseURL": "http://127.0.0.1:8080/v1", "apiKey": "local" },
  "models": {
    "deepseek-v41-flash": {
      "name": "deepseek-v41-flash",
      "limit": { "context": 262144, "input": 229376, "output": 32768 },
      "capabilities": {
        "tools": true, "input": ["text", "image"], "output": ["text"],
        "reasoning": { "supported": true, "effort": ["none", "low", "high"] }
      },
      "variants": [
        { "id": "none", "body": { "reasoning_effort": "none" } },
        { "id": "low", "body": { "reasoning_effort": "low" } },
        { "id": "high", "body": { "reasoning_effort": "high" } }
      ]
    }
  }
}
```

The limits must fit the server's context (`CTX`, default 262144). If you start with another `CTX`, change them too: `context` =
CTX, `input` = CTX - `output`. `#low` after the model name chooses less thinking. OpenCode v2 needs `package`/`settings`; the older `npm`/`options` form gives an "Unsupported
package" error for custom providers.

Any program that speaks the OpenAI API works the same way: base URL `http://127.0.0.1:8080/v1`, any key. To turn thinking off,
send `"chat_template_kwargs": {"enable_thinking": false}`.

### Saved prompts

`deepseek.sh` keeps prompts the model has already read in `$DEEPSEEK_ROOT/conversations*`, so they are not read again, even after a
restart. This is Basalt's own disk cache, which is off by default. Time to the first word of a new OpenCode chat, each measured once
right after a fresh start (2026-12-27):

| Situation | First word after |
|---|---|
| Nothing saved | 70 s: 24 s for OpenCode's hidden "make a title" request, which goes first, then 45 s for its instructions |
| Same folder and day, another question | **7.3 s** |
| The same, but only prompts over 8,192 tokens saved (Basalt's default) | 20.5 s |
| The same, without the title request | 1.7 s |
| Another folder | 70 s, measured with Basalt's default; the title part should now be faster there too |

- OpenCode's instructions contain the date and the folder. The engine can only continue from the end of the instructions, so another
  folder or a new day means reading them once more.
- One saved chat takes about 20 MB. The limit is 8 GB per folder (`PROMPT_CACHE_GIB`); the oldest leave first. The normal models share one folder;
  each uncensored version has its own.
- **The text of your chats is in these files.** To delete them, stop the server and delete those folders. `PROMPT_CACHE_GIB=0` turns saving off.
- Prompts are written when the server stops, so use `deepseek.sh stop`. `systemctl --user stop` ends the engine before it can save.
- To drop the title request, add `"agent": {"title": {"disable": true}}` to `opencode.json`. Chats then have no automatic titles, with
  any model.
- The benchmarks (`varied.sh`, `hard.sh`) do not use saved prompts.

The model's start (about 32 s) cannot get much faster: it reads 75 GB, and this motherboard limits each SSD to about 3.5 GB/s. The
CUDA cache that fixed slow Ollama loads does not help here, because the engine is compiled for the RTX 3090 in advance.

The server listens only on this computer. The old llama.cpp server uses the same port, so only one of them can run.

## 5. Settings

Set them in the environment, or edit `scripts/config.sh`.

| Setting | Default | Meaning |
|---|---|---|
| `DEEPSEEK_ROOT` | `/mnt/data/basalt` | Folder for the engine, models and logs |
| `CUDA_HOME` | `/opt/cuda` | CUDA toolkit; `/usr/local/cuda` on many systems |
| `GPUS` | `1,0` | Main card first. Here card 0 also draws the desktop, so card 1 is the main one |
| `RAM_GIB` | `45` | RAM the model locks. Lower is slower, because more is read from the SSD |
| `CTX` | `262144` | Context length for `deepseek.sh` (benchmarks use 32768). A full 256k chat takes 0.24 GB |
| `VISION` | `dynamic` | Image input with `deepseek.sh`: it borrows GPU memory only while it reads a picture. `off` = text only |
| `PROMPT_CACHE_GIB` | `8` | Disk space for saved prompts with `deepseek.sh`; 0 = off (section 4) |
| `WORKERS` | `12` | CPU threads for experts; 9-14 were similar, 19 was slower |
| `THINK_LIMIT` | `32000` with turbo, otherwise off | After so many tokens the thinking ends and the answer starts, so an endless loop still leads to an answer ([turbo.md](turbo.md#endless-thinking)); `0` = off |
| `TURBO_PRIOR` | `0.1` | Only with `start turbo`: higher is faster and less accurate ([turbo.md](turbo.md#stronger-settings)) |
| `TURBO_SKIP` | `0` | Only with `start turbo`: 3 is a little faster, with a small loss of quality ([turbo.md](turbo.md)) |
| `PORT` | `8080` | `8091` for the benchmarks |
| `JOBS` | all cores | Parallel jobs when building the engine; fewer need less RAM |
| `NICE` | `5` | Priority of the server; higher gives way more to other programs |
| `STOCK=1` | off | The unpatched engine with its default settings, from `engine-stock`. Build it first: `STOCK=1 scripts/setup.sh engine` |
| `SKIP_CLOCK_CAP=1` | off | Only if the cap is already set since the last boot, or on a PC with no power problem |

## 6. Another computer

Only the first row was measured here. The rest follows from the engine's documentation and from other people's reports.

| Computer | What to do |
|---|---|
| Two RTX 30-series 24 GB cards, about 64 GB RAM | This setup as it is. Set `GPUS`, `RAM_GIB` = free RAM minus 6, and the paths |
| The same cards with 128 GB RAM or more | All experts fit in memory. The patch then stays inactive and is not needed: use `STOCK=1` for `setup.sh engine` and for `deepseek.sh`. [dsx](https://github.com/lxe/dsx), made for 2x 3090 + 128 GB, reports 30-40+ tok/s |
| One card | Not tested. The engine supports it, but the main part of our patch needs a second card |
| RTX 40-series | Fork [Basalt-Ada](https://github.com/KurrynDev13/Basalt-Ada), `ARCH=89`. The patch is made for one commit of Basalt-Ampere and may need porting |
| RTX 50-series or newer | [Upstream Basalt](https://github.com/jesdga95/basalt). The same note about the patch |

**One difference to know about:** the 3090s here run with [gpu-unlock](https://github.com/Zagitta/gpu-unlock), which removes
NVIDIA's half-speed limit on FP16/BF16 matrix maths. It was active for every measurement in this repository. The engine uses such
maths, mainly for reading prompts, so without the unlock long prompts may take longer. The effect was not measured. The setup
does not need the unlock.

Memory the models need to avoid the SSD entirely (GPU memory + free RAM): 122.1 GiB for 1.75-bit, 109.4 GiB for 1.55-bit.
This computer has about 93 GiB, which is why the SSD matters here.

With 128 GB of RAM nothing would have to be read from the SSD while generating. On this computer that would give only an estimated 10-20%
([turbo.md](turbo.md#why-not-300-tokens-per-second)).

## 7. Problems

| Symptom | Cause and fix |
|---|---|
| The PC switches off instantly | Clock cap missing: [power-cuts.md](power-cuts.md) |
| "Only N GiB of RAM is available" | Close programs, or start with the smaller `RAM_GIB` it suggests |
| "Port 8080 is used by another program" | On the original computer probably the old llama.cpp server: `deepseek-slow-llama stop` |
| Out of GPU memory at start | Something else uses the cards. `nvidia-smi` shows what; unload Ollama models with `ollama stop NAME` |
| `no grouped expert kernels for gate/up ? (214)` | The 1.55-bit model on an engine without the patch |
| About 15-18 tok/s | The "tight spill" line is missing from the engine log. Check that `BASALT` points to the patched engine |
| Slow only for the first answers | Normal. The engine moves the experts you use most onto the GPUs as you go |
| `N experts on SSD` warning at start | Normal on this computer |
| A download stops | Run the same `setup.sh` step again; it resumes. Do not pause it with `kill -STOP` |
| OpenCode error about context length | The limits in `opencode.json` do not match `CTX` |
