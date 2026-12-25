# The first activity on the English Home page belongs to Stian Johansen.
import iphone as I
from PIL import Image
from playwright.sync_api import sync_playwright
import base64,io,numpy as np
R='/home/claude/store-shots/store-screenshots/'
a=Image.open(R+'iphone-home-en.png').convert('RGB'); b=Image.open(R+'shot-profile-en.png').convert('RGB')
av=Image.open('profile-photo.jpg').convert('RGB').crop((64,105,182,223)); f=io.BytesIO(); av.save(f,'PNG'); A='data:image/png;base64,'+base64.b64encode(f.getvalue()).decode()
n=np.array(a.crop((200,2255,330,2345))).reshape(-1,3); print('bg',a.getpixel((420,2280)),'dark',n[n.sum(1).argmin()],a.getpixel((232,2321)))
bg='#%02x%02x%02x'%a.getpixel((420,2280)); f=io.BytesIO(); a.save(f,'PNG'); P='data:image/png;base64,'+base64.b64encode(f.getvalue()).decode()
H=f'''<style>@font-face{{font-family:I;src:url({I.IN});font-weight:100 900}}*{{margin:0}}body{{width:1320px;height:2868px;position:relative;overflow:hidden;font-family:I}}i{{position:absolute;font-style:normal;white-space:nowrap}}</style>
<img src="{P}" style="position:absolute;left:0;top:0"><i style="left:76px;top:2240px;width:300px;height:116px;background:{bg}"></i>
<img src="{A}" style="position:absolute;left:81px;top:2246px;width:102px;height:102px;border-radius:50%">
<i style="left:201px;top:2253px;font:600 34.5px/44px I;letter-spacing:-.2px;color:#262628">Stian Johansen</i><i style="left:201px;top:2301px;font:400 30.5px/40px I;letter-spacing:.1px;color:#5b5d73">@stianjohansen</i>'''
with sync_playwright() as p:
    w=p.chromium.launch(); g=w.new_page(viewport={'width':1320,'height':2868}); g.set_content(H); g.evaluate('document.fonts.ready'); g.wait_for_timeout(300); g.screenshot(path='home_stian.png'); w.close()
c=Image.open('home_stian.png').convert('RGB'); o=Image.new('RGB',(1320,780)); o.paste(a.crop((0,2180,1320,2560)),(0,0)); o.paste(c.crop((0,2180,1320,2560)),(0,400)); o.save('z.png')
