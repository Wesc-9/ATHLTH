from lib import *
import glob,base64,sys
from PIL import ImageFilter
A='/home/claude/athlth/ATHLTH/Assets.xcassets/'
def smooth(y,a,b): t=np.clip((y-a)/(b-a),0,1); return t*t*(3-2*t)
def curve(c,k): c=np.clip(c,0,1); return c+k*(c-.5)*(1-np.abs(2*c-1))*2*c*(1-c)*2
def load(n):
    u=np.array(Image.open(f'up/{n}.png')).astype(np.float32)/255; m=np.array(Image.open(f'up/{n}_m.png')).astype(np.float32)/255
    f=max([p for p in glob.glob(A+n+'.imageset/*') if p.lower().endswith(('jpg','png'))],key=os.path.getsize)
    o=np.array(Image.open(f).convert('RGB').resize((u.shape[1],u.shape[0]),Image.LANCZOS)).astype(np.float32)/255
    return .62*u+.38*o,m
def place(a,s,x,y,W,H,fill=None):
    """Scale and move; outside the photo the border colours continue."""
    M=np.float32([[s,0,x],[0,s,y]]); return cv2.warpAffine(a,M,(W,H),flags=cv2.INTER_AREA if s<1 else cv2.INTER_CUBIC,borderMode=cv2.BORDER_REPLICATE if fill is None else cv2.BORDER_CONSTANT,borderValue=fill or 0)
def tone(c,sat,warm,gain):
    g=(c@np.float32([.3,.59,.11]))[...,None]; c=g+(c-g)*sat; c=c*np.float32([1+.07*warm,1,1-.11*warm])*gain; return np.clip(c,0,1.4)
def scene(n,s,x,y,W=1320,H=2868,bgdim=.72,sat=.92,warm=1,gain=1.12,blur=9,psat=1,pwarm=.3,top=(150,820),bot=(1450,2150),cut=True,back=None):
    a,m=load(n); s=s/2   # the photos are stored twice as large
    if cut:
        k=cv2.GaussianBlur(m,(0,0),2); w=(1-np.clip(k*1.25,0,1))[...,None]+1e-4; sg=blur/s
        b=cv2.GaussianBlur(a*w,(0,0),sg)/np.maximum(cv2.GaussianBlur(w,(0,0),sg)[...,None],1e-4)
        far=cv2.resize(cv2.GaussianBlur(cv2.resize(a*w,None,fx=.125,fy=.125,interpolation=cv2.INTER_AREA),(0,0),30)/np.maximum(cv2.GaussianBlur(cv2.resize(w,None,fx=.125,fy=.125,interpolation=cv2.INTER_AREA),(0,0),30)[...,None],1e-4),(a.shape[1],a.shape[0]))
        r=np.clip(cv2.GaussianBlur(w[...,0],(0,0),sg)*2.2,0,1)[...,None]; b=b*r+far*(1-r)
        # the old sky is taken out of the thin edge around the hair
        e=m[...,None]; near=cv2.GaussianBlur(a*w,(0,0),5)/np.maximum(cv2.GaussianBlur(w,(0,0),5)[...,None],1e-4); near=near*r+far*(1-r)
        inner=cv2.GaussianBlur(cv2.erode((m>.9).astype(np.float32),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(61,61))),(0,0),6); dist=np.sqrt(((cv2.GaussianBlur(a,(0,0),1.2)-near)**2).sum(2)); m=m*np.maximum(inner,smooth(dist,.07,.24)); e=m[...,None]
        f=np.clip((a-(1-e)*near)/np.maximum(e,.12),0,1); a=np.where(e<.985,f,a)
        core=cv2.GaussianBlur(cv2.erode((m>.97).astype(np.float32),np.ones((9,9))),(0,0),3)[...,None]; soft_=cv2.GaussianBlur(a,(0,0),5); a=np.where(a>soft_,soft_+(a-soft_)*(.35+.65*core),a)*(1-(1-core)*.10)
    else: b=a
    bs,bx,by=(back[0]/2,back[1],back[2]) if back else (s,x,y)
    B=place(b,bs,bx,by,W,H); yy=np.arange(H,dtype=np.float32)
    if by>0:   # calm sky above the photo
        t=cv2.GaussianBlur(B[by+4:by+90].mean(0)[None],(0,0),W/7)[0]; k=smooth(yy,by-10,by+320)[:,None,None]; B=np.where(yy[:,None,None]<by+320,B*k+t[None]*(1-k),B)
    B=tone(B,sat,warm,bgdim)
    d=1-smooth(yy,*top); d=np.maximum(d**1.15,smooth(yy,*bot)); vx=1-.5*smooth(np.abs(np.linspace(-1,1,W)),.35,1.1)
    ink=np.float32([.020,.018,.017]); K=((1-d)[:,None]*vx[None])[...,None]; C=B*K+ink*(1-K)
    if cut:
        P=place(a,s,x,y,W,H,(0,0,0)); Mk=place(m,s,x,y,W,H,(0,)); Mk=np.clip((Mk-.16)/.80,0,1)
        P=tone(P,psat,pwarm,gain); pd=np.maximum(0,smooth(yy,*bot)); pk=((1-pd)[:,None]*(1-.22*smooth(np.abs(np.linspace(-1,1,W)),.6,1.1))[None])
        Mk=Mk*smooth(yy,y-1,y+46)[:,None] if y>0 else Mk
        C=C*(1-Mk[...,None])+(P*pk[...,None]+ink*(1-pk[...,None]))*Mk[...,None]
    # soft bloom from the light places
    l=cv2.resize(np.clip(C-.62,0,1),None,fx=.25,fy=.25,interpolation=cv2.INTER_AREA); C=C+cv2.resize(cv2.GaussianBlur(l,(0,0),22),(W,H))*.55
    return np.clip(C,0,1)
def body(w,h,key='P',cam=44):
    """The phone without a picture, rendered once with fine light."""
    f=f'{D}/{key}.png'
    if not os.path.exists(f):
        Image.new('RGB',(1320,2868),(20,20,21)).save(f'{D}/tex_blank','PNG'); R0=[dict(rot=[0,0,0],loc=[0,0,0])]
        render(key,w,h,R0,['blank'],lens=85,cam=[0,0,cam],samples=160,metal=[.44,.405,.365],rough=.24,
          lights=[soft(-1,7,9,30,3.0,WARM),soft(1,8,7,30,2.5,IVORY),soft(-1,-7,6,30,2.6,WARM),soft(1,-7,6,30,1.8,WARM),dict(loc=[0,18,5],to=[0,6,0],size=[18,7],power=3.0*math.pi*18*7,col=IVORY)])
    return np.array(Image.open(f)).astype(np.float32)/255,json.load(open(f.replace('.png','.json')))[0]
