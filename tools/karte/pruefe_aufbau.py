import sys,struct
d=open(sys.argv[1],"rb").read(); u16=lambda o,b=d:struct.unpack_from("<H",b,o)[0]; u32=lambda o,b=d:struct.unpack_from("<I",b,o)[0]
print("Groesse",len(d),"XOR",d[0],"Sig",d[0x10:0x17],"55AA",d[0x1fe:0x200].hex(),"Pruefsumme",d[0xf],"Summe mod256",sum(d[:512])&255,"Summe Datei",sum(d)&255)
print("Desc",d[0x49:0x5d],d[0x65:0x83],"Datum",d[0x39:0x40].hex(),"FAT-Start",d[0x40]); e1,e2,cl=d[0x61],d[0x62],u16(0x63); bs=1<<(e1+e2); print("Block",bs,"Cluster",cl,cl*(bs//512)*512)
print("Partition",d[0x1be:0x1ce].hex())
F={}; o=d[0x40]*512
o=0x400 if d[0x400]==1 else o
used={}
p=512
while p<len(d):
    if d[p]!=1: 
        if p>0x600 and d[p]!=1 and F: break
        p+=512; continue
    n=d[p+1:p+9].decode().strip()+"."+d[p+9:p+12].decode(); part=u16(p+0x10); sz=u32(p+0xc); bl=[u16(p+0x20+2*i) for i in range(240)]; bl=[b for b in bl if b!=0xffff]
    f=F.setdefault(n,[0,[]]); 
    if part&0xff00==part and part//256==0 or part==0: f[0]=sz
    f[1]+=bl; p+=512
for n,(s,b) in F.items():
    ok=b==list(range(b[0],b[0]+len(b))) if b else None
    print(n,s,"Bloecke",len(b),b[:1],b[-1:],"lueckenlos",ok,"passt",(len(b)==-(-s//bs)))
    for x in b: 
        assert x not in used,(n,x); used[x]=n
    if b: assert (b[-1]*bs+(s-1)%bs)<len(d)
    open(sys.argv[2]+n,"wb").write(d[b[0]*bs:b[0]*bs+s])
print("letzter Block endet",(max(used)+1)*bs,len(d))
