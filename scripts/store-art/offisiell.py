# The app inside Apple's own frame, straight from the front and unchanged. The frame files are not kept in the project.
import iphone as I,re,sys,numpy as np,cv2
from PIL import Image
from playwright.sync_api import sync_playwright
u=I.u; INK='#241d16'; RA='../../ramme/ut/'
LOCK=re.sub(r'width="[\d.]+" height="[\d.]+"','width="100%"',open('../hero/lockup.svg').read().replace('#FFFFFF',INK),count=1)
def framed(frame,app,out):
    """Puts the picture under the frame, only where the opening is."""
    f=Image.open(frame).convert('RGBA'); a=np.array(f)[...,3]; h,w=a.shape
    m=np.zeros((h+2,w+2),np.uint8); free=(a<250).astype(np.uint8); cv2.floodFill(free,m,(w//2,h//2),2); hole=(free==2).astype(np.uint8)
    # the island is part of the frame; the opening is measured beside it
    ys=np.where(hole[:,w//4])[0]; xs=np.where(hole[h//2])[0]; x0,x1,y0,y1=xs[0],xs[-1]+1,ys[0],ys[-1]+1; print('opening',x1-x0,y1-y0)
    s=Image.open(app).convert('RGB'); s=s if abs(s.width-(x1-x0))<=6 and abs(s.height-(y1-y0))<=6 else s.resize((x1-x0,y1-y0),Image.LANCZOS)
    base=Image.new('RGBA',(w,h)); lay=Image.new('RGBA',(w,h)); lay.paste(s,(x0+((x1-x0)-s.width)//2,y0+((y1-y0)-s.height)//2)); mk=cv2.dilate(hole,np.ones((3,3)))*255; la=np.array(lay); la[...,3]=np.minimum(la[...,3],mk); base.alpha_composite(Image.fromarray(la)); base.alpha_composite(f); base=base.crop(f.getbbox()); base.save(out); return base.size
def page(W,H,bg,dev,size,dh,top,lw,lt,fs,ht,text,out):
    dw=round(size[0]*dh/size[1])
    with sync_playwright() as p:
        b=p.chromium.launch(); g=b.new_page(viewport={'width':W,'height':H}); Image.open(dev).resize((dw,dh),Image.LANCZOS).save('dev_s.png')
        g.set_content(f'''<style>@font-face{{font-family:S;src:url({I.SE});font-weight:200 900}}*{{margin:0}}body{{width:{W}px;height:{H}px;overflow:hidden;position:relative}}.b{{position:absolute;inset:0;width:{W}px;height:{H}px;object-fit:cover}}.l{{position:absolute;top:{lt}px;left:{(W-lw)/2}px;width:{lw}px}}.l svg{{height:auto}}h1{{position:absolute;top:{ht}px;left:0;right:0;text-align:center;font:460 {fs}px/1.06 S;letter-spacing:-.022em;color:{INK}}}.d{{position:absolute;left:{(W-dw)//2}px;top:{top}px}}</style><img class=b src="{u(bg,'image/png')}"><div class=l>{LOCK}</div><h1>{text}</h1><img class=d src="{u('dev_s.png','image/png')}">''')
        g.evaluate('document.fonts.ready'); g.wait_for_timeout(300); g.screenshot(path=out); b.close()
    Image.open(out).convert('RGB').save(out); print(out,Image.open(out).size)
if __name__=='__main__':
    z=framed(RA+'iPhone 18 Pro Max - Black - Portrait.png','home_stian.png','dev_iphone.png')
    page(1320,2868,'rom_vegg.png','dev_iphone.png',z,2050,734,300,140,118,356,'Run. Lift. Recover.<br>All in one app.','ATHLTH_offisiell_iPhone.png')
