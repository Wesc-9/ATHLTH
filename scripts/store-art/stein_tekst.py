import iphone as I, re
from PIL import Image
from playwright.sync_api import sync_playwright
u=I.u; INK='#241d16'
LOCK=re.sub(r'width="[\d.]+" height="[\d.]+"','width="100%"',open('../hero/lockup.svg').read().replace('#FFFFFF',INK),count=1)
T={'phone':(1320,2868,300,150,122,372,'Run. Lift. Recover.<br>All in one app.','iPhone'),'pad':(2064,2752,350,150,140,392,'All your training.<br>One place.','iPad'),'watch':(1320,2868,300,150,122,372,'Your workout,<br>on your wrist.','Apple_Watch')}
with sync_playwright() as p:
    b=p.chromium.launch()
    for k,(w,h,lw,lt,fs,ht,t,n) in T.items():
        g=b.new_page(viewport={'width':w,'height':h})
        g.set_content(f'''<style>@font-face{{font-family:S;src:url({I.SE});font-weight:200 900}}*{{margin:0}}body{{width:{w}px;height:{h}px;overflow:hidden;position:relative}}img{{position:absolute;inset:0;width:{w}px;height:{h}px}}.l{{position:absolute;top:{lt}px;left:{(w-lw)/2}px;width:{lw}px}}.l svg{{height:auto}}h1{{position:absolute;top:{ht}px;left:0;right:0;text-align:center;font:460 {fs}px/1.06 S;letter-spacing:-.022em;color:{INK}}}</style><img src="{u(f'stein_{k}.png','image/png')}"><div class=l>{LOCK}</div><h1>{t}</h1>''')
        g.evaluate('document.fonts.ready'); g.wait_for_timeout(300); f=f'ATHLTH_stein_{n}.png'; g.screenshot(path=f); Image.open(f).convert('RGB').save(f); print(f,Image.open(f).size)
    b.close()
