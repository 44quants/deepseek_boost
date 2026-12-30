#!/usr/bin/env python3
"""quality_compare.py BASELINE LABEL...   compares quality.sh runs position by position.
Prints each run's perplexity on real text (lower is better), divergence from the full-precision model (lower is better) and how often both
pick the same next word; then the difference to BASELINE with a 95% range from resampling the text pieces. A range across 0 = no measurable change."""
import math, os, random, sys
Q = os.environ.get("DEEPSEEK_ROOT", os.path.expanduser("~/basalt")) + "/quality/"

def load(label):
    rows = [l.split("\t") for l in open(Q + label + "/rows.tsv")]
    return {(int(r[0]), int(r[1])): (float(r[3]), float(r[5]), 100.0 * int(r[6])) for r in rows if len(r) >= 10}

def mean(v): return sum(v) / len(v)

base = load(sys.argv[1]); chunks = sorted({c for c, _ in base}); print(f"{len(base)} positions in {len(chunks)} pieces of text")
for label in sys.argv[1:]:
    run = load(label); assert run.keys() == base.keys(), "the runs scored different positions"
    ppl, kld, top = (mean([v[i] for v in run.values()]) for i in range(3))
    print(f"{label:14} perplexity {math.exp(ppl):.4f}  divergence {kld:.4f}  same word {top:.2f}%", end="")
    if label != sys.argv[1]:
        for i, name in ((1, "divergence"), (2, "same word")):
            d = [mean([run[k][i] - base[k][i] for k in base if k[0] == c]) for c in chunks]; rng = random.Random(0)
            b = sorted(mean(rng.choices(d, k=len(d))) for _ in range(4000)); print(f" | {name} {mean(d):+.4f} [{b[100]:+.4f} {b[3899]:+.4f}]", end="")
    print()
