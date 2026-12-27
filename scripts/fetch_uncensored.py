#!/usr/bin/env python3
"""fetch_uncensored.py openuncensored|cloudroom   makes the small "edits" file that turns our model into an uncensored one.

Both published uncensored versions of DeepSeek-V4.1-Flash-1214 change only a few dense matrices and none of the experts:
  openuncensored   OpenUncensored/DeepSeek-V4.1-Flash-1214-Uncensored: 62 matrices (attention output, shared expert output)
  cloudroom        davidondrej/DeepSeek-V4.1-Flash-1214-Cloudroom-GGUF: 26 matrices (attention output of layers 14-39)
Our .basalt files hold DeepSeek's original dense matrices bit for bit, so only these have to be replaced. The script reads just
those matrices from Hugging Face (2-4 GB instead of 116-510 GB), checks that they belong to our model, and writes them in the
engine's format to $DEEPSEEK_ROOT/models/uncensored/NAME.safetensors. The patched engine loads that file with
BASALT_TENSOR_EDITS=FILE; "deepseek-fast-basalt start uncensored" does it.

Run it with the engine's Python, which has numpy:  setup.sh uncensored
"""
import json, os, re, struct, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ENGINE = os.environ["BASALT"]
sys.path[:0] = [ENGINE + "/tools", ENGINE + "/tools/convert"]
from checkpoint_deepseek41 import mxfp8_values  # noqa: E402
from fp8_fp4_codecs import mxfp8_scaled         # noqa: E402
from model_file import ModelFile                # noqa: E402

HF = "https://huggingface.co/{}/resolve/{}/"
BASE = HF.format("deepseek-ai/DeepSeek-V4.1-Flash-1214", "1589ebaad349c28fa53ee02584ff0b48c1728522")
OPEN = HF.format("OpenUncensored/DeepSeek-V4.1-Flash-1214-Uncensored", "2d1d634fd464e987ab41fbe4ce073468192d064b")
CLOUD = HF.format("davidondrej/DeepSeek-V4.1-Flash-1214-Cloudroom-GGUF", "49b1b66467d2694767b9719b40236e7259b6e75f") + "DeepSeek-V4.1-Flash-1214-Cloudroom-MXFP4-BF16.gguf"


def fetch(url, first, size):
    for i in range(6):
        try:
            r = urllib.request.Request(url, headers={"Range": f"bytes={first}-{first + size - 1}"})
            data = urllib.request.urlopen(r, timeout=120).read()
            if len(data) == size:
                return data
        except OSError as e:
            print(f"retrying after {e}", file=sys.stderr)
        time.sleep(2 + 3 * i)
    raise SystemExit(f"cannot download from {url}")


