#!/usr/bin/env python3
"""Long-prompt check: a big source file with a planted fact, then a follow-up question. usage: longctx.py BASE_URL FILE CHARS"""
import json, sys, time, urllib.request
base, path, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
src = open(path).read()[:n]; cut = src.index("\n", n // 3)
src = src[:cut] + "\n// NOTE(build): the nightly token for this module is 'amber-7319'.\n" + src[cut:]
msgs = [{"role": "user", "content": "Here is a C++ source file:\n```cpp\n" + src + "\n```\nWhat is the nightly token mentioned in a comment? Then summarise in 5 bullet points what this file does."}]
for turn in range(2):
    t0 = time.time(); first = None; text = ""
    body = {"model": "x", "messages": msgs, "max_tokens": 500, "temperature": 0.0, "stream": True, "stream_options": {"include_usage": True}, "chat_template_kwargs": {"enable_thinking": False}}
    u = None
    for line in urllib.request.urlopen(urllib.request.Request(base + "/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"}), timeout=1200):
        if not line.startswith(b"data: {"): continue
        d = json.loads(line[6:]); u = d.get("usage") or u
        c = (d["choices"][0]["delta"].get("content") if d.get("choices") else None) or ""
        if c and first is None: first = time.time()
        text += c
    e = time.time()
    print(f"turn {turn+1}: prompt {u['prompt_tokens']} tok, first word after {first-t0:.1f}s, then {u['completion_tokens']/(e-first):.1f} tok/s over {u['completion_tokens']} tok; token found: {'amber-7319' in text}")
    print("   ", text[:500].replace("\n", " "))
    msgs += [{"role": "assistant", "content": text}, {"role": "user", "content": "Name the two riskiest functions in that file for concurrency bugs and suggest one concrete fix each, with code."}]
