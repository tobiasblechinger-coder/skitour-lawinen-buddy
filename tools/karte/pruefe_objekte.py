# Unabhängiger Leser: TRE/RGN/LBL/TYP, jedes Objekt in jeder Zoomstufe
import struct,sys,collections,pickle
P=sys.argv[1] if len(sys.argv)>1 else "sub_"
T,R,L=[open(P+"74310001."+x,"rb").read() for x in("TRE","RGN","LBL")]
u8=lambda b,o:b[o]; u16=lambda b,o:struct.unpack_from("<H",b,o)[0]; u32=lambda b,o:struct.unpack_from("<I",b,o)[0]; u24=lambda b,o:b[o]|b[o+1]<<8|b[o+2]<<16
s24=lambda b,o:(lambda v:v-(1<<24) if v>>23 else v)(u24(b,o)); s16=lambda b,o:struct.unpack_from("<h",b,o)[0]
for n,b in(("TRE",T),("RGN",R),("LBL",L)): print(n,"Kopf",u16(b,0),b[2:12],"gesperrt",b[13]); assert b[2:12]==b"GARMIN "+n.encode()
N,E,S_,W=[s24(T,0x15+3*i) for i in range(4)]; deg=360/2**24; print("Grenzen N %.4f O %.4f S %.4f W %.4f"%(N*deg,E*deg,S_*deg,W*deg),"Karten-ID",u32(T,0x74))
lo,ls,so,ss=[u32(T,0x21+4*i) for i in range(4)]; lev=[(T[lo+4*i]&15,T[lo+4*i]>>7,T[lo+4*i+1],u16(T,lo+4*i+2)) for i in range(ls//4)]; print("Stufen (Nr,vererbt,Bits,Teile)",lev)
eo,es,er=u32(T,0x7c),u32(T,0x80),u16(T,0x84); vo,vs,vr=u32(T,0x8a),u32(T,0x8e),u16(T,0x92); print("ext",eo,es,er,"Uebersicht",vo,vs,vr,[u16(T,0x94+2*i) for i in range(3)])
OV=[tuple(T[vo+vr*i:vo+vr*i+vr]) for i in range(vs//vr)]
sub=[];o=so
for k,(nr,inh,bits,n) in enumerate(lev):
    for i in range(n):
        w=u16(T,o+10); s=dict(rgn=u24(T,o),fl=T[o+3],lon=s24(T,o+4),lat=s24(T,o+7),w=w&0x7fff,h=u16(T,o+12),last=w>>15,lev=nr,bits=bits); o+=14
        if k<len(lev)-1: s["next"]=u16(T,o); o+=2
        sub.append(s)
endrgn=u24(T,o); print("Teile",len(sub),"Tabelle",o+4-so if o+4-so==ss else (o-so,ss)); 
nsub=len(sub); 
for i,s in enumerate(sub):
    if "next" in s: assert 1<=s["next"]<=nsub and sub[s["next"]-1]["lev"]<s["lev"],i
rd,rs=u32(R,0x15),u32(R,0x19); ea,el,ep=[(u32(R,x),u32(R,x+4)) for x in(0x1d,0x39,0x55)]; print("RGN Daten",rd,rs,"Flaechen",ea,"Linien",el,"Punkte",ep,"Datei",len(R)); assert rd+rs<=len(R) and all(a+b<=len(R) for a,b in(ea,el,ep))
ext=[(u32(T,eo+er*i),u32(T,eo+er*i+4),u32(T,eo+er*i+8)) for i in range(es//er)]; print("ext-Zeilen",len(ext),"letzte",ext[-1])
lb,lz,lm=u32(L,0x15),u32(L,0x19),L[0x1d]; enc=L[0x1e]; print("Texte",lb,lz,"Faktor",lm,"Kodierung",enc,"Codepage",u16(L,0xaa)); 
po,pz,pm=u32(L,0x57),u32(L,0x5b),L[0x5f]
def label(o):
    if o&0x400000:
        a=po+((o&0x3fffff)<<pm); assert a+3<=po+pz; o=u24(L,a)
    o&=0x3fffff
    if not o: return ""
    a=lb+(o<<lm); assert a<lb+lz,("Text ausserhalb",o)
    e=L.index(b"\0",a); assert e<=lb+lz; return L[a:e].decode("cp1252")
class BS:
    def __init__(s,b): s.b=b; s.p=0; s.n=len(b)*8
    def g(s,k):
        v=0
        for i in range(k): v|=(s.b[s.p>>3]>>(s.p&7)&1)<<i; s.p+=1
        return v
def linie(b,ext,x,y,sh):
    q=BS(b[1:]); xb,yb=b[0]&15,b[0]>>4; W_=lambda n:2+(n if n<=9 else 2*n-9); xb,yb=W_(xb),W_(yb)
    sx=q.g(1); nx=q.g(1) if sx else 0; sy=q.g(1); ny=q.g(1) if sy else 0
    if ext: q.g(1)
    xb+=not sx; yb+=not sy
    def d(w,same,neg):
        if same: v=q.g(w); return -v if neg else v
        t=0; h=1<<(w-1)
        while 1:
            v=q.g(w)
            if v==h: t+=h-1; continue
            return v+t if v<h else (v-2*h)-t
    pts=[(x,y)]
    while q.n-q.p>=xb+yb:
        dx=d(xb,sx,nx); dy=d(yb,sy,ny)
        if dx==0 and dy==0: 
            if q.n-q.p<8: break
            NUL.append((len(pts),(q.n-q.p),b.hex()[:60],xb,yb,sx,sy))
        x+=dx<<sh; y+=dy<<sh; pts.append((x,y))
    return pts
NUL=[];OBJ=[]; C=collections.Counter(); fehl=collections.Counter(); weit=0
def rand(p,s,i):
    global weit
    m=1<<(24-s["bits"])
    if any(not(W-m*2<=x<=E+m*2 and S_-m*2<=y<=N+m*2) for x,y in p): fehl["ausserhalb Karte"]+=1
    if any(abs(x-s["lon"])>((s["w"]+2)*m) or abs(y-s["lat"])>((s["h"]+2)*m) for x,y in p): fehl["ausserhalb Teil"]+=1
for k,(base,ln) in enumerate((ea,el)):
    assert ext[-1][k]==ln or len(ext)==nsub,(ext[-1],ln)
    for i,s in enumerate(sub):
        a=ext[i][k]; b=ext[i+1][k] if i+1<len(ext) else ln; assert a<=b<=ln; o=base+a; e=base+b; sh=24-s["bits"]
        while o<e:
            t=0x10000|R[o]<<8|(R[o+1]&31); fl=R[o+1]; x=s["lon"]+(s16(R,o+2)<<sh); y=s["lat"]+(s16(R,o+4)<<sh); o+=6
            if R[o]&1: n=R[o]>>1; o+=1
            else: n=u16(R,o)>>2; o+=2
            assert o+n<=e and not fl&0x80; p=linie(R[o:o+n],1,x,y,sh); o+=n; name=""
            if fl&0x20: name=label(u24(R,o)); o+=3
            if len(p)<(3 if k==0 else 2): fehl["zu wenig Punkte %d"%k]+=1
            rand(p,s,i); OBJ.append((s["lev"],"FL"[k],t,p,name)); C[s["lev"],"FL"[k],hex(t)]+=1
        assert o==e,("Laenge",i,o,e)
# normale Objekte
pt=0
for i,s in enumerate(sub):
    a=s["rgn"]; b=sub[i+1]["rgn"] if i+1<nsub else rs
    if i+1==nsub: b=min(rs,endrgn) if endrgn else rs
    if not s["fl"]: assert a==b,(i,a,b); continue
    sh=24-s["bits"]; kinds=[f for f in(16,32,64,128) if s["fl"]&f]; o=rd+a; off=[o+2*(len(kinds)-1)]+[o+u16(R,o+2*j) for j in range(len(kinds)-1)]+[rd+b]
    for j,f in enumerate(kinds):
        o,e=off[j],off[j+1]; assert o<=e
        while o<e:
            t=R[o]
            if f in(16,32):
                v=u24(R,o+1); x=s["lon"]+(s16(R,o+4)<<sh); y=s["lat"]+(s16(R,o+6)<<sh); o+=8; st=0
                if v>>23: st=R[o]; o+=1
                rand([(x,y)],s,i); C[s["lev"],"P",hex(t<<8|st)]+=1; OBJ.append((s["lev"],"P",t<<8|st,[(x,y)],label(v)))
            else:
                v=u24(R,o+1); x=s["lon"]+(s16(R,o+4)<<sh); y=s["lat"]+(s16(R,o+6)<<sh); o+=8
                if t&0x80: n=u16(R,o); o+=2
                else: n=R[o]; o+=1
                p=linie(R[o:o+n+1],0,x,y,sh); o+=n+1; ty=t&(0x3f if f==64 else 0x7f); rand(p,s,i); C[s["lev"],"L" if f==64 else "F",hex(ty)]+=1; OBJ.append((s["lev"],"L" if f==64 else "F",ty,p,label(v)))
        assert o==e
tab=collections.defaultdict(dict)
for (l,a,t),n in C.items(): tab[a,t][l]=n
for k in sorted(tab): print(k,dict(sorted(tab[k].items())))
print("Null",len(NUL),NUL[:8]);print("Objekte",len(OBJ),"max Punkte",max(len(p[3]) for p in OBJ),"FEHLER",dict(fehl)); pickle.dump(OBJ,open(P+"obj.pkl","wb"))
Y=open(P+"00000TYP.TYP" if len(sys.argv)<3 else P+sys.argv[2],"rb").read(); print("TYP Kopf",u16(Y,0),Y[2:12],"Codepage",u16(Y,0x15),"FID",u16(Y,0x2f),"PID",u16(Y,0x31)); 
D=[(u32(Y,0x17+8*i),u32(Y,0x1b+8*i)) for i in range(3)]; I=[(u32(Y,o),u16(Y,o+4),u32(Y,o+6)) for o in(0x33,0x3d,0x47)]; print(D,I); assert all(a+b<=len(Y) for a,b in D)
for n,(o,z,l),(da,dl) in zip("PLF",I,D):
    X=set()
    for i in range(l//z if z else 0):
        v=u16(Y,o+z*i); a=int.from_bytes(Y[o+z*i+2:o+z*i+z],"little"); assert a<dl; st=v&31; ty=v>>5; X.add((0x10000|(ty&0xff)<<8|st) if v&0x2000 or ty>>8 else (ty if n!="P" else ty<<8|st))
    print("TYP",n,sorted(map(hex,X)),"ohne Stil:",sorted({hex(b[2]) for b in OBJ if b[1]==n}-set(map(hex,X))))
