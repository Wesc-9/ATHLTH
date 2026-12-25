# usage: film.py sheet t0 t1 step out | film.py part i n sub fps dir
import sys,json,re,os
sys.path.insert(0,'../a1'); os.chdir('../a1'); import iphone as I; os.chdir('../dag')
from playwright.sync_api import sync_playwright
K=json.load(open('kort.json')); K['sheet']=dict(x=0,y=1662,w=1320,h=1206,r=0)
L=re.sub(r'width="[\d.]+" height="[\d.]+"','',open('../hero/lockup.svg').read().replace('#FFFFFF','currentColor'),count=1)
h=open('film.html').read().replace('/*FONTS*/',f'@font-face{{font-family:S;src:url({I.SE});font-weight:200 900}}@font-face{{font-family:I;src:url({I.IN});font-weight:100 900}}').replace('/*KORT*/',json.dumps(K)).replace('/*LOCK*/',L); open('film_ut'+(sys.argv[2] if sys.argv[1]=='part' else '')+'.html','w').write(h)
D=28.2
with sync_playwright() as p:
    b=p.chromium.launch(args=['--allow-file-access-from-files','--force-color-profile=srgb']); g=b.new_page(viewport={'width':886,'height':1920}); g.on('pageerror',lambda e:print('FEIL',e)); g.goto('file://'+os.path.abspath('film_ut'+(sys.argv[2] if sys.argv[1]=='part' else '')+'.html')); g.evaluate('boot()'); g.wait_for_function('window.ready==1')
    c=g.context.new_cdp_session(g); import base64
    def shot(t,path):
        g.evaluate('t=>{seek(t);return new Promise(r=>requestAnimationFrame(()=>r(1)))}',t); open(path,'wb').write(base64.b64decode(c.send('Page.captureScreenshot',{'format':'jpeg','quality':96})['data']))
    if sys.argv[1]=='sheet':
        from PIL import Image,ImageDraw; T=[float(x) for x in sys.argv[7].split(',')] if len(sys.argv)>7 else []; a,e,s=map(float,sys.argv[2:5]); t=a
        while not len(sys.argv)>7 and t<=e+1e-6: T.append(round(t,3)); t+=s
        n=int(sys.argv[6]) if len(sys.argv)>6 else 8; w=360 if len(sys.argv)>7 else 240; H=w*13//6; S=Image.new('RGB',(n*(w+6),-(-len(T)//n)*(H+22)),'white'); d=ImageDraw.Draw(S)
        for q,t in enumerate(T): shot(t,'z.jpg'); S.paste(Image.open('z.jpg').resize((w,H),Image.LANCZOS),((q%n)*(w+6),(q//n)*(H+22)+18)); d.text(((q%n)*(w+6)+4,(q//n)*(H+22)+3),str(t),fill='black')
        S.save(sys.argv[5]); print(S.size)
    else:
        # smooth movement: many moments inside each picture, but only where something moves
        import numpy as np,io; from PIL import Image
        i,n,K,fps=map(int,sys.argv[2:6]); o=sys.argv[6]; os.makedirs(o,exist_ok=True); N=round(D*fps); many=0
        def grab(t):
            g.evaluate('t=>{seek(t);return new Promise(r=>requestAnimationFrame(()=>r(1)))}',t); return np.asarray(Image.open(io.BytesIO(base64.b64decode(c.send('Page.captureScreenshot',{'format':'jpeg','quality':97})['data']))).convert('RGB'))
        for q in range(i,N,n):
            t=q/fps; S=.5/fps; a=grab(t); e=grab(t+S); d=np.abs(a.astype(np.int16)-e).sum(2)[:1920,:880].reshape(240,8,110,8).mean((1,3)).max()
            if d>9:
                many+=1; k=K if d>60 else K//2; A=a.astype(np.float32)+e
                for j in range(1,k-1): A+=grab(t+S*j/(k-1))
                a=(A/k).round().astype('uint8')
            Image.fromarray(a).save(f'{o}/{q:05d}.jpg',quality=97,subsampling=0)
        print('ferdig',N//n,'med bevegelse',many)
    b.close()