class Pack:
    """The dense tensors of our .basalt file (MXFP8: per 128 values 4 scale bytes, then 128 FP8 codes)."""
    def __init__(self, path):
        m = ModelFile(path)
        self.tensors, self.start, self.path = json.loads(m.read("meta"))["tensors"], m.section("gguf")[0], path

    def read(self, name):
        t = self.tensors[name]
        assert t["type"] == "MXFP8", (name, t["type"])
        with open(self.path, "rb") as f:
            f.seek(self.start + t["offset"])
            k, rows = t["shape"]
            return np.frombuffer(f.read(t["bytes"]), "u1").reshape(rows, k // 128, 132)


# ---- OpenUncensored: safetensors with FP8 codes and one scale per 32 x 32 block, as DeepSeek published them

class Release:
    def __init__(self, base):
        self.base, self.heads = base, {}
        self.where = json.loads(urllib.request.urlopen(base + "model.safetensors.index.json", timeout=60).read())["weight_map"]

    def read(self, name):
        url = self.base + self.where[name]
        if url not in self.heads:
            n = struct.unpack("<Q", fetch(url, 0, 8))[0]
            self.heads[url] = 8 + n, json.loads(fetch(url, 8, n))
        start, head = self.heads[url]
        a, b = head[name]["data_offsets"]
        return np.frombuffer(fetch(url, start + a, b - a), "u1").reshape(head[name]["shape"])

    def blocks(self, name):
        codes, scales = self.read(name), self.read(name[:-len("weight")] + "scale")
        rows, k = codes.shape
        out = np.empty((rows, k // 128, 132), "u1")
        out[:, :, :4] = np.repeat(scales, 32, 0).reshape(rows, k // 128, 4)
        out[:, :, 4:] = codes.reshape(rows, k // 128, 128)
        return out


def openuncensored(pack):
    base, edited = Release(BASE), Release(OPEN)
    ours = {"attn.wo_b": "attn_output_b", "ffn.shared_experts.w2": "ffn_down_shexp"}
    names = []
    for x in json.loads(urllib.request.urlopen(OPEN + "bake_report.json", timeout=60).read()):
        layer, part = re.fullmatch(r"layers\.(\d+)\.(.+)\.weight", x["tensor"]).groups()
        names.append((x["tensor"], f"blk.{layer}.{ours[part]}.weight"))

    def job(n):
        if not np.array_equal(base.blocks(n[0]), pack.read(n[1])):
            raise SystemExit(f"{n[1]}: our model does not hold DeepSeek's original matrix, so the edit does not fit it")
        return n[1], edited.blocks(n[0])
    with ThreadPoolExecutor(6) as ex:
        yield from ex.map(job, names)


# ---- Cloudroom: a GGUF with the edited FP8 matrices widened to BF16, which is exact, so they convert back exactly

def gguf_tensors(url):
    b, p = fetch(url, 0, 24 << 20), 4
    fixed = {0: "B", 1: "b", 2: "H", 3: "h", 4: "I", 5: "i", 6: "f", 7: "?", 10: "Q", 11: "q", 12: "d"}

    def rd(f):
        nonlocal p
        v = struct.unpack_from("<" + f, b, p)[0]
        p += struct.calcsize("<" + f)
        return v

    def text():
        nonlocal p
        n = rd("Q")
        p += n
        return b[p - n:p].decode("utf-8", "replace")

    def value(t):
        if t == 8:
            return text()
        if t == 9:
            t, n = rd("I"), rd("Q")
            return [value(t) for _ in range(n)]
        return rd(fixed[t])
    assert b[:4] == b"GGUF"
    rd("I")
    n_tensors, n_meta = rd("Q"), rd("Q")
    meta, out = {}, {}
    for _ in range(n_meta):
        key = text()
        meta[key] = value(rd("I"))
    for _ in range(n_tensors):
        name = text()
        shape = [rd("Q") for _ in range(rd("I"))]
        out[name] = shape, rd("I"), rd("Q")
    align = meta.get("general.alignment", 32)
    return (p + align - 1) // align * align, out


def cloudroom(pack):
    start, tensors = gguf_tensors(CLOUD)

    def job(layer):
        name = f"blk.{layer}.attn_output_b.weight"
        (k, rows), kind, off = tensors[name]
        assert kind == 30, "expected BF16"
        x = (np.frombuffer(fetch(CLOUD, start + off, k * rows * 2), "<u2").astype("u4") << 16).view("f4").reshape(rows, k)
        ours = pack.read(name)
        if layer == 0:       # not edited: shows that both files come from the same release
            if not np.array_equal(np.asarray(mxfp8_values(ours.reshape(rows, -1))).reshape(rows, k), x):
                raise SystemExit(f"{name}: our model does not hold DeepSeek's original matrix, so the edit does not fit it")
            return None
        # start from the original scales; a block the edit made larger needs the next powers of two
        scale = ours[:, :, :4].reshape(rows, k // 32).astype(int) - 127
        want = x.reshape(rows, k // 32, 32)
        out_s, out_c = np.zeros(scale.shape, "u1"), np.zeros(want.shape, "u1")
        todo = np.ones(scale.shape, bool)
        for up in range(8):
            b = np.frombuffer(mxfp8_scaled(x, np.ldexp(np.float32(1), scale + up).astype("f4")), "u1").reshape(rows, k // 128, 132)
            ok = todo & (np.asarray(mxfp8_values(b.reshape(rows, -1))).reshape(want.shape) == want).all(2)
            out_s[ok], out_c[ok] = (scale[ok] + up + 127).astype("u1"), b[:, :, 4:].reshape(want.shape)[ok]
            todo &= ~ok
            if not todo.any():
                break
        else:
            raise SystemExit(f"{name}: not exactly representable")
        out = np.empty_like(ours)
        out[:, :, :4], out[:, :, 4:] = out_s.reshape(rows, k // 128, 4), out_c.reshape(rows, k // 128, 128)
        return name, out
    with ThreadPoolExecutor(3) as ex:
        yield from filter(None, ex.map(job, [0, *range(14, 40)]))


def main():
    kinds = {"openuncensored": openuncensored, "cloudroom": cloudroom}
    if len(sys.argv) != 3 or sys.argv[1] not in kinds:
        raise SystemExit(__doc__)
    kind, model = sys.argv[1:]
    out = os.path.join(os.environ["DEEPSEEK_ROOT"], "models/uncensored", kind + ".safetensors")
    if os.path.exists(out):
        print(f"{out} is there already")
        return
    os.makedirs(os.path.dirname(out), exist_ok=True)
    head, blobs, at = {"__metadata__": {"made_by": "deepseek_boost fetch_uncensored.py", "source": kind}}, [], 0
    for name, data in kinds[kind](Pack(model)):
        raw = data.tobytes()
        head[name] = {"dtype": "U8", "shape": [len(raw)], "data_offsets": [at, at + len(raw)]}
        blobs.append(raw)
        at += len(raw)
        print(f"\r{len(blobs)} matrices, {at / 1e9:.1f} GB", end="", flush=True)
    text = json.dumps(head).encode()
    text += b" " * (-(len(text) + 8) % 4096)     # the data starts at a page
    with open(out + ".part", "wb") as f:
        f.write(struct.pack("<Q", len(text)) + text)
        f.writelines(blobs)
    os.replace(out + ".part", out)
    print(f"\nwrote {out}")


main()
