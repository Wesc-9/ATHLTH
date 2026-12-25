# The owner's own template: navy, the whole phone, text on top.
from iphone import *
import re
def navy():
    yy,xx=np.mgrid[0:H,0:W].astype(np.float32); u=xx/W; v=yy/H
    a=np.float32([24,41,60])/255; b=np.float32([16,28,44])/255; c=np.float32([6,11,21])/255
    t=np.clip(.62*u+.55*v,0,1.2)/1.17; C=np.where(t[...,None]<.55,a+(b-a)*smooth(t,0,.55)[...,None],b+(c-b)*smooth(t,.55,1.05)[...,None])
    g=np.exp(-(((xx-660)/620)**2+((yy-1560)/1050)**2))[...,None]; C=C+g*np.float32([.045,.075,.115])   # calm light behind the phone
    w=np.exp(-(((xx-660)/520)**2+((yy-760)/300)**2))[...,None]; C=C+w*np.float32([.050,.042,.030])
    return grain(C,.0045)
def phone(C,app,pw=900,top=742):
    w,h=1120,2420; b,q=body(w,h); s=np.array(screen(app)).astype(np.float32)/255; s[...,:3]*=s[...,3:]; hh,ww=s.shape[:2]
    a=b[...,3]; ys=np.where(a.max(1)>.5)[0]; xs=np.where(a[1000]>.5)[0]; k=pw/(1023.); x0=(W-w*k)/2; y0=top-ys[0]*k; K=3
    T=np.float32([[k,0,x0],[0,k,y0]]); m=b.copy(); m[...,:3]*=m[...,3:]; m=cv2.warpAffine(m,T*np.float32([[1],[1]]),(W,H),flags=cv2.INTER_AREA)
    Q=np.float32(q)*k+np.float32([x0,y0]); M=cv2.getPerspectiveTransform(np.float32([(0,0),(ww,0),(ww,hh),(0,hh)]),Q*K); o=np.clip(cv2.resize(cv2.warpPerspective(s,M,(W*K,H*K),flags=cv2.INTER_CUBIC),(W,H),interpolation=cv2.INTER_AREA),0,1)
    c=m[...,:3]*(1-o[...,3:])+o[...,:3]; F=np.maximum(m[...,3:],o[...,3:])
    sh=cv2.GaussianBlur(np.roll(F[...,0],60,0),(0,0),70)*.62; sh=np.maximum(sh,cv2.GaussianBlur(np.roll(F[...,0],12,0),(0,0),16)*.5); C=C*(1-sh[...,None])
    er=cv2.GaussianBlur(F[...,0],(0,0),6); edge=(np.clip((1-er)*2,0,1)*F[...,0])[...,None]; c=c+edge*np.float32([.05,.075,.11])
    return C*(1-F)+c
MO=u('../b4/m.ttf','font/ttf'); LOCK=re.sub(r'fill="#FFFFFF"','fill="url(#g)"',open('../hero/lockup.svg').read()); LOCK=re.sub(r'(<svg[^>]*>)',r'\1<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1" gradientUnits="objectBoundingBox"><stop offset="0" stop-color="#fffdf8"/><stop offset="1" stop-color="#f3e4c8"/></linearGradient></defs>',LOCK,count=1)
css=f'''@font-face{{font-family:S;src:url({SE});font-weight:200 900}}@font-face{{font-family:I;src:url({IN});font-weight:100 900}}*{{margin:0}}body{{width:{W}px;height:{H}px;position:relative;overflow:hidden;background:#000}}img{{position:absolute;left:0;top:0;width:{W}px}}
.l{{position:absolute;left:0;right:0;text-align:center}}.l svg{{height:auto;overflow:visible;filter:drop-shadow(0 0 5px rgba(255,214,150,.38)) drop-shadow(0 0 20px rgba(255,196,120,.20))}}
h1{{position:absolute;left:0;right:0;padding-bottom:30px;text-align:center;text-rendering:geometricPrecision;background:linear-gradient(180deg,#fffdf8 0%,#fbf4e6 60%,#ecdcbd 100%);-webkit-background-clip:text;color:transparent}}
h1.s{{font:480 126px/1.05 S;letter-spacing:-.022em}}h1.i{{font:680 100px/1.18 I;letter-spacing:-.035em}}'''
V={'1':(330,132,'s',352,'Your strongest<br>self.'),'2':(330,132,'i',368,'Train smarter.<br>Reach your goals.'),'3':(680,232,'','','')}
if __name__=='__main__':
    from playwright.sync_api import sync_playwright
    C=phone(navy(),'iphone-home-en.png'); Image.fromarray((np.clip(C,0,1)*255+.5).astype('uint8')).save('bg_mal.png')
    with sync_playwright() as p:
        b=p.chromium.launch(); g=b.new_page(viewport={'width':W,'height':H})
        for k,(lw,lt,cl,ht,t) in V.items():
            L=re.sub(r'width="[\d.]+" height="[\d.]+"',f'width="{lw}"',LOCK,count=1)
            g.set_content(f'<style>{css}</style><img src="{u("bg_mal.png","image/png")}"><div class=l style="top:{lt}px">{L}</div>'+(f'<h1 class={cl} style="top:{ht}px">{t}</h1>' if t else '')); g.evaluate('document.fonts.ready'); g.wait_for_timeout(250); f=f'ATHLTH_din_mal_{k}.png'; g.screenshot(path=f); Image.open(f).convert('RGB').save(f)
        b.close()
    c=Image.new('RGB',(3*660+4*40,1434+80),(236,234,230))
    for k in range(3): c.paste(Image.open(f'ATHLTH_din_mal_{k+1}.png').resize((660,1434),Image.LANCZOS),(40+k*700,40))
    c.save('ATHLTH_din_mal_tre_forslag.png')
