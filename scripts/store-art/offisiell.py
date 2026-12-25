# The app inside Apple's own frames, straight from the front and unchanged. The frame files are not kept in the project.
# usage: python3 offisiell.py phone|pad|watch|all
import iphone as I,re,sys,glob,numpy as np,cv2
from PIL import Image,ImageDraw
from playwright.sync_api import sync_playwright
u=I.u; INK='#241d16'; RA='../../ramme/'; SH='/home/claude/store-shots/store-screenshots/'
LOCK=re.sub(r'width="[\d.]+" height="[\d.]+"','width="100%"',open('../hero/lockup.svg').read().replace('#FFFFFF',INK),count=1)
def framed(frame,app,out):
    """Puts the picture under the frame, only where the opening is."""
    f=Image.open(frame).convert('RGBA'); a=np.array(f)[...,3]; h,w=a.shape
    m=np.zeros((h+2,w+2),np.uint8); free=(a<250).astype(np.uint8); cv2.floodFill(free,m,(w//2,h//2),2); hole=(free==2).astype(np.uint8)
    ys=np.where(hole[:,w//4])[0]; xs=np.where(hole[h//2])[0]; x0,x1,y0,y1=xs[0],xs[-1]+1,ys[0],ys[-1]+1; print('opening',x1-x0,y1-y0)
    s=Image.open(app).convert('RGB'); s=s if abs(s.width-(x1-x0))<=6 and abs(s.height-(y1-y0))<=6 else s.resize((x1-x0,y1-y0),Image.LANCZOS)
    base=Image.new('RGBA',(w,h)); lay=Image.new('RGBA',(w,h)); lay.paste(s,(x0+((x1-x0)-s.width)//2,y0+((y1-y0)-s.height)//2)); mk=cv2.dilate(hole,np.ones((3,3)))*255; la=np.array(lay); la[...,3]=np.minimum(la[...,3],mk); base.alpha_composite(Image.fromarray(la)); base.alpha_composite(f); base=base.crop(f.getbbox()); base.save(out); return base.size
def watch(app,out):
    """Apple's Photoshop file holds the watch in full size, and the exact shape of the screen."""
    import io
    from psd_tools import PSDImage
    p=PSDImage.open(glob.glob(RA+'ut_watch/*Sport Band Black.psd')[0]); q=PSDImage.open(io.BytesIO([x for x in p if x.kind=='smartobject'][0].smart_object.data)); L={x.name:x for x in q.descendants()}
    f=Image.new('RGBA',q.size); hw=L['Hardware']; f.paste(hw.topil().convert('RGBA'),hw.bbox[:2]); sc=L['Screen']; x0,y0,x1,y1=sc.bbox; mk=sc.topil().convert('RGBA').getchannel('A'); print('screen',x1-x0,y1-y0)
    s=Image.open(app).convert('RGB')
    f.paste(s.resize((x1-x0,y1-y0),Image.LANCZOS),(x0,y0),mk); b=hw.bbox; f=f.crop(b); f.save(out); return f.size
def page(W,H,bg,dev,size,dh,top,lw,lt,fs,ht,text,out,dx=0):
    dw=round(size[0]*dh/size[1])
    with sync_playwright() as p:
        b=p.chromium.launch(); g=b.new_page(viewport={'width':W,'height':H}); Image.open(dev).resize((dw,dh),Image.LANCZOS).save('dev_s.png')
        g.set_content(f'''<style>@font-face{{font-family:S;src:url({I.SE});font-weight:200 900}}*{{margin:0}}body{{width:{W}px;height:{H}px;overflow:hidden;position:relative}}.b{{position:absolute;inset:0;width:{W}px;height:{H}px;object-fit:cover}}.l{{position:absolute;top:{lt}px;left:{(W-lw)/2}px;width:{lw}px}}.l svg{{height:auto}}h1{{position:absolute;top:{ht}px;left:0;right:0;text-align:center;font:460 {fs}px/1.06 S;letter-spacing:-.022em;color:{INK}}}.d{{position:absolute;left:{(W-dw)//2+dx}px;top:{top}px}}</style><img class=b src="{u(bg,'image/png')}"><div class=l>{LOCK}</div><h1>{text}</h1><img class=d src="{u('dev_s.png','image/png')}">''')
        g.evaluate('document.fonts.ready'); g.wait_for_timeout(300); g.screenshot(path=out); b.close()
    i=Image.open(out).convert('RGB'); i.save(out); print(out,i.size)
    if W==1320:   # App Store Connect asks first for the medium display
        r=i.resize((round(1320*2622/2868),2622),Image.LANCZOS); x=(r.width-1206)//2; m=out.replace('.png','_1206x2622.png'); r.crop((x,0,x+1206,2622)).save(m); print(m,Image.open(m).size)
def phone(): z=framed(RA+'ut/iPhone 18 Pro Max - Black - Portrait.png','home_stian.png','dev_iphone.png'); page(1320,2868,'rom_vegg.png','dev_iphone.png',z,2050,734,300,140,118,356,'Run. Lift. Recover.<br>All in one app.','ATHLTH_offisiell_iPhone.png')
def pad(bg='rom_vegg_pad.png'): z=framed(RA+'ut_ipad/iPad Pro (M5) 13" - Space Black - Portrait.png',SH+'ipad-home-en.png','dev_ipad.png'); page(2064,2752,bg,'dev_ipad.png',z,1960,712,350,124,132,344,'All your training.<br>One place.','ATHLTH_offisiell_iPad.png')
def ur(): z=watch('watch_ny_x4.png','dev_watch.png'); page(1320,2868,'rom_vegg.png','dev_watch.png',z,1640,900,300,140,118,356,'Your workout,<br>on your wrist.','ATHLTH_offisiell_Apple_Watch.png',19)
if __name__=='__main__':
    k=sys.argv[1]
    if k in('phone','all'): phone()
    if k in('pad','all'): pad(*sys.argv[2:3])
    if k in('watch','all'): ur()
