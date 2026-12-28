import sys,re,io,requests,pyarrow.parquet as pq,pyarrow as pa,pickle,threading
from concurrent.futures import ThreadPoolExecutor
B="https://overturemaps-us-west-2.s3.amazonaws.com/"; V='release/2026-12-16.0/'; W,S,E,N=10.985,47.31,11.25,47.454
loc=threading.local()
def get(url,a,b):
    if not hasattr(loc,'s'): loc.s=requests.Session()
    for k in range(4):
        try:
            r=loc.s.get(url,headers={"Range":"bytes=%d-%d"%(a,b)},timeout=40); r.raise_for_status(); return r.content
        except Exception as e:
            if k==3: raise
class F(io.RawIOBase):
    def __init__(s,k,n): s.u,s.n,s.p=B+k,n,0; s.end=get(s.u,max(0,n-2_000_000),n-1); s.a=n-len(s.end)
    def seekable(s): return True
    def readable(s): return True
    def seek(s,o,w=0): s.p=o if w==0 else s.p+o if w==1 else s.n+o; return s.p
    def tell(s): return s.p
    def read(s,n=-1):
        if n<0: n=s.n-s.p
        a=s.p; s.p=min(s.n,a+n)
        if n==0: return b''
        return s.end[a-s.a:a-s.a+n] if a>=s.a else get(s.u,a,min(s.n,a+n)-1)
def datei(kn):
    f=pq.ParquetFile(F(*kn),pre_buffer=True); m=f.metadata; c={m.schema.column(i).path:i for i in range(m.num_columns)}; T=[]
    for g in range(m.num_row_groups):
        s=lambda p:m.row_group(g).column(c['bbox.'+p]).statistics
        if s('xmin').min<=E and s('xmax').max>=W and s('ymin').min<=N and s('ymax').max>=S:
            t=f.read_row_group(g,columns=[x for x in ('id','geometry','bbox','subtype','class','names','source_tags','elevation','sources') if x in f.schema_arrow.names])
            b=t['bbox'].combine_chunks(); q=lambda p:b.field(p).to_numpy()
            T.append(t.filter(pa.array((q('xmin')<=E)&(q('xmax')>=W)&(q('ymin')<=N)&(q('ymax')>=S))))
    return T
for t in sys.argv[1:]:
    x=requests.get(B,params={"list-type":2,"prefix":V+t+"/"},timeout=30).text
    L=[(k,int(n)) for k,n in re.findall(r'<Key>([^<]+)</Key>.*?<Size>(\d+)</Size>',x)]
    with ThreadPoolExecutor(12) as p: T=[a for r in p.map(datei,L) for a in r]
    R=[r for a in T for r in a.to_pylist()]; pickle.dump(R,open("ov_"+t.split("=")[-1]+".pkl","wb")); print(t,len(R),flush=True)
