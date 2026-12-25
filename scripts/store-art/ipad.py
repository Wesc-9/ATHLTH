import iphone as I
from prem import *
W,H=2064,2752; I.W,I.H=W,H; PY=1290
PAD=[21.55,28.16,.51,19.86,26.48,1.62,.17,0]
def pad_screen(app,r=62):
    im=Image.open(R+app).convert('RGB'); k=3; m=Image.new('L',(im.width*k,im.height*k),0); ImageDraw.Draw(m).rounded_rectangle((0,0,im.width*k-1,im.height*k-1),r*k,fill=255); im=im.convert('RGBA'); im.putalpha(m.resize((im.width,im.height),Image.LANCZOS)); return im
def pad_body():
    f=D+'/T.png'
    if not os.path.exists(f):
        # camera far away: 72.4 px per unit gives a body 1560 px wide
        dist=150; lens=85; h=2400; ppu=72.4; fov=h/ppu; cam=dist; sens=36; lens=sens*(cam-.255)/fov
        k=2.9
        L=[soft(-1,16,24,80,3.0,WARM,x=34),soft(1,18,20,80,2.5,IVORY,x=34),soft(-1,-16,16,80,2.6,WARM,x=34),soft(1,-16,16,80,1.8,WARM,x=34),dict(loc=[0,46,12],to=[0,12,0],size=[48,18],power=3.0*math.pi*48*18,col=IVORY)]
        render('T',1700,2400,[dict(rot=[0,0,0],loc=[0,0,0])],['blank'],lens=lens,cam=[0,0,cam],samples=160,metal=[.44,.405,.365],rough=.24,dim=PAD,lights=L)
    return np.array(Image.open(f)).astype(np.float32)/255,json.load(open(f.replace('.png','.json')))[0]
def on(C,app):
    b,q=pad_body(); h,w=b.shape[:2]; s=np.array(pad_screen(app)).astype(np.float32)/255; s[...,:3]*=s[...,3:]; hh,ww=s.shape[:2]; K=2
    x0_,y0_=q[0]; M=cv2.getPerspectiveTransform(np.float32([(0,0),(ww,0),(ww,hh),(0,hh)]),np.float32(q)*K); o=np.clip(cv2.resize(cv2.warpPerspective(s,M,(w*K,h*K),flags=cv2.INTER_CUBIC),(w,h),interpolation=cv2.INTER_AREA),0,1)
    c=b[...,:3]*(1-o[...,3:])+o[...,:3]; a=np.maximum(b[...,3:],o[...,3:]); t=np.where(a[...,0].max(1)>.5)[0][0]; y0=PY-t; x0=(W-w)//2; n=min(H-y0,h); F=np.zeros((H,W,1),np.float32); F[y0:y0+n,x0:x0+w]=a[:n]; P_=np.zeros((H,W,3),np.float32); P_[y0:y0+n,x0:x0+w]=c[:n]
    sh=cv2.GaussianBlur(np.roll(F[...,0],46,0),(0,0),80)*.72; sh=np.maximum(sh,cv2.GaussianBlur(np.roll(F[...,0],10,0),(0,0),18)*.55); C=C*(1-sh[...,None])
    wr=cv2.resize(cv2.GaussianBlur(cv2.resize(C,(W//4,H//4),interpolation=cv2.INTER_AREA),(0,0),12),(W,H)); edge=np.clip((1-cv2.GaussianBlur(F[...,0],(0,0),8))*2,0,1)*F[...,0]; P_=P_+wr*edge[...,None]*.5
    return C*(1-F)+P_*F
P=[('1_hjem','ipad-home',dict(n='OnboardingHeroTall',s=1.4333,x=0,y=-535,bgdim=.95,blur=2.6,warm=.35,top=(-60,1130),bot=(1600,2350)),('ATHLTH','ATHLTH'),('Hele treningen.<br>Ett sted.','All your training.<br>One place.')),
('2_plan','ipad-plan',dict(n='ATHLTHTrackTeam',s=1.50,x=-95,y=640,bgdim=.75,warm=.7,blur=7,top=(130,760),bot=(1600,2300)),('TRENINGSPLAN','TRAINING PLAN'),('Planen som tar<br>deg i mål.','The plan that<br>gets you there.')),
('3_innsikt','ipad-insights',dict(n='ATHLTHHybridSled',s=1.6,x=-190,y=620,back=(1.95,-40,500),bgdim=.74,warm=1,blur=34,top=(130,760),bot=(1600,2300)),('INNSIKT','INSIGHTS'),('Vit når du skal<br>gi alt.','Know when to<br>go all in.')),
('4_utforsk','ipad-explore',dict(n='ATHLTHTrailEndurance',s=1.50,x=60,y=620,back=(1.9,0,520),bgdim=.8,warm=.6,blur=34,top=(130,760),bot=(1600,2300)),('UTFORSK','EXPLORE'),('Finn din<br>neste tur.','Find your<br>next route.')),
('5_ovelser','ipad-library',dict(n='ConversationGymHero',s=1.75,x=-368,y=560,bgdim=1.05,warm=.2,cut=False,top=(240,700),bot=(1600,2300)),('ØVELSER','EXERCISES'),('Over 700<br>øvelser.','Over 700<br>exercises.'))]
if __name__=='__main__':
    L=sys.argv[1]; want=sys.argv[2].split(',') if len(sys.argv)>2 else None; i=0 if L=='nb' else 1; jobs=[]
    for k,(n,app,ph,e,t) in enumerate(P):
        if want and n[0] not in want: continue
        C=I.grain(scene(W=W,H=H,**ph),seed=k); C=on(C,f'{app}-{L}.png'); Image.fromarray((np.clip(C,0,1)*255+.5).astype('uint8')).save(f'bgp_{n}.png'); jobs.append((f'bgp_{n}.png',e[i],t[i],f'ferdig/iPad_{L}_{n}.png')); print(n,flush=True)
    I.write(jobs,L,'',1.12)
    ims=[Image.open(j[3]).resize((688,917),Image.LANCZOS) for j in jobs]; c=Image.new('RGB',(len(ims)*708+20,957),(236,234,230))
    for k,x in enumerate(ims): c.paste(x,(20+k*708,20))
    c.save('tp.png')
