# Glatte Flächen je Neigungsklasse und Höhenlinien aus dem 10-m-Laserraster (Zeile 0 = Süden). Ergebnis in Metern ab Südwestecke.
import numpy as np, pickle, sys, time
from scipy import ndimage as nd
import contourpy
import os; sys.path[:0]=[os.path.join(os.path.dirname(os.path.abspath(__file__)),"..")]; import eigen_gelaende as g
from shapely.geometry import Polygon
from shapely import simplify
z=np.load(sys.argv[1])["laser"].astype(float); loch=np.isnan(z)
s=g.horn(z,10)[0]; s=np.where(np.isnan(s),0,s)
glatt=nd.gaussian_filter(s,0.6)                       # nur die Kanten, 6 m
fein=nd.zoom(glatt,2,order=1,grid_mode=True,mode="nearest"); fein=nd.gaussian_filter(fein,1.0)
xy=lambda n,st:(np.arange(n)+.5)*st
st=5; X,Y=xy(fein.shape[1],st),xy(fein.shape[0],st); out={}
gen=contourpy.contour_generator(X,Y,fein,fill_type="OuterOffset")
for t in (30,35,40,45):
    P=[]
    for pts,off in zip(*gen.filled(t,1e9)):
        r=[pts[a:b] for a,b in zip(off[:-1],off[1:])]; p=Polygon(r[0],[q for q in r[1:] if abs(Polygon(q).area)>300])
        if p.area<200: continue
        p=simplify(p,1.8,preserve_topology=True); P.append(p)
    out[t]=P
    roh=(s>=t).sum(); print(t,len(P),"Flächen",sum(len(p.exterior.coords)+sum(len(i.coords) for i in p.interiors) for p in P),"Punkte, Anteil %.2f statt %.2f km²"%(sum(p.area for p in P)/1e6,roh/1e4))
zz=np.where(loch,nd.gaussian_filter(np.where(loch,0,z),1.2)/np.maximum(nd.gaussian_filter((~loch).astype(float),1.2),1e-6),nd.gaussian_filter(np.where(loch,0,z),1.2)/np.maximum(nd.gaussian_filter((~loch).astype(float),1.2),1e-6)); zz[loch]=np.nan
c=contourpy.contour_generator(xy(z.shape[1],10),xy(z.shape[0],10),np.ma.masked_invalid(zz)); L={}
for h in range(780,2760,20): L[h]=[simplify(__import__("shapely").LineString(l),1.5) for l in c.lines(h) if len(l)>12]
print("Linien",sum(len(v) for v in L.values()),"Punkte",sum(len(l.coords) for v in L.values() for l in v))
lk=contourpy.contour_generator(xy(z.shape[1],10),xy(z.shape[0],10),np.pad(loch.astype(float),0),fill_type="OuterOffset"); LK=[]
for pts,off in zip(*lk.filled(0.5,9)):
    r=[pts[a:b] for a,b in zip(off[:-1],off[1:])]; p=simplify(Polygon(r[0],r[1:]),5,preserve_topology=True)
    if p.area>400: LK.append(p)
print("ohne Daten",len(LK),"Flächen %.0f km²"%(sum(p.area for p in LK)/1e6))
pickle.dump((out,L,LK),open("terrain.pkl","wb"))
