# Makes the app's own photos four times larger and cuts out the people.
import torch,torch.nn as nn,numpy as np,cv2,glob,os,sys,time,onnxruntime as ort
from PIL import Image
A='/home/claude/athlth/ATHLTH/Assets.xcassets/'
class V(nn.Module):
    def __init__(s,f=64,n=32):
        super().__init__(); s.body=nn.ModuleList([nn.Conv2d(3,f,3,1,1),nn.PReLU(f)])
        for _ in range(n): s.body.append(nn.Conv2d(f,f,3,1,1)); s.body.append(nn.PReLU(f))
        s.body.append(nn.Conv2d(f,48,3,1,1)); s.up=nn.PixelShuffle(4)
    def forward(s,x):
        o=x
        for l in s.body: o=l(o)
        return s.up(o)+nn.functional.interpolate(x,scale_factor=4,mode='nearest')
m=V(); m.load_state_dict(torch.load('w/x4v3.pth',weights_only=True,map_location='cpu')['params']); m.eval()
se=ort.InferenceSession('w/isnet.onnx',providers=['CPUExecutionProvider'])
for n in sys.argv[1:]:
    f=max([p for p in glob.glob(A+n+'.imageset/*') if p.lower().endswith(('jpg','png'))],key=os.path.getsize); im=Image.open(f).convert('RGB'); a=np.array(im).astype(np.float32)/255; t0=time.time(); h,w=a.shape[:2]; T=300; P=16
    o=np.zeros((h*4,w*4,3),np.float32)
    with torch.inference_mode():
        for y in range(0,h,T):
            for x in range(0,w,T):
                y0,x0=max(0,y-P),max(0,x-P); y1,x1=min(h,y+T+P),min(w,x+T+P)
                r=m(torch.from_numpy(a[y0:y1,x0:x1].transpose(2,0,1)[None].copy()))[0].numpy().transpose(1,2,0)
                ye,xe=min(h,y+T),min(w,x+T); o[y*4:ye*4,x*4:xe*4]=r[(y-y0)*4:(ye-y0)*4,(x-x0)*4:(xe-x0)*4]
    o=np.clip(o,0,1); s=2 if max(h,w)<1700 else 2; o=cv2.resize(o,(w*s,h*s),interpolation=cv2.INTER_AREA); l=np.clip(cv2.resize(a,(w*s,h*s),interpolation=cv2.INTER_LANCZOS4),0,1); o=.72*o+.28*l
    Image.fromarray((o*255).round().astype('uint8')).save(f'up/{n}.png')
    q=cv2.resize(a,(1024,1024),interpolation=cv2.INTER_AREA); q=(q/max(q.max(),1e-6)-.5).transpose(2,0,1)[None].astype(np.float32)
    k=se.run(None,{se.get_inputs()[0].name:q})[0][0,0]; k=(k-k.min())/(k.max()-k.min()); k=cv2.resize(k,(w*s,h*s),interpolation=cv2.INTER_CUBIC)
    Image.fromarray((np.clip(k,0,1)*255).astype('uint8')).save(f'up/{n}_m.png'); print(n,w,h,round(time.time()-t0),flush=True)
