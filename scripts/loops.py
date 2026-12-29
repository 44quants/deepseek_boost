#!/usr/bin/env python3
"""loops.py URL LABEL [TRIES] [TEMPERATURE]   how often does the thinking run away? Asks one question that provokes it, 20 times by default.

The question is "no-letter-e" from quant_sieve. An answer may take 12,000 tokens; the engine then ends the thinking at 9,000 by itself, so a
runaway shows as "cut" and still gets an answer. "loop" means that the end of the text compresses to less than 12% of its size.
At temperature 0 every try has the same settings (answers still differ); above 0 every try gets its own seed. Results: results/loops-LABEL.json"""
import json, os, sys, time, urllib.request, zlib

ASK = "Describe autumn WITHOUT using the letter 'e' anywhere in your\nreply — not a single 'e' or 'E'.\n"


def main():
    url, label = sys.argv[1], sys.argv[2]; n = int(sys.argv[3]) if len(sys.argv) > 3 else 20; temp = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
    rows = []
    for i in range(n):
        body = {"messages": [{"role": "user", "content": ASK}], "temperature": temp, "seed": 42 + (i if temp else 0), "max_tokens": 12000}
        t = time.time(); q = urllib.request.Request(url.rstrip("/") + "/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
        r = json.load(urllib.request.urlopen(q, timeout=1500)); x = r["choices"][0]; tokens = r["usage"]["completion_tokens"]
        a = (x["message"].get("content") or "").strip(); text = (x["message"].get("reasoning_content") or "") + a; end = text[-12000:].encode()
        kind = "no end" if x["finish_reason"] != "stop" or not a else "has an e" if "e" in a.lower() else "right"
        rows.append({"label": label, "temp": temp, "kind": kind, "tokens": tokens, "s": round(time.time() - t, 1), "repeats": round(len(zlib.compress(end)) / max(len(end), 1), 3), "end": text[-600:]})
        note = "" if tokens < 9000 else "  cut, loop" if rows[-1]["repeats"] < 0.12 else "  cut"
        print(f"{i + 1:3} {kind:8} {tokens:6} tokens {rows[-1]['s']:6} s{note}", flush=True)
    cut = [r for r in rows if r["tokens"] >= 9000]
    print(f"{label}, temperature {temp}: {sum(r['kind'] == 'right' for r in rows)} of {n} right, {len(cut)} cut, of them {sum(r['repeats'] < 0.12 for r in cut)} loops")
    json.dump(rows, open(f"{os.path.dirname(os.path.abspath(__file__))}/../results/loops-{label}.json", "w"), ensure_ascii=False, indent=1)


main()
