# Fits the time of a step to the logged step times, and predicts the speed if experts never had to be waited for (docs/turbo.md)
import re, numpy as np
t=open(__import__("pathlib").Path(__file__).resolve().parents[2]/"results/logs/engine-steptimes-and-placement.log").read()
# only the final build (after 23:28:52) with verify off
rows=[]
for l in t.splitlines():
    m=re.match(r"\S+ (\d+):(\d+):(\d+) steptimes: wall ([\d.]+) ms/step, window ([\d.]+) \| wait-ids ([\d.]+) plan ([\d.]+) launch ([\d.]+) cpu-join ([\d.]+) file ([\d.]+) peer ([\d.]+) \| distinct (\d+): main (\d+) peer (\d+) cpu (\d+) file ([\d.]+)",l)
    if m:
        g=[float(x) for x in m.groups()]; s=g[0]*3600+g[1]*60+g[2]
        if s>23*3600+31*60+50 : rows.append(g[3:])
a=np.array(rows); print(len(a),"samples; medians wall %.1f window %.2f cpu %.0f file %.1f"%tuple(np.median(a[:,[0,1,11,12]],axis=0)))
keep=a[:,0]<135; a=a[keep]
wall,win,cpu,fil=a[:,0],a[:,1],a[:,11],a[:,12]
X=np.c_[np.ones(len(a)),win,cpu,fil]; c,*_=np.linalg.lstsq(X,wall,rcond=None); r=wall-X@c
print("wall = %.1f + %.2f*window + %.2f*cpu_experts + %.2f*ssd_experts   (R2 %.3f, rms %.1f ms)"%(*c,1-r.var()/wall.var(),(r**2).mean()**.5))
W=3.2; f=lambda q,s:c[0]+c[1]*W+c[2]*q+c[3]*s
q,s=np.median(cpu),np.median(fil)
print("typical step %.1f ms"%f(q,s))
for n,(x,y) in {"no SSD reads (128 GB RAM)":(q+s,0),"clairvoyant placement":(37,4.4),"misses -40% (prior .1)":(q*.6,s*.6),"misses -77% (prior .1 + skip 3)":(q*.23,s*.23),"SSD -80%, RAM -40%":(q*.6,s*.2),"zero misses":(0,0)}.items(): print("%-34s %5.1f ms  x%.2f"%(n,f(x,y),f(q,s)/f(x,y)))
for g in (28,42.5): print("at %.1f tok/s today: 300 needs %.1f ms a step"%(g,f(q,s)*g/300))
