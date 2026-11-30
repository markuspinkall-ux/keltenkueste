import numpy as np
from PIL import Image
from scipy import ndimage as nd
img=Image.open('/mnt/user-data/uploads/89547d5a-image.png')
a=np.asarray(img)
fg=np.load('mask.npy')
H,W=fg.shape
pad=np.zeros((H+40,W+40),bool); pad[20:-20,20:-20]=fg   # Unterkante (Unterarm) wird abgerundet geschlossen
din=nd.distance_transform_edt(pad)[20:-20,20:-20]
dout=nd.distance_transform_edt(~pad)[20:-20,20:-20]
sd=din-dout   # >0 innen
S=2.0/1305.0
OX,OY=880.0,1300.0
RF=70.0
STEP=9
gy,gx=np.mgrid[0:H:STEP,0:W:STEP]
inside=fg[gy,gx]
# Randpunkte: innen, aber ein 4-Nachbar außen
ins_p=np.pad(inside,1)
nb_out=(~ins_p[:-2,1:-1])|(~ins_p[2:,1:-1])|(~ins_p[1:-1,:-2])|(~ins_p[1:-1,2:])
border=inside&nb_out
# Höhenprofil: runde Finger, gewölbter Handrücken
d=din[gy,gx]
dc=np.minimum(d,RF)
h=np.sqrt(np.maximum(dc*(2*RF-dc),0))+75.0*(1-np.exp(-np.maximum(d-RF,0)/80.0))
h[border]=0.0
# Randpunkte exakt auf die Kontur schieben (glatte Silhouette)
gyy,gxx=np.gradient(sd)
px=gx.astype(float); py=gy.astype(float)
bx=px[border]; by=py[border]
for _ in range(3):
    xi=np.clip(bx.round().astype(int),0,W-1); yi=np.clip(by.round().astype(int),0,H-1)
    g=np.stack([gxx[yi,xi],gyy[yi,xi]],1); gn=np.linalg.norm(g,axis=1,keepdims=True)+1e-6
    s=sd[yi,xi][:,None]
    bx,by=(np.stack([bx,by],1)-g/gn*s).T
px[border]=bx; py[border]=by
idx=-np.ones(inside.shape,int); idx[inside]=np.arange(inside.sum())
V2=np.stack([(px[inside]-OX)*S,(py[inside]-OY)*S],1)
UV=np.stack([px[inside]/W,py[inside]/H],1)
HT=h[inside]*S
BD=border[inside]
# Dreiecke aus Gitterzellen
faces=[]
I=idx
for (a_,b_,c_) in [((0,0),(0,1),(1,0)),((0,1),(1,1),(1,0))]:
    A=I[a_[0]:I.shape[0]-1+a_[0], a_[1]:I.shape[1]-1+a_[1]]
    B=I[b_[0]:I.shape[0]-1+b_[0], b_[1]:I.shape[1]-1+b_[1]]
    C=I[c_[0]:I.shape[0]-1+c_[0], c_[1]:I.shape[1]-1+c_[1]]
    ok=(A>=0)&(B>=0)&(C>=0)
    faces.append(np.stack([A[ok],B[ok],C[ok]],1))
F=np.concatenate(faces)
n=len(V2)
top=np.stack([V2[:,0],HT,V2[:,1]],1)
bot=np.stack([V2[:,0],-HT*0.95,V2[:,1]],1)
def normals(P,F):
    N=np.zeros_like(P); fn=np.cross(P[F[:,1]]-P[F[:,0]],P[F[:,2]]-P[F[:,0]])
    for k in range(3): np.add.at(N,F[:,k],fn)
    return N/(np.linalg.norm(N,axis=1,keepdims=True)+1e-9)
# Orientierung: Oberseite zeigt nach +y
Ft=F.copy()
nt=np.cross(top[Ft[:,1]]-top[Ft[:,0]],top[Ft[:,2]]-top[Ft[:,0]])
if nt[:,1].mean()<0: Ft=Ft[:,[0,2,1]]
Fb=Ft[:,[0,2,1]]
Nt=normals(top,Ft); Nb=normals(bot,Fb)
# Am Rand beide Seiten auf gemeinsame (seitliche) Normale setzen -> kein harter Saum
avg=Nt[BD]+Nb[BD]; avg/= (np.linalg.norm(avg,axis=1,keepdims=True)+1e-9)
Nt[BD]=avg; Nb[BD]=avg
with open('/home/claude/keltenkueste/assets/models/hand/gotteshand.obj','w') as f:
    f.write("# Gotteshand – aus der Tattoo-Textur extrudiert\n")
    for P in (top,bot):
        for p in P: f.write("v %.5f %.5f %.5f\n"%tuple(p))
    for P in (UV,UV):
        for u in P: f.write("vt %.5f %.5f\n"%(u[0],1.0-u[1]))
    for N in (Nt,Nb):
        for q in N: f.write("vn %.4f %.4f %.4f\n"%tuple(q))
    f.write("usemtl Ruecken\n")
    for t in Ft+1: f.write("f %d/%d/%d %d/%d/%d %d/%d/%d\n"%(t[0],t[0],t[0],t[1],t[1],t[1],t[2],t[2],t[2]))
    f.write("usemtl Handflaeche\n")
    for t in Fb+1+n: f.write("f %d/%d/%d %d/%d/%d %d/%d/%d\n"%(t[0],t[0],t[0],t[1],t[1],t[1],t[2],t[2],t[2]))
print("verts",2*n,"tris",2*len(F))
# Textur (ohne Alpha, Hintergrund mit Hautton füllen gegen Randsäume)
rgb=a[...,:3].astype(float); al=a[...,3]>128
skin=np.median(rgb[al & (rgb.mean(2)>150)],0); print("haut",skin)
rgb[~al]=skin
Image.fromarray(rgb.astype(np.uint8)).resize((1024,1365),Image.LANCZOS).save('/home/claude/keltenkueste/assets/models/hand/gotteshand.jpg',quality=88)
