from prem import *
W,H=1320,2868; PY=1318
def u(p,m): return f'data:{m};base64,'+base64.b64encode(open(p,'rb').read()).decode()
SE=u(glob.glob('../x_*serif*/package/files/source-serif-4-latin-opsz-normal.woff2')[0],'font/woff2'); IN=u(glob.glob('../x_*inter*/package/files/inter-latin-opsz-normal.woff2')[0],'font/woff2')
P=[ # name, app picture, photo, eyebrow nb/en, headline nb/en
('1_hjem','iphone-home',dict(n='OnboardingHeroTall',s=.9167,x=0,y=-66,bgdim=.95,blur=2.2,warm=.35,top=(-500,900),bot=(1500,2250)),('ATHLTH','ATHLTH'),('Din sterkeste<br>versjon.','Your strongest<br>self.')),
('2_ghost_race','shot-ghost',dict(n='GhostRaceHero',s=1.60,x=-372,y=610,sat=.42,warm=.1,bgdim=1.22,cut=False,top=(400,760),bot=(1500,2100)),('GHOST RACE','GHOST RACE'),('Løp mot en venn.<br>Når som helst.','Race a friend.<br>Anytime.')),
('3_plan','plan-ready',dict(n='GhostHeaderFreeRun',s=1.50,x=-190,y=430,bgdim=.86,sat=.9,warm=1.2,blur=7),('TRENINGSPLAN','TRAINING PLAN'),('Planen som tar<br>deg i mål.','The plan that<br>gets you there.')),
('4_styrke','shot-strength',dict(n='ATHLTHStrengthTeam',s=1.26,x=-34,y=650,bgdim=.8,warm=.5,blur=5),('STYRKE','STRENGTH'),('Hvert sett.<br>Hver rep.','Every set.<br>Every rep.')),
('5_innsikt','shot-insights',dict(n='ATHLTHHybridSled',s=1.55,x=-520,y=590,bgdim=.72,warm=1,blur=7),('INNSIKT','INSIGHTS'),('Vit når du skal<br>gi alt.','Know when to<br>go all in.')),
('6_konkurranse','shot-compete',dict(n='ATHLTHTrackRace',s=1.45,x=-440,y=620,bgdim=.75,warm=.7,blur=6),('KONKURRANSE','COMPETE'),('Utfordre<br>hele gjengen.','Challenge<br>the whole crew.')),
('7_ruten','shot-share',dict(n='ATHLTHTrailEndurance',s=1.36,x=-110,y=590,bgdim=.8,warm=.6,blur=6),('RUTEN DIN','YOUR ROUTE'),('Vis hvor<br>du løp.','Show where<br>you ran.')),
('8_ovelser','shot-library',dict(n='ConversationGymHero',s=1.78,x=-764,y=560,bgdim=1.05,warm=.2,cut=False,top=(330,860)),('ØVELSER','EXERCISES'),('Over 700<br>øvelser.','Over 700<br>exercises.')),
('9_profil','shot-profile',dict(n='ATHLTHPrestigeCup',s=1.22,x=221,y=628,bgdim=1.06,sat=1,warm=.1,cut=False,top=(560,632),bot=(1500,2000)),('PROFIL','PROFILE'),('Alt du har<br>oppnådd.','Everything<br>you’ve achieved.'))]
def grain(c,k=.0075,seed=3): g=np.random.default_rng(seed).normal(0,k,c.shape[:2]).astype(np.float32); return c+cv2.GaussianBlur(g,(0,0),.7)[...,None]*1.5
def phone_on(C,app):
    w,h=1120,2420; b,q=body(w,h); s=np.array(screen(app)).astype(np.float32)/255; s[...,:3]*=s[...,3:]; K=3; hh,ww=s.shape[:2]
    M=cv2.getPerspectiveTransform(np.float32([(0,0),(ww,0),(ww,hh),(0,hh)]),np.float32(q)*K); o=np.clip(cv2.resize(cv2.warpPerspective(s,M,(w*K,h*K),flags=cv2.INTER_CUBIC),(w,h),interpolation=cv2.INTER_AREA),0,1)
    c=b[...,:3]*(1-o[...,3:])+o[...,:3]; a=np.maximum(b[...,3:],o[...,3:]); x0=(W-w)//2; y0=PY-139; n=H-y0; c,a=c[:n],a[:n]
    F=np.zeros((H,W,1),np.float32); F[y0:y0+a.shape[0],x0:x0+w]=a; P_=np.zeros((H,W,3),np.float32); P_[y0:y0+a.shape[0],x0:x0+w]=c
    sh=cv2.GaussianBlur(np.roll(F[...,0],36,0),(0,0),62)*.72; sh=np.maximum(sh,cv2.GaussianBlur(np.roll(F[...,0],8,0),(0,0),14)*.55); C=C*(1-sh[...,None])
    wrap=cv2.GaussianBlur(cv2.resize(C,(W//4,H//4),interpolation=cv2.INTER_AREA),(0,0),9); wrap=cv2.resize(wrap,(W,H)); er=cv2.GaussianBlur(F[...,0],(0,0),7); edge=np.clip((1-er)*2,0,1)*F[...,0]
    P_=P_+wrap*edge[...,None]*.5; return C*(1-F)+P_*F
def write(bgs,L,out,z=1):
    from playwright.sync_api import sync_playwright
    css=f'''@font-face{{font-family:S;src:url({SE});font-weight:200 900}}@font-face{{font-family:I;src:url({IN});font-weight:100 900}}*{{margin:0}}body{{width:{W}px;height:{H}px;position:relative;overflow:hidden;background:#000}}img{{position:absolute;left:0;top:0;width:{W}px}}
.e{{position:absolute;left:0;right:0;top:{round(176*z)}px;text-align:center;font:600 {round(34*z)}px/1 I;letter-spacing:.36em;text-indent:.36em;color:#d9b77c}}
h1{{position:absolute;left:0;right:0;top:{round(246*z)}px;padding-bottom:40px;text-align:center;font:480 {round(158*z)}px/1.045 S;font-optical-sizing:auto;letter-spacing:-.024em;background:linear-gradient(180deg,#fffdf8 0%,#fbf4e6 55%,#e6d3b1 100%);-webkit-background-clip:text;color:transparent;text-rendering:geometricPrecision}}'''
    with sync_playwright() as p:
        b=p.chromium.launch(); g=b.new_page(viewport={'width':W,'height':H})
        for f,e,t,o in bgs:
            g.set_content(f'<style>{css}</style><img src="{u(f,"image/png")}"><div class=e>{e}</div><h1>{t}</h1>'); g.evaluate('document.fonts.ready'); g.wait_for_timeout(250); g.screenshot(path=o); Image.open(o).convert('RGB').save(o,dpi=(72,72))
        b.close()
if __name__=='__main__':
    L=sys.argv[1]; want=sys.argv[2].split(',') if len(sys.argv)>2 else None; i=0 if L=='nb' else 1; os.makedirs('ferdig',exist_ok=True); jobs=[]
    for k,(n,app,ph,e,t) in enumerate(P):
        if want and n[0] not in want: continue
        C=grain(scene(**ph),seed=k); C=phone_on(C,f'{app}-{L}.png'); Image.fromarray((np.clip(C,0,1)*255+.5).astype('uint8')).save(f'bg_{n}.png'); jobs.append((f'bg_{n}.png',e[i],t[i],f'ferdig/iPhone_{L}_{n}.png')); print(n,flush=True)
    write(jobs,L,'')
    ims=[Image.open(j[3]).resize((528,1147),Image.LANCZOS) for j in jobs]; c=Image.new('RGB',(5*548+20,((len(ims)+4)//5)*1167+20),(236,234,230))
    for k,x in enumerate(ims): c.paste(x,(20+k%5*548,20+k//5*1167))
    c.save('t.png'); print(c.size)
