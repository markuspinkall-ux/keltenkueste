import json,struct,numpy as np,sys
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
src,dst=sys.argv[1],sys.argv[2]
d=bytearray(open(src,'rb').read()); jl=struct.unpack('<I',d[12:16])[0]; j=json.loads(d[20:20+jl]); BIN=20+jl+8
CT={5121:np.uint8,5123:np.uint16,5125:np.uint32,5126:np.float32}; NC={"SCALAR":1,"VEC3":3,"VEC4":4,"MAT4":16}
def view(i):
    a=j['accessors'][i]; bv=j['bufferViews'][a['bufferView']]; off=BIN+bv.get('byteOffset',0)+a.get('byteOffset',0)
    n=NC[a['type']]; dt=np.dtype(CT[a['componentType']]); assert bv.get('byteStride',n*dt.itemsize)==n*dt.itemsize
    return off, np.frombuffer(bytes(d[off:off+a['count']*n*dt.itemsize]),dt).reshape(a['count'],n).copy()
p=j['meshes'][0]['primitives'][0]
_,P=view(p['attributes']['POSITION']); _,I=view(p['indices'])
oj,J=view(p['attributes']['JOINTS_0']); ow,Wt=view(p['attributes']['WEIGHTS_0'])
names=[j['nodes'][k]['name'].split(':')[1] for k in j['skins'][0]['joints']]
bi={n:i for i,n in enumerate(names)}
F=I.reshape(-1,3); n=len(P)
g=coo_matrix((np.ones(len(F)*3),(np.r_[F[:,0],F[:,1],F[:,2]],np.r_[F[:,1],F[:,2],F[:,0]])),shape=(n,n))
_,lab=connected_components(g,directed=False)
_,IBM=view(j['skins'][0]['inverseBindMatrices'])
JPOS={nm:np.linalg.inv(m.reshape(4,4).T)[:3,3] for nm,m in zip(names,IBM)}
armb=[bi[k] for k in names if any(s in k for s in ['Arm','Hand'])]   # Schulter bleibt
isarm=np.isin(J,armb)&(Wt>0)
has=isarm.any(1)
# Arm-Geometrie: alles seitlich der Schultergelenke oder vor dem Rumpf in Brust-/Bauchhöhe.
CX=JPOS['Hips'][0]
la,ra=JPOS['LeftArm'],JPOS['RightArm']
half=min(abs(la[0]-CX),abs(ra[0]-CX))-0.012
ytop=la[1]+0.12
ylow=min(JPOS['LeftForeArm'][1],JPOS['RightForeArm'][1],JPOS['LeftHand'][1],JPOS['RightHand'][1])-0.06
band=(P[:,1]>ylow)&(P[:,1]<ytop)
core=band&(np.abs(P[:,0]-CX)<half*0.75)
zfront=np.percentile(P[core,2],92)+0.012
print("Schulterbreite",round(half,3),"Band",round(ylow,3),round(ytop,3),"Rumpf vorn",round(zfront,3))
geo_arm=band&((np.abs(P[:,0]-CX)>half)|((P[:,2]>zfront)&(np.abs(P[:,0]-CX)>0.05)))
# Unterhalb von Ellbogen/Händen (Gürtel, Rock) nur, was deutlich seitlich herausragt
ylim=min(JPOS['LeftForeArm'][1],JPOS['RightForeArm'][1],JPOS['LeftHand'][1],JPOS['RightHand'][1])-0.01
geo_arm&=~((P[:,1]<ylim)&(np.abs(P[:,0]-CX)<half+0.05))
# Hängende Arme (Ruhepose Arme unten): weicher Übergang je nach Abstand zur Knochenkette
dv=la-JPOS['LeftHand']
soft=None
if abs(dv[1])>2*abs(dv[0]):
    def segd(X,a,b):
        ab=b-a; t=np.clip(((X-a)@ab)/(ab@ab),0,1); return np.linalg.norm(X-(a+t[:,None]*ab),axis=1)
    segs=[]
    for sd in ['Left','Right']:
        A,Fo,Hd=JPOS[sd+'Arm'],JPOS[sd+'ForeArm'],JPOS[sd+'Hand']
        # Hand: größerer Radius (Hände liegen oft vor der Knochenlinie)
        segs+= [segd(P,A,Fo),segd(P,Fo,Hd),segd(P,Hd,Hd+(Hd-Fo)/np.linalg.norm(Hd-Fo)*0.09)*0.8]
    dd=np.minimum.reduce(segs)
    soft=np.clip((0.05-dd)/(0.05-0.032),0,1)
    soft=soft*soft*(3-2*soft)
    geo_arm=soft>0.5
    print("hängende Arme (weicher Übergang)")
frac=np.bincount(lab,geo_arm)/np.bincount(lab)
geo_arm=np.where(frac[lab]>0.6,True,np.where(frac[lab]<0.15,False,geo_arm))
strip=has&~geo_arm
np.save("geo_arm.npy",geo_arm)
np.save('geo_arm.npy',geo_arm)
print("Armgewichte bei",has.sum(),"Vertices, entfernt bei",strip.sum())
def spine_for(y):
    return bi['Spine2'] if y>JPOS['Spine2'][1] else (bi['Spine1'] if y>JPOS['Spine1'][1] else (bi['Spine'] if y>JPOS['Spine'][1] else bi['Hips']))
if soft is not None:
    todo=np.nonzero(has)[0]
else:
    todo=np.nonzero(strip)[0]
for v in todo:
    keep=1.0 if soft is None else soft[v]
    if soft is None: keep=0.0
    sp=spine_for(P[v,1]); w={}
    for k in range(4):
        if Wt[v,k]<=0: continue
        if J[v,k] in armb:
            if keep>0: w[J[v,k]]=w.get(J[v,k],0)+Wt[v,k]*keep
            w[sp]=w.get(sp,0)+Wt[v,k]*(1-keep)
        else:
            w[J[v,k]]=w.get(J[v,k],0)+Wt[v,k]
    items=sorted(w.items(),key=lambda x:-x[1])[:4]
    J[v]=0; Wt[v]=0
    s_=sum(x[1] for x in items)
    for k,(jn,ww) in enumerate(items): J[v,k]=jn; Wt[v,k]=ww/s_
# Kopf (Ohren, Haare): keine Gewichte an Schulter/Arm/Hand oberhalb des Halses
head_b=bi['Head']; neck_b=bi['Neck']
upper=[bi[k] for k in names if any(t in k for t in ['Shoulder','Arm','Hand'])]
ny=JPOS['Neck'][1]; hy=JPOS['Head'][1]
nfix=0
for v in np.nonzero(P[:,1]>ny+0.004)[0]:
    bad=np.isin(J[v],upper)&(Wt[v]>0)
    if not bad.any(): continue
    tgt=head_b if P[v,1]>hy-0.01 else neck_b
    w={}
    for k in range(4):
        if Wt[v,k]<=0: continue
        jn=tgt if J[v,k] in upper else J[v,k]
        w[jn]=w.get(jn,0)+Wt[v,k]
    items=sorted(w.items(),key=lambda x:-x[1])[:4]
    J[v]=0; Wt[v]=0; s_=sum(x[1] for x in items)
    for k,(jn,ww) in enumerate(items): J[v,k]=jn; Wt[v,k]=ww/s_
    nfix+=1
print("Kopf-Vertices korrigiert:",nfix)
d[oj:oj+J.nbytes]=J.astype(J.dtype).tobytes(); d[ow:ow+Wt.nbytes]=Wt.astype(np.float32).tobytes()
open(dst,'wb').write(d)
