# Schreibt alles als OSM-XML für mkgmap. Flächen als Multipolygone, große vorher zerteilt.
import pickle,sys,itertools
from shapely import from_wkb,box
from shapely.geometry import Polygon,mapping
from shapely.ops import transform
from shapely.validation import make_valid
import os; sys.path[:0]=[os.path.join(os.path.dirname(os.path.abspath(__file__)),"..")]; import eigen_gelaende as g
LA,LO,KX,KY=g.LAT0,g.LON0,g.KX,g.KY; A=box(0,0,20000,16000)
ids=itertools.count(1); nodes={}; NO=[];WO=[];RO=[]
def node(x,y):
    k=(round(LO+x/KX,6),round(LA+y/KY,6))
    if k not in nodes: nodes[k]=next(ids); NO.append('<node id="%d" version="1" lat="%.6f" lon="%.6f"/>'%(nodes[k],k[1],k[0]))
    return nodes[k]
esc=lambda s:str(s).replace("&","&amp;").replace('"',"&quot;").replace("<","&lt;")
tg=lambda t:"".join('<tag k="%s" v="%s"/>'%(k,esc(v)) for k,v in t.items() if v not in(None,""))
def way(co,t):
    i=next(ids); WO.append('<way id="%d" version="1">%s%s</way>'%(i,"".join('<nd ref="%d"/>'%node(*c[:2]) for c in co),tg(t))); return i
def flaeche(p,t,k=1500):
    if p.is_empty: return
    if p.geom_type!="Polygon":
        for q in getattr(p,"geoms",[]): flaeche(q,t,k)
        return
    x0,y0,x1,y1=p.bounds
    if x1-x0>k or y1-y0>k:
        for i in range(int(x0//k),int(x1//k)+1):
            for j in range(int(y0//k),int(y1//k)+1): flaeche(p.intersection(box(i*k,j*k,i*k+k,j*k+k)),t,k+1)
        return
    if p.area<30: return
    if not p.interiors: way(p.exterior.coords,t); return
    o=way(p.exterior.coords,{}); inn=[way(r.coords,{}) for r in p.interiors]
    RO.append('<relation id="%d" version="1"><member type="way" ref="%d" role="outer"/>%s%s</relation>'%(next(ids),o,"".join('<member type="way" ref="%d" role="inner"/>'%i for i in inn),tg({"type":"multipolygon",**t})))
def linie(p,t):
    if p.geom_type=="LineString":
        if p.length>5: way(p.coords,t)
    else:
        for q in getattr(p,"geoms",[]): linie(q,t)
H,L,LK=pickle.load(open("terrain.pkl","rb"))
for t,P in H.items():
    for p in P: flaeche(p if p.is_valid else make_valid(p),{"hang":t})
for h,X in L.items():
    for l in X: linie(l,{"hoehe":100 if h%100==0 else 20,"ele":h})
for p in LK: flaeche(p if p.is_valid else make_valid(p),{"flaeche":"leer"})
flaeche(A,{"grund":"ja"},20001)
geo=lambda r:transform(lambda x,y:((x-LO)*KX,(y-LA)*KY),from_wkb(r["geometry"]))
nm=lambda r:(r.get("names") or {}).get("primary"); R=lambda t:pickle.load(open("ov_%s.pkl"%t,"rb"))
def clip(r): 
    q=geo(r); q=q if q.is_valid else make_valid(q); return q.intersection(A)
for r in R("land"):
    if r["subtype"]=="forest" or r["class"]=="wood": flaeche(clip(r).simplify(4),{"hang":"wald"})
    elif r["class"]=="peak" and nm(r):
        q=geo(r).representative_point()
        if A.contains(q): NO.append('<node id="%d" version="1" lat="%.6f" lon="%.6f">%s</node>'%(next(ids),LA+q.y/KY,LO+q.x/KX,tg({"punkt":"gipfel","name":nm(r),"ele":r.get("elevation")})))
for r in R("water"):
    q=clip(r)
    if "Polygon" in q.geom_type: flaeche(q,{"flaeche":"wasser"})
    elif r["class"] in("stream","river"): linie(q.simplify(3),{"weg":"bach"})
for r in R("land_use"):
    if r["class"]=="residential": flaeche(clip(r),{"flaeche":"ort"})
    if r["class"] in("sled","skitour") and "Line" in from_wkb(r["geometry"]).geom_type: linie(clip(r).simplify(2),{"weg":{"sled":"rodel","skitour":"skitour"}[r["class"]],"name":nm(r)})
W={**dict.fromkeys(("motorway","trunk","primary","secondary","tertiary","unclassified","residential"),"strasse"),**dict.fromkeys(("track","service"),"fahrweg"),**dict.fromkeys(("path","footway","steps","cycleway"),"pfad")}
for r in R("segment"):
    if r["class"] in W: linie(clip(r).simplify(2),{"weg":W[r["class"]],"name":nm(r)})
with open("karte.osm","w",encoding="utf-8") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<osm version="0.6" generator="x">\n<bounds minlat="%f" minlon="%f" maxlat="%f" maxlon="%f"/>\n'%(LA,LO,LA+16000/KY,LO+20000/KX)); f.write("\n".join(NO+WO+RO)); f.write("\n</osm>\n")
print(len(NO),"Punkte",len(WO),"Wege",len(RO),"Relationen")
