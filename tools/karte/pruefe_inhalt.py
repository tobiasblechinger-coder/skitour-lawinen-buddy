import pickle,sys,collections,numpy as np
from PIL import Image,ImageDraw
import os; sys.path[:0]=[os.path.join(os.path.dirname(os.path.abspath(__file__)),"..")]; import eigen_gelaende as g
from shapely.geometry import Polygon,LineString
O=pickle.load(open(sys.argv[1]+"obj.pkl","rb")); D=360/2**24; F=lambda p:[((x*D-g.LON0)*g.KX,(y*D-g.LAT0)*g.KY) for x,y in p]
dop=[(l,k,hex(t),len(p)) for l,k,t,p,n in O if k!="P" and any(a==b for a,b in zip(p,p[1:]))]; print("doppelte Punkte:",dop)
nz=collections.Counter((l,hex(t)) for l,k,t,p,n in O if k=="F" and abs(sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(p,p[1:]+p[:1])))==0); print("Flaechen ohne Inhalt",dict(nz))
bad=collections.Counter(l for l,k,t,p,n in O if k=="F" and len(p)>3 and not Polygon(p).is_valid); print("sich selbst beruehrend je Stufe",dict(sorted(bad.items())))
H,L,LK=pickle.load(open("terrain.pkl","rb"))
z=np.load(sys.argv[2])["laser"].astype(float); s=g.horn(z,10)[0]; loch=np.isnan(z)
q=2; n=(2000*q,1600*q)
ordn=[0x4b,0x10f01,0x10f07,0x10f06,0x10f02,0x10f03,0x10f04,0x10f05,0x10f08]; soll=np.digitize(np.where(np.isnan(s),0,s),[30,35,40,45]); innen=~np.isnan(s)&~loch
for lv in range(5):
    im=Image.new("L",n,0); d=ImageDraw.Draw(im)
    for r,t in enumerate(ordn):
        for l,k,ty,p,_ in O:
            if l==lv and k=="F" and ty==t: d.polygon([(x/10*q-.5,y/10*q-.5) for x,y in F(p)],fill=r+1)
    a=np.asarray(im)[q//2::q,q//2::q]; ist=np.where((a>=5)&(a<=8),a-4,0)
    e=np.abs(ist-soll)[innen]; st=(soll>0)&innen; m=(soll>=1)&innen&(ist==0); tief=(soll>=2)&innen&(ist==0)
    print("Stufe",lv,"unbemalt",int((a==0).sum()),"| gleich %.1f %%, hoechstens 1 Stufe daneben %.2f %%"%((e==0).mean()*100,(e<=1).mean()*100),"| km2 ab30/35/40/45 Karte",[round(float((ist>=i)[innen].sum()/1e4),1) for i in(1,2,3,4)],"Laser",[round(float((soll>=i)[innen].sum()/1e4),1) for i in(1,2,3,4)],"| >=35 als flach: %.2f %%"%(tief.sum()/((soll>=2)&innen).sum()*100),"| ohne Daten schraffiert %.1f %%, Schraffur auf Daten %.2f km2"%((a[loch]==9).mean()*100,(a[~loch]==9).sum()/1e4))
ka=sum(LineString(F(p)).length for l,k,t,p,_ in O if l==0 and k=="L" and t in(0x10e01,0x10e02))/1000; print("Hoehenlinien km Karte %.0f Quelle %.0f"%(ka,sum(x.length for v in L.values() for x in v)/1000))
# Höhenzahl jeder 100er-Linie gegen das Laserraster
ab=[]
for l,k,t,p,nm in O:
    if l==0 and t==0x10e01:
        for x,y in F(p)[::5]:
            i,j=int(y//10),int(x//10)
            if 0<=i<1600 and 0<=j<2000 and innen[i,j]: ab.append(abs(z[i,j]-float(nm)))
print("100er-Linien: Abweichung Median %.1f m, 99 %% %.1f m, Punkte %d"%(np.median(ab),np.percentile(ab,99),len(ab)))
print("Namen",sorted({nm for l,k,t,p,nm in O if k=="P"})[:12], "Sonderzeichen",sorted({c for o in O for c in o[4] if ord(c)>126}))
