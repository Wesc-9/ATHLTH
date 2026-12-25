# Straight from the front, ready for the official frame. The black frame here is only a stand-in.
import iphone as I,re
from PIL import Image
from playwright.sync_api import sync_playwright
u=I.u; INK='#241d16'; W,H=1320,2868
LOCK=re.sub(r'width="[\d.]+" height="[\d.]+"','width="100%"',open('../hero/lockup.svg').read().replace('#FFFFFF',INK),count=1)
im=Image.open('watch_x4.png').convert('RGB'); im.paste(im.getpixel((800,120)),(1120,80,1664,336)); im.save('front_skjerm.png')
sw=760; sh=round(sw*496/416); b=46; top=1010
with sync_playwright() as p:
    br=p.chromium.launch(); g=br.new_page(viewport={'width':W,'height':H})
    g.set_content(f'''<style>@font-face{{font-family:S;src:url({I.SE});font-weight:200 900}}*{{margin:0;box-sizing:border-box}}body{{width:{W}px;height:{H}px;overflow:hidden;position:relative}}.b{{position:absolute;inset:0;width:{W}px;height:{H}px}}.l{{position:absolute;top:150px;left:510px;width:300px}}.l svg{{height:auto}}h1{{position:absolute;top:372px;left:0;right:0;text-align:center;font:460 122px/1.06 S;letter-spacing:-.022em;color:{INK}}}
.f{{position:absolute;left:{(W-sw)/2-b}px;top:{top}px;width:{sw+2*b}px;height:{sh+2*b}px;border-radius:248px;background:#0b0b0c}}.f img{{position:absolute;left:{b}px;top:{b}px;width:{sw}px;height:{sh}px;border-radius:204px}}</style>
<img class=b src="{u('rom_vegg.png','image/png')}"><div class=l>{LOCK}</div><h1>Your workout,<br>on your wrist.</h1><div class=f><img src="{u('front_skjerm.png','image/png')}"></div>''')
    g.evaluate('document.fonts.ready'); g.wait_for_timeout(300); g.screenshot(path='ATHLTH_Watch_oppsett.png'); br.close()
Image.open('ATHLTH_Watch_oppsett.png').convert('RGB').save('ATHLTH_Watch_oppsett.png')
