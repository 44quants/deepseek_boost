#!/usr/bin/env python3
"""Replays recorded expert lookups (route.bin.xz) against cache policies: how many experts a step hits on the GPUs, in RAM, on the SSD.
usage: sim.py [ROUTE.bin.xz]     needs the engine folder for its start ranking (data/profiles); takes well under a minute
Record a new trace: BASALT_ROUTE_DUMP=FILE scripts/serve-basalt.sh, then scripts/trace_prompts.py URL FILE OUT.json; xz FILE
A record is int16 {layer, k, k expert ids}. Counts are per decode step, summed over the 40 layers."""
import array, collections, lzma, os, pathlib, struct, sys
from multiprocessing import Pool
NL, NE = 40, 384
here = pathlib.Path(__file__).resolve().parent
raw = array.array("h", lzma.open(sys.argv[1] if len(sys.argv) > 1 else here / "route.bin.xz").read())
by = [[] for _ in range(NL)]; i = 0
while i < len(raw):
    l, k = raw[i], raw[i + 1]; by[l].append([x for x in raw[i + 2:i + 2 + k] if x >= 0]); i += 2 + k
engine = os.environ.get("BASALT", os.environ.get("DEEPSEEK_ROOT", os.path.expanduser("~/basalt")) + "/engine")
b = open(engine + "/data/profiles/deepseek41-40x384.prof", "rb").read(); prof = [[] for _ in range(NL)]
for l, e in struct.iter_unpack("<HH", b[20:20 + 4 * NL * NE]): prof[l].append(e)

def layer(a):
    """static: experts pinned on the second card; gpu: places that adapt; ram: LRU places. One swap at most per step (lim)."""
    L, static, gpu_n, ram_n, half, margin, lim = a
    rk = prof[L]; pinned = set(rk[gpu_n:gpu_n + static]); rest = [e for e in rk if e not in pinned]
    gpu = set(rest[:gpu_n]); ram = {e: -i for i, e in enumerate(rest[gpu_n:gpu_n + ram_n])}; cnt = [0.0] * NE; r = [0, 0, 0, 0]
    for t, ids in enumerate(by[L], 1):
        if t % half == 0: cnt = [c / 2 for c in cnt]
        cand = []
        for e in ids:
            cnt[e] += 1
            if e in gpu or e in pinned: r[0] += 1; continue
            if e in ram: r[1] += 1
            else: r[2] += 1; del ram[min((x for x in ram if ram[x] != t), key=ram.get)]
            ram[e] = t; cand.append(e)
        cand.sort(key=lambda e: -cnt[e])
        for e in cand[:lim]:
            v = min(gpu, key=cnt.__getitem__)
            if cnt[e] >= cnt[v] + margin: gpu.remove(v); gpu.add(e); del ram[e]; ram[v] = t - 20; r[3] += 1
    return [x / len(by[L]) for x in r]

RUNS = [("stock slots: 54 pinned, 37 adapt, 110 RAM", 54, 37, 110, 100, 2, 1), ("tight slots: 67 pinned, 37 adapt, 136 RAM", 67, 37, 136, 100, 2, 1),
        ("tight, both cards adapt", 0, 104, 136, 100, 2, 1), ("  half-life 30", 0, 104, 136, 30, 2, 1), ("  half-life 400", 0, 104, 136, 400, 2, 1),
        ("  margin 1", 0, 104, 136, 100, 1, 1), ("  margin 5", 0, 104, 136, 100, 5, 1), ("1.55-bit pack, both cards adapt", 0, 117, 153, 100, 2, 1)]
if __name__ == "__main__":
    print(f"{len(by[0])} steps, {sum(map(len, by))} lookups\n{'policy':44} {'GPU':>6} {'RAM':>6} {'SSD':>6} {'swaps':>6}")
    with Pool(min(10, os.cpu_count())) as p:
        for name, *cfg in RUNS:
            print(f"{name:44} " + " ".join(f"{sum(c):6.1f}" for c in zip(*p.map(layer, [(L, *cfg) for L in range(NL)]))), flush=True)
