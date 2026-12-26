#!/usr/bin/env python3
"""Runs varied prompts (none of them from bench_api.py) one by one; the engine's BASALT_ROUTE_DUMP grows meanwhile.
usage: trace_prompts.py BASE_URL DUMP OUT.json [max_tokens]   OUT gets each prompt's byte range in DUMP."""
import json, os, sys, urllib.request
P = [
 ("code", "Write a TypeScript class EventBus with typed events, on/off/once/emit and unit tests using vitest."),
 ("code", "Napisz w Pythonie skrypt CLI, który porównuje dwa katalogi po sumach SHA-256 i wypisuje różnice. Dodaj argparse."),
 ("code", "Review this function and fix its bugs:\ndef merge(a,b):\n  i=j=0;r=[]\n  while i<len(a) and j<len(b):\n    if a[i]<b[j]: r.append(a[i])\n    else: r.append(b[j]); j+=1\n  return r+a[i:]"),
 ("code", "Write a Rust function that parses an INI file into nested HashMaps with proper error types. Include tests."),
 ("code", "Write a SQL schema for a library lending system and three analytical queries over it, then explain indexes."),
 ("code", "Create a bash script that rotates log files older than 7 days, compresses them and logs its actions safely."),
 ("polish", "Wyjaśnij prostym językiem, jak działa pamięć podręczna procesora i dlaczego jest ważna dla wydajności."),
 ("polish", "Napisz uprzejmy e-mail do klienta z informacją o opóźnieniu projektu o dwa tygodnie i zaproponuj plan naprawczy."),
 ("polish", "Opisz krótko historię Gdańska w średniowieczu."),
 ("polish", "Zaproponuj tygodniowy jadłospis wegetariański dla dwóch osób z listą zakupów."),
 ("english", "Explain how vaccines train the immune system, for a curious teenager."),
 ("english", "Compare PostgreSQL and SQLite for a small desktop application and give a recommendation."),
 ("english", "Tell a short mystery story set in a lighthouse during a storm."),
 ("reason", "A train leaves at 14:10 at 80 km/h, another at 14:40 from the same station at 110 km/h. When does it catch up? Show the steps."),
 ("reason", "Prove that the sum of the first n odd numbers is n squared, in two different ways."),
 ("agent", 'You are a coding agent. Reply only with a JSON array of tool calls {"tool","args"} to find and fix a failing pytest in a Django repo.'),
]
base, dump, out = sys.argv[1:4]; n = int(sys.argv[4]) if len(sys.argv) > 4 else 350
rows = []
for kind, text in P:
    a = os.path.getsize(dump) if os.path.exists(dump) else 0
    body = {"model": "x", "messages": [{"role": "user", "content": text}], "max_tokens": n, "temperature": float(os.environ.get("TEMP", "0.6")), "seed": 7,
            "chat_template_kwargs": {"enable_thinking": False, "thinking": False}}
    r = json.load(urllib.request.urlopen(urllib.request.Request(base + "/v1/chat/completions", json.dumps(body).encode(),
                  {"Content-Type": "application/json"}), timeout=600))
    b = os.path.getsize(dump)
    rows.append({"kind": kind, "prompt": text, "from": a, "to": b, "tokens": r["usage"]["completion_tokens"],
                 "answer": r["choices"][0]["message"]["content"]})
    print(kind, rows[-1]["tokens"], b - a, flush=True)
json.dump(rows, open(out, "w"), ensure_ascii=False, indent=1)
