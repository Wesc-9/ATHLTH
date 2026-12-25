import json,subprocess,os,math,numpy as np,cv2
from PIL import Image,ImageDraw
D=os.path.dirname(os.path.abspath(__file__)); R='/home/claude/store-shots/store-screenshots/'
def screen(name,white_bar=False):
    """App picture with rounded corners and the black island."""
    im=Image.open(R+name).convert('RGB'); W,H=im.size; k=2
    m=Image.new('L',(W*k,H*k),0); r=223*k; n=60; p=2.35; pts=[]
    for q,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for i in range(n+1):
            a=i/n*math.pi/2; a=a if q%2==0 else math.pi/2-a
            pts.append((W*k/2+sx*(W*k/2-r+r*max(math.cos(a),0)**(2/p)),H*k/2+sy*(H*k/2-r+r*max(math.sin(a),0)**(2/p))))
    ImageDraw.Draw(m).polygon(pts,fill=255); m=m.resize((W,H),Image.LANCZOS)
    i=Image.new('L',(W*k,300),0); ImageDraw.Draw(i).rounded_rectangle((470*k,42*k,850*k,152*k),55*k,fill=255); i=i.resize((W,150),Image.LANCZOS)
    im.paste((0,0,0),(0,0),i); im=im.convert('RGBA'); im.putalpha(m); return im
def tex(name):
    f=f'{D}/tex_{name}'; 
    if not os.path.exists(f): s=screen(name); b=Image.new('RGB',s.size,(0,0,0)); b.paste(s,(0,0),s); b.save(f)
    return f
def soft(side,z,w,h,rad,col,y=1,x=13): return dict(loc=[side*x,y,z],to=[0,0,0],size=[w,h],power=rad*math.pi*w*h,col=col)
WARM=[1,.80,.56]; IVORY=[1,.93,.84]; COOL=[.86,.92,1]
LIGHTS=[soft(-1,7,9,30,2.6,WARM),soft(1,8,7,30,1.9,IVORY),soft(-1,-7,6,30,2.2,WARM),soft(1,-7,6,30,1.3,IVORY),dict(loc=[0,18,5],to=[0,6,0],size=[18,7],power=2.4*math.pi*18*7,col=IVORY)]
def render(out,w,h,phones,names,**k):
    """Render, then lay the real app pictures over the screens so the text stays sharp."""
    j=dict(out=f'{D}/{out}.png',w=w,h=h,samples=k.pop('samples',40),phones=[dict(tex=tex(n),**p) for p,n in zip(phones,names)],lights=k.pop('lights',LIGHTS),**k)
    f=f'{D}/{out}.job'; json.dump(j,open(f,'w')); r=subprocess.run([D+'/bl/bin/python',D+'/phone.py',f],capture_output=True,text=True)
    assert os.path.exists(j['out']),r.stderr[-800:]
    im=np.array(Image.open(j['out']).convert('RGBA')).astype(np.float32); q=json.load(open(j['out'].replace('.png','.json')))
    for c,n in list(zip(q,names)):
        if n=='blank': continue
        s=np.array(screen(n)).astype(np.float32); s[...,:3]*=s[...,3:]/255; hh,ww=s.shape[:2]; K=3
        M=cv2.getPerspectiveTransform(np.float32([(0,0),(ww,0),(ww,hh),(0,hh)]),np.float32(c)*K)
        o=np.zeros((h*K,w*K,4),np.float32); o=cv2.warpPerspective(s,M,(w*K,h*K),flags=cv2.INTER_AREA if 0 else cv2.INTER_CUBIC); o=np.clip(cv2.resize(o,(w,h),interpolation=cv2.INTER_AREA),0,255)
        yield_mask=k.get('mask'); a=o[...,3:]/255
        im[...,:3]=im[...,:3]*(1-a)+o[...,:3]; im[...,3:]=np.maximum(im[...,3:],o[...,3:])
    r=Image.fromarray(np.clip(im,0,255).astype('uint8'),'RGBA'); r.save(j['out']); return r
