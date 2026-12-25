import json,subprocess,sys,math,os,cv2,numpy as np
from PIL import Image,ImageDraw
import lib
D=lib.D; R=lib.R
TONE=dict(wall=[.76,.695,.61],stone=[.80,.74,.66],metal=[.62,.53,.42],sky=[.97,.935,.89],fill=.74)
SUN=dict(dir=[-.62,.72,.80],power=3.05,soft=1.2,col=[1,.875,.71],at=[0,5,-2],window=[(-60,-3.2,-60,60),(3.6,60,-60,60),(-3.2,3.6,7.5,60),(-3.2,3.6,-60,-6.5)])
S=dict(
phone=dict(TONE,kind='phone',w=1320,h=2868,app='iphone-home-en.png',unit=1.9,rot=[-3,-15,0],loc=[0,8.13,0],view=27.6,mid=10.4,eye=14,floor=-1.05,back=-3.0,rest=1,blocks=[(-3.1,3.1,-.52,0,-1.6,1.6),(-4.9,4.9,-1.05,-.52,-2.7,2.7)],sun=SUN),
pad=dict(TONE,kind='pad',w=2064,h=2752,app='ipad-home-en.png',unit=3.3,rot=[-3,-13,0],loc=[0,14.02,0],view=48,mid=19.0,eye=23,floor=-.95,back=-3.0,rest=1,blocks=[(-4.2,4.2,-.48,0,-1.4,1.4),(-6.2,6.2,-.95,-.48,-2.3,2.3)],sun=dict(SUN,at=[.3,4.4,-2],window=[(-60,-4,-60,60),(4.4,60,-60,60),(-4,4.4,7.2,60),(-4,4.4,-60,-6.5)])),
watch=dict(TONE,kind='watch',cards=[([-9,4,7],[4,16],5.5,[1,.95,.88]),([9.5,5,5],[2.2,14],4.2,[1,.93,.84]),([0,15,6],[14,4],3.6,[1,.96,.9]),([-3,1,16],[1.6,9],1.6,[1,.96,.92]),([14,2,-2],[3,14],2.2,[1,.86,.7])],w=1320,h=2868,app='watch-home-en.png',unit=.86,rot=[-3,-15,0],loc=[-.22,3.36,1.2],view=13.7,mid=5.1,eye=6.3,floor=-1.05,back=-6.2,rest=1,blocks=[(-3.0,3.0,-.52,0,-5.2,2.6),(-4.9,4.9,-1.05,-.52,-6.1,3.6)],sun=dict(SUN,at=[0,4.6,-3])),
)
def go(k,scale=1,samples=24,**over):
    j={**S[k],**over}; app=j.pop('app'); im=Image.open(D+'/home_stian.png' if k=='phone' else D+'/watch_x4.png' if k=='watch' else R+app).convert('RGB'); (Image.new('RGB',im.size,(3,3,3)) if k=='watch' else im).save(f'{D}/tex_{k}.png'); j.update(tex=f'{D}/tex_{k}.png',out=f'{D}/rom_{k}.png',w=int(j['w']*scale),h=int(j['h']*scale),samples=samples)
    if k=='watch': im.paste(im.getpixel((800,120)),(1120,80,1664,336))   # the app's own white clock can hardly be seen; it is left out here
    if samples: json.dump(j,open(f'{D}/rom_{k}.job','w')); r=subprocess.run([D+'/bl/bin/python',D+'/rom.py',f'{D}/rom_{k}.job'],capture_output=True,text=True)
    if samples and r.returncode or not os.path.exists(j['out']): print(r.stderr[-1500:])
    m=json.load(open(j['out']+'.json')); a=np.array(Image.open(j['out']).convert('RGB')).astype(np.float32)
    W,H=im.size; kk=2; rr=m['r']*W*kk; p=2.35; pts=[]
    for q,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for i in range(61):
            t=i/60*math.pi/2; t=t if q%2==0 else math.pi/2-t; pts.append((W*kk/2+sx*(W*kk/2-rr+rr*max(math.cos(t),0)**(2/p)),H*kk/2+sy*(H*kk/2-rr+rr*max(math.sin(t),0)**(2/p))))
    mk=Image.new('L',(W*kk,H*kk),0); ImageDraw.Draw(mk).polygon(pts,fill=255); mk=mk.resize((W,H),Image.LANCZOS)
    if k=='phone':
        i=Image.new('L',(W*2,300),0); ImageDraw.Draw(i).rounded_rectangle((940,84,1700,304-0),110,fill=255); im.paste((0,0,0),(0,0),i.resize((W,150),Image.LANCZOS))
    s=np.dstack([np.array(im),np.array(mk)]).astype(np.float32); s[...,:3]*=s[...,3:]/255; w,h=j['w'],j['h']; Z=3 if w<1500 else 2
    M=cv2.getPerspectiveTransform(np.float32([(0,0),(W,0),(W,H),(0,H)]),np.float32(m['q'])*Z); o=np.clip(cv2.resize(cv2.warpPerspective(s,M,(w*Z,h*Z),flags=cv2.INTER_CUBIC if w*2>W or w<1400 else cv2.INTER_AREA),(w,h),interpolation=cv2.INTER_AREA),0,255)
    a=(a*(1-o[...,3:]/255)+o[...,:3]+np.clip(a-8,0,255)*o[...,3:]/255*.45) if k=='watch' else a*(1-o[...,3:]/255)+o[...,:3]; Image.fromarray(np.clip(a,0,255).astype('uint8')).save(f'{D}/stein_{k}.png')
if __name__=='__main__': go(sys.argv[1],float(sys.argv[2]),int(sys.argv[3]))
