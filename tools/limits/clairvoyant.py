# Lower bounds from the recorded lookups: what would a clairvoyant (Belady) placement miss, against ours?
import array, lzma, struct, sys, bisect
from multiprocessing import Pool
NL, NE = 40, 384
import os, pathlib; R=pathlib.Path(__file__).resolve().parent.parent/"cache-sim/route.bin.xz"
raw=array.array("h", lzma.open(R).read()); by=[[] for _ in range(NL)]; i=0
while i<len(raw):
    l,k=raw[i],raw[i+1]; by[l].append(list(dict.fromkeys(x for x in raw[i+2:i+2+k] if x>=0))); i+=2+k
b=open(os.environ.get("DEEPSEEK_ROOT",os.path.expanduser("~/basalt"))+"/engine/data/profiles/deepseek41-40x384.prof","rb").read(); prof=[[] for _ in range(NL)]
for l,e in struct.iter_unpack("<HH", b[20:20+4*NL*NE]): prof[l].append(e)
def belady(a):
    L,cap,lim=a; seq=by[L]; pos=[[] for _ in range(NE)]
    for t,ids in enumerate(seq):
        for e in ids: pos[e].append(t)
    INF=10**9
    def nxt(e,t):
        p=pos[e]; j=bisect.bisect_right(p,t); return p[j] if j<len(p) else INF
    c=set(prof[L][:cap]); miss=0; sw=0
    for t,ids in enumerate(seq):
        m=[e for e in ids if e not in c]; miss+=len(m)
        m.sort(key=lambda e:nxt(e,t)); n=0
        for e in m:
            if n>=lim: break
            v=max(c,key=lambda x:nxt(x,t))
            if nxt(e,t)<nxt(v,t): c.remove(v); c.add(e); n+=1; sw+=1
    return miss/len(seq), sw/len(seq)
if __name__=="__main__":
    n=len(by[0]); tot=sum(sum(map(len,s)) for s in by)/n
    print(f"{n} steps, {tot:.0f} distinct experts per step")
    with Pool(8) as p:
        for name,cap,lim in (("GPU 104 places, 1 swap/step",104,1),("GPU 104, 3 swaps",104,3),("GPU 108, 1 swap",108,1),("GPU+RAM 255, any swaps",255,99),("GPU+RAM 240, any swaps",240,99)):
            r=p.map(belady,[(L,cap,lim) for L in range(NL)]); print(f"clairvoyant {name:28} misses/step {sum(x for x,_ in r):6.1f}  swaps {sum(y for _,y in r):5.1f}",flush=True)
    # how the union of experts grows with the number of rows verified together
    for w in (1,2,4,8,16,32):
        u=0;c=0
        for L in range(NL):
            s=by[L]
            for t in range(0,len(s)-w,w*7): 
                x=set(); 
                for q in s[t:t+w]: x.update(q)
                u+=len(x); c+=1
        print(f"{w:3} steps merged: {u/c*NL:6.0f} distinct experts = {u/c*NL/w:5.0f} per step")
