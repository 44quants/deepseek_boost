# growchat.py: needs a server with CTX=262144 on port 8080; takes about 11 minutes. One growing chat: 60k, 125k, 190k, 250k tokens. At each size: reading speed, writing speed, and does it still find a fact from the start?
import json,urllib.request,time,glob,os
src=''.join(open(f,errors='replace').read() for f in sorted(glob.glob(os.environ.get('BASALT',os.environ.get('DEEPSEEK_ROOT',os.path.expanduser('~/basalt'))+'/engine')+'/src/**/*.cpp',recursive=True)))
def ask(ms,n):
    b={"messages":ms,"max_tokens":n,"temperature":0,"reasoning_effort":"none","stream":True,"stream_options":{"include_usage":True}}
    t=time.time(); r=urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8080/v1/chat/completions',json.dumps(b).encode(),{'Content-Type':'application/json'}),timeout=1500)
    first=None; txt=''; u={}
    for l in r:
        if not l.startswith(b'data: {'): continue
        d=json.loads(l[6:]); u=d.get('usage') or u
        c=(d.get('choices') or [{}])[0].get('delta',{}).get('content')
        if c: first=first or time.time(); txt+=c
    return txt,u,first-t,time.time()-first
ms=[]; pos=0; first=True
for size in (60000,125000,190000,250000):
    have=0 if first else u['prompt_tokens']+u['completion_tokens']
    n=int((size-have)*3.0); part=src[pos:pos+n]; pos+=n
    q=("Remember: the storage room code is 7KQ-4182.\n" if first else "")+"More source code:\n"+part+"\n\nFirst write the storage room code I gave you at the start. Then explain in about 250 words what the last function in this code does."
    first=False; ms.append({"role":"user","content":q}); txt,u,a,b=ask(ms,400); ms.append({"role":"assistant","content":txt})
    new=u['prompt_tokens']-u['prompt_tokens_details']['cached_tokens']
    print(f"chat {u['prompt_tokens']} tok | new {new} read in {a:.0f} s = {new/a:.0f} tok/s | wrote {u['completion_tokens']} at {u['completion_tokens']/b:.1f} tok/s | code found: {'7KQ-4182' in txt} | {txt[:70]!r}",flush=True)
