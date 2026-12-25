import sys
src=open('opp.py').read().split("se=ort.InferenceSession")[0]; exec(src)
im=Image.open('/home/claude/store-shots/store-screenshots/shot-explore-en.png').convert('RGB').crop((348,61,992,1456)); a=np.array(im).astype(np.float32)/255; h,w=a.shape[:2]; T=300; P=16; o=np.zeros((h*4,w*4,3),np.float32)
with torch.inference_mode():
    for y in range(0,h,T):
        for x in range(0,w,T):
            y0,x0=max(0,y-P),max(0,x-P); y1,x1=min(h,y+T+P),min(w,x+T+P); r=m(torch.from_numpy(a[y0:y1,x0:x1].transpose(2,0,1)[None].copy()))[0].numpy().transpose(1,2,0); ye,xe=min(h,y+T),min(w,x+T); o[y*4:ye*4,x*4:xe*4]=r[(y-y0)*4:(ye-y0)*4,(x-x0)*4:(xe-x0)*4]
o=(np.clip(o,0,1)*255).round().astype('uint8'); Image.fromarray(o).resize((1329,2880),Image.LANCZOS).save('../dag/k/map.jpg',quality=97,subsampling=0); print('ok')
