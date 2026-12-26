#!/usr/bin/env python3
"""Speed + sanity benchmark for a local OpenAI-compatible server.

usage: bench_api.py BASE_URL LABEL [--think] [--max N] [--only code,math,...]
Speed comes from llama-server's own `timings` (predicted_per_second) when present, else wall clock.
Answers are saved to results/LABEL.json. Code answers are only parsed and shown, never executed.
"""
import ast, json, pathlib, re, sys, time, urllib.request, zlib

base, label = sys.argv[1].rstrip("/"), sys.argv[2]
think = "--think" in sys.argv
maxn = int(sys.argv[sys.argv.index("--max") + 1]) if "--max" in sys.argv else 800

def loops(t):
    """True when the text mostly repeats itself (normal prose and code compress to well above 0.2)."""
    b = t.encode()
    return len(b) > 600 and len(zlib.compress(b, 9)) / len(b) < 0.2

def code_ok(t):
    m = re.search(r"```(?:python)?\n(.*?)```", t, re.S)
    try:
        ast.parse(m.group(1) if m else t); return True
    except SyntaxError:
        return False

P = [
 ("code", "Write a complete Python implementation of a thread-safe LRU cache with TTL expiry, including unit tests. No explanations, just code.", code_ok),
 ("math", "A train leaves at 14:35 and arrives at 17:10 after a 20 minute stop. It covers 180 km. What is its average moving speed in km/h? End with 'ANSWER: <number>'.", lambda t: "ANSWER: 80" in t.replace("*", "")),
 ("logic", "Anna is older than Ben. Carl is younger than Ben. Dana is older than Anna. Who is second oldest? End with 'ANSWER: <name>'.", lambda t: "ANSWER: Anna" in t.replace("*", "")),
 ("fact", "Which element has atomic number 74, and what is its chemical symbol? One sentence.", lambda t: "ungsten" in t and "W" in t),
 ("polish", "Wyjaśnij po polsku w trzech zdaniach, dlaczego niebo jest niebieskie.", lambda t: any(c in t for c in "ąęłśżźćń")),
 ("json", 'Return only JSON: {"primes": [all primes between 20 and 50]}', lambda t: "[23,29,31,37,41,43,47]" in re.sub(r"\s", "", t)),
 ("prose", "Write a 400 word short story about a lighthouse keeper who finds a message in a bottle.", lambda t: len(t.split()) > 250),
]
only = sys.argv[sys.argv.index('--only') + 1].split(',') if '--only' in sys.argv else None
out = []
for name, prompt, check in P:
    if only and name not in only: continue
    body = {"model": "x", "messages": [{"role": "user", "content": prompt}], "max_tokens": maxn, "temperature": 0.6,
            "seed": 1, "chat_template_kwargs": {"enable_thinking": think}}
    t0 = time.time()
    r = json.load(urllib.request.urlopen(urllib.request.Request(base + "/v1/chat/completions", json.dumps(body).encode(),
                  {"Content-Type": "application/json"}), timeout=3600))
    dt = time.time() - t0
    msg = r["choices"][0]["message"]; text = msg.get("content") or ""
    n = r["usage"]["completion_tokens"]; tm = r.get("timings", {})
    row = dict(test=name, tokens=n, tps=round(tm.get("predicted_per_second") or n / dt, 2), wall_tps=round(n / dt, 2),
               prefill=round(tm.get("prompt_per_second") or 0, 1), ok=bool(check(text)) and not loops(text), loops=loops(text), finish=r["choices"][0]["finish_reason"], text=text)
    out.append(row)
    print({k: v for k, v in row.items() if k != "text"}, flush=True)
n = sum(r["tokens"] for r in out)
print(f"{label}: decode {n / sum(r['tokens'] / r['tps'] for r in out):.2f} tok/s over {n} tokens, checks {sum(r['ok'] for r in out)}/{len(out)}")
p = pathlib.Path(__file__).resolve().parent.parent / "results" / f"{label}.json"
p.write_text(json.dumps(out, indent=1, ensure_ascii=False))
