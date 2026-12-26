#!/usr/bin/env python3
"""Harder coding / maths / physics tasks with checkable answers, to compare model versions on intelligence.
usage: bench_hard.py BASE_URL LABEL [--think] [--max N]    writes results/hard-LABEL.json
Code answers are executed in a throwaway folder with bubblewrap: no network, read-only system, 10 s limit."""
import json, os, re, subprocess, sys, tempfile, time, urllib.request
NUM = " End with a line 'ANSWER: <number>'."
def num(want, tol=0.01):
    def f(t):
        m = re.findall(r"ANSWER:\s*\**\s*\$?\s*(-?[\d.,]*\d)", t)
        return bool(m) and abs(float(m[-1].replace(",", "")) - want) <= tol * abs(want)
    return f
def code(tests):
    def f(t):
        b = re.findall(r"```(?:python|py)?\n(.*?)```", t, re.S)
        if not b: return False
        with tempfile.TemporaryDirectory() as d:
            open(d + "/t.py", "w").write(max(b, key=len) + "\n\n" + tests + "\nprint('PASSED')\n")
            r = ["bwrap", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib64", "/lib64",
                 "--ro-bind", d, "/w", "--proc", "/proc", "--dev", "/dev", "--unshare-all", "--die-with-parent",
                 "/usr/bin/python3", "-I", "/w/t.py"]
            try: return "PASSED" in subprocess.run(r, capture_output=True, text=True, timeout=10).stdout
            except subprocess.TimeoutExpired: return False
    return f
C = " Reply with one Python code block containing only the function and its imports."
T = [
 ("code-expr", "Write evaluate(s): evaluates an arithmetic string with + - * / ^ (right-associative power, binds tighter than unary minus), parentheses, unary minus and decimals, without eval/exec/ast. Raise ValueError on malformed input." + C,
  code("assert evaluate('2+3*4')==14\nassert evaluate('2^3^2')==512\nassert evaluate('-2^2')==-4\nassert abs(evaluate('(1.5+2.5)/-2')+2)<1e-9\nassert evaluate('8/4/2')==1\nfor b in ('2+','(1','1 2',''):\n  try: evaluate(b)\n  except ValueError: pass\n  else: assert 0,b")),
 ("code-interval", "Write min_rooms_schedule(meetings): meetings is a list of (start, end) with half-open intervals. Return a list giving each meeting (in input order) a room number from 0, using the minimum number of rooms." + C,
  code("import random\nfor s in range(200):\n  random.seed(s); m=[(a,a+random.randint(1,9)) for a in [random.randint(0,30) for _ in range(random.randint(0,15))]]\n  r=min_rooms_schedule(m); assert len(r)==len(m)\n  for i in range(len(m)):\n    for j in range(i): assert r[i]!=r[j] or m[i][1]<=m[j][0] or m[j][1]<=m[i][0]\n  need=max([sum(a<=t<b for a,b in m) for t in range(45)]); assert len(set(r))==need")),
 ("code-lis", "Write lis(a): returns one longest strictly increasing subsequence of the list a, as a list, in O(n log n)." + C,
  code("import random\ndef ref(a):\n  d=[1]*len(a)\n  for i in range(len(a)):\n    for j in range(i):\n      if a[j]<a[i]: d[i]=max(d[i],d[j]+1)\n  return max(d,default=0)\nfor s in range(300):\n  random.seed(s); a=[random.randint(0,20) for _ in range(random.randint(0,25))]; r=lis(a)\n  assert len(r)==ref(a) and all(x<y for x,y in zip(r,r[1:])); it=iter(a); assert all(x in it for x in r)\nassert len(lis(list(range(100000))))==100000")),
 ("code-bug", "This binary search should return the first index i with a[i] >= x (len(a) if none) but is wrong. Return a fixed version named lower_bound.\n\ndef lower_bound(a, x):\n    lo, hi = 0, len(a) - 1\n    while lo < hi:\n        mid = (lo + hi) // 2\n        if a[mid] <= x: lo = mid + 1\n        else: hi = mid - 1\n    return lo\n" + C,
  code("import random, bisect\nfor s in range(500):\n  random.seed(s); a=sorted(random.randint(0,9) for _ in range(random.randint(0,12)))\n  for x in range(-1,11): assert lower_bound(a,x)==bisect.bisect_left(a,x)")),
 ("math-count", "How many positive integers n <= 1000 are divisible by neither 2, 3, nor 5?" + NUM, num(266, 0)),
 ("math-prob", "Two fair dice are rolled repeatedly until the sum is 7 or 11. What is the probability that the final sum is 7? Give a decimal." + NUM, num(0.75, .001)),
 ("math-int", "Compute the integral from 0 to pi of x*sin(x)/(1+cos(x)^2) dx to 4 decimals." + NUM, num(2.4674, .0005)),
 ("math-mod", "What is the remainder when 7^2026 is divided by 100?" + NUM, num(49, 0)),
 ("phys-incline", "A solid sphere rolls without slipping from rest down an incline of height 2.0 m. Find its speed at the bottom in m/s (g = 9.81)." + NUM, num((10 * 9.81 * 2 / 7) ** .5)),
 ("phys-rc", "A 100 uF capacitor charged to 12 V discharges through 47 kOhm. After how many seconds is its voltage 3.0 V?" + NUM, num(4.7 * 1.386294)),
 ("phys-orbit", "Find the altitude above Earth's surface, in km, of a circular orbit with a period of exactly 12 h (GM = 3.986e14 m^3/s^2, Earth radius 6371 km)." + NUM, num(20239, .003)),
 ("phys-lens", "An object is 30 cm in front of a converging lens (f = 20 cm). A second converging lens (f = 10 cm) is 50 cm behind the first. How far behind the second lens, in cm, is the final image? Use a negative number if it is in front of the second lens." + NUM, num(5.0)),
]
if __name__ == "__main__":
    a = sys.argv; base, label = a[1:3]; think = "--think" in a; n = int(a[a.index("--max") + 1]) if "--max" in a else 3000
    out = []
    for name, q, ok in T:
        body = {"model": "x", "messages": [{"role": "user", "content": q}], "max_tokens": n, "temperature": 0.0, "seed": 1,
                "chat_template_kwargs": {"enable_thinking": think}}
        t0 = time.time(); r = json.load(urllib.request.urlopen(urllib.request.Request(base + "/v1/chat/completions",
            json.dumps(body).encode(), {"Content-Type": "application/json"}), timeout=3600))
        c = r["choices"][0]; t = c["message"]["content"] or ""
        out.append({"test": name, "ok": ok(t), "tokens": r["usage"]["completion_tokens"], "s": round(time.time() - t0, 1), "finish": c["finish_reason"], "answer": t})
        print(name, out[-1]["ok"], out[-1]["tokens"], c["finish_reason"], flush=True)
    d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results", f"hard-{label}.json")
    json.dump(out, open(d, "w"), ensure_ascii=False, indent=1); print(f"{label}: {sum(x['ok'] for x in out)}/{len(out)}")
