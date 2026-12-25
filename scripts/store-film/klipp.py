# Lifts the cards out of the app's own screens, exactly along their edges.
from PIL import Image,ImageDraw,ImageFilter
import numpy as np,json,sys
R='/home/claude/store-shots/store-screenshots/'
C={'sleep':('iphone-home-en',48,656,336,984,54),'steps':('iphone-home-en',360,656,648,986,54),'hrv':('iphone-home-en',672,656,960,984,54),'load':('iphone-home-en',984,656,1270,982,54),'week':('iphone-home-en',48,1022,1270,1456,72),
'plan':('plan-ready-en',52,786,1268,1576,80),'ghost':('shot-ghost-en',42,804,1278,1950,80),'bench':('shot-strength-en',49,720,1271,1333,64),
'ready':('shot-insights-en',53,744,1267,1842,84),'achieve':('shot-profile-en',49,838,1271,1275,72),'radar':('shot-profile-en',49,1316,440,2053,72),'most':('shot-profile-en',464,1316,856,2053,72),'clubs':('shot-profile-en',880,1316,1271,2053,72),
'duel':('shot-compete-en',53,511,1267,904,72),'single':('shot-compete-en',53,936,1267,1331,72),'league':('shot-compete-en',53,1362,1267,1758,72),'cup':('shot-compete-en',53,1789,1267,2184,72),
'push':('iphone-feed-en',49,740,1271,1615,72),'friends':('iphone-home-en',48,1852,1270,2090,72),'next':('plan-ready-en',52,1756,1268,2480,80),'share':('shot-share-en',242,360,1078,1847,80)}
out={}
for k,(f,x0,y0,x1,y1,r) in C.items():
    i=Image.open(R+f+'.png').convert('RGB'); a=np.array(i).astype(int); my,mx=(y0+y1)//2,(x0+x1)//2
    def snap(line,p,s=11):
        lo,hi=max(p-s,1),min(p+s,line.shape[0]-1); g=np.abs(np.diff(line[lo-1:hi+1],axis=0)).sum(1); return lo+int(g.argmax()) if g.max()>3 else p
    # several lines across each edge, the middle answer wins
    med=lambda v:int(np.median(v))
    ys=[y0+int((y1-y0)*q) for q in(.35,.45,.55,.65)]; xs=[x0+int((x1-x0)*q) for q in(.35,.45,.55,.65)]
    X0=med([snap(a[y],x0) for y in ys]); X1=med([snap(a[y],x1) for y in ys]); Y0=med([snap(a[:,x],y0) for x in xs]); Y1=med([snap(a[:,x],y1) for x in xs])
    if k=='bench': Y1=1330
    c=i.crop((X0,Y0,X1,Y1)); m=Image.new('L',(c.width*4,c.height*4),0); ImageDraw.Draw(m).rounded_rectangle((0,0,c.width*4-1,c.height*4-1),r*4,fill=255); c.putalpha(m.resize(c.size,Image.LANCZOS)); c.save(f'k/{k}.png'); out[k]=dict(x=X0,y=Y0,w=X1-X0,h=Y1-Y0,r=r,src=f); print(k,(X0,Y0,X1,Y1),'was',(x0,y0,x1,y1))
s=Image.open(R+'shot-strength-en.png').convert('RGB'); a=np.array(s).astype(int); print([tuple(a[y,660]) for y in range(1650,1680,4)])
json.dump(out,open('kort.json','w'))
n=list(out); W=5; S=360; sh=Image.new('RGB',(W*S,-(-len(n)//W)*S),(150,138,122))
for q,k in enumerate(n):
    c=Image.open(f'k/{k}.png'); c.thumbnail((S-24,S-24)); sh.paste(c,((q%W)*S+12,(q//W)*S+12),c)
sh.save('/tmp/claude-0/wh/kort.png')
