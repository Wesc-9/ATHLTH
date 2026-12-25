import re
src=open('opp.py').read().split("se=ort.InferenceSession")[0]; exec(src)
im=Image.open('/home/claude/store-shots/store-screenshots/watch-today-en.png').convert('RGB'); a=np.array(im).astype(np.float32)/255
b=cv2.GaussianBlur(a,(0,0),.55)
with torch.inference_mode(): o=m(torch.from_numpy(b.transpose(2,0,1)[None].copy()))[0].numpy().transpose(1,2,0)
l=cv2.resize(a,None,fx=4,fy=4,interpolation=cv2.INTER_CUBIC); o=np.clip(.8*o+.2*cv2.GaussianBlur(l,(0,0),1.6),0,1); Image.fromarray((o*255).round().astype('uint8')).save('watch_ny_x4.png')
