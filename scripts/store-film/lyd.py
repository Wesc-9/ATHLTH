# A quiet score of our own: warm chords, a few soft piano notes, a slow pulse at night. Nothing is borrowed.
import numpy as np,wave
from scipy.signal import fftconvolve,butter,sosfilt
SR=48000; D=28.2; N=int(SR*D); T=np.arange(N)/SR; rng=np.random.default_rng(7); L=np.zeros((N,2)); WET=np.zeros((N,2))
f=lambda m:440*2**((m-69)/12)
lp=lambda x,c,o=2:sosfilt(butter(o,c,'low',fs=SR,output='sos'),x,axis=0)
hp=lambda x,c,o=2:sosfilt(butter(o,c,'high',fs=SR,output='sos'),x,axis=0)
def add(buf,x,t,g=1,pan=0):
    i=int(t*SR); x=x[:max(0,N-i)]; a=(pan+1)*np.pi/4; buf[i:i+len(x),0]+=x*g*np.cos(a); buf[i:i+len(x),1]+=x*g*np.sin(a)
def pad(notes,t0,t1,g):
    n=int((t1-t0+2.4)*SR); t=np.arange(n)/SR; e=np.clip(t/1.5,0,1)**1.4*np.clip((t1-t0+2.2-t)/2.2,0,1)**1.4
    for m in notes:
        for d,p in((-.05,-.7),(.045,.7),(0,0)):
            w=2*np.pi*f(m+d)*t+rng.uniform(0,6); x=np.sin(w)+.42*np.sin(2*w+.3)+.16*np.sin(3*w)+.06*np.sin(4*w); x*=1+.08*np.sin(2*np.pi*.17*t+rng.uniform(0,6)); add(WET,lp(x*e,1500),t0,g/len(notes)*.8,p); add(L,lp(x*e,900),t0,g/len(notes)*.35,p)
def piano(m,t,g=1,pan=0):
    n=int(3.4*SR); q=np.arange(n)/SR; h=f(m); x=sum(a*np.sin(2*np.pi*h*k*(1+.00035*k*k)*q)*np.exp(-q*(1.15+.75*k)*(h/260)**.35) for k,a in enumerate((1,.42,.17,.08,.035),1)); x*=1-np.exp(-q/.006); x+=lp(rng.normal(size=n),900)*np.exp(-q/.018)*.25
    add(L,lp(x,2600),t,g*.55,pan); add(WET,lp(x,2200),t,g*.6,pan)
def low(t,g=1,m=38):
    n=int(1.6*SR); q=np.arange(n)/SR; x=np.sin(2*np.pi*(f(m)*q+7*(1-np.exp(-q/.03))*.12))*np.exp(-q/.42)*(1-np.exp(-q/.004)); add(L,x,t,g); add(WET,x,t,g*.12)
def air(t0,l,g,c=1400):
    n=int(l*SR); q=np.linspace(0,1,n); x=hp(lp(rng.normal(size=n),c),260)*np.sin(np.pi*q)**2.2; add(WET,x,t0,g,rng.uniform(-.4,.4)); add(L,x,t0,g*.5)
# D major morning, B minor evening, home again
for n,a,b,g in[((50,57,62,66,69),0,6.4,.30),((55,59,62,66,71),6.35,9.7,.30),((52,59,62,67,71),9.6,13.0,.30),((47,54,59,62,66),12.95,16.1,.36),((43,55,59,62,66),16.1,19.2,.33),((45,52,57,61,64),19.2,22.4,.32),((50,57,62,66,69,73),22.4,28.2,.30)]: pad(n,a,b,g)
B=.6
def arp(ns,t0,t1,g):
    t=t0;i=0
    while t<t1: piano(ns[i%len(ns)],t+rng.uniform(-.006,.006),g*(1 if i%4==0 else .7)*rng.uniform(.88,1.05),[-.3,.1,.35,-.05][i%4]); t+=B/ (1); i+=1
arp((74,69,78,73),.55,6.2,.20); arp((74,71,78,76),6.55,9.4,.20); arp((76,71,79,74),9.55,12.8,.20); arp((71,66,74,78),13.75,16.0,.17); arp((74,71,79,78),16.15,19.1,.21); arp((76,73,81,78),19.15,22.2,.21); arp((74,69,78,81),22.45,26.0,.21)
for m,t in((62,26.35),(69,26.5),(74,26.65),(78,26.85),(86,27.1)): piano(m,t,.24,(m-74)/30)
# the pulse of the race
t=13.9
while t<22.2: low(t,.22 if t<16.1 else .26,35 if t<16.1 else 31 if t<19.2 else 33); t+=B
t=13.9+B/2
while t<22.2: x=hp(rng.normal(size=int(.05*SR)),6500)*np.exp(-np.arange(int(.05*SR))/SR/.010); add(L,x,t,.022,.25); add(WET,x,t,.012); t+=B
for t,g in((0.5,.3),(6.4,.26),(9.6,.26),(13.35,.55),(16.5,.45),(18.1,.42),(19.45,.4),(22.5,.42),(26.35,.45)): low(t,g,38)
for t,l,g in((4.5,1.1,.10),(6.2,1.0,.09),(9.0,1.1,.10),(11.3,.9,.08),(12.8,1.2,.13),(16.0,1.0,.12),(17.6,.9,.10),(19.1,.8,.10),(20.6,.8,.09),(22.1,1.2,.10),(24.6,.9,.07),(26.0,1.0,.08)): air(t,l,g)
n=int(3.6*SR); q=np.arange(n)/SR; ir=np.stack([lp(rng.normal(size=n),3800)*np.exp(-q/.85)*(1-np.exp(-q/.012)) for _ in(0,1)],1); ir/=np.sqrt((ir**2).sum(0))
wet=np.stack([fftconvolve(WET[:,k],ir[:,k])[:N] for k in(0,1)],1)
x=hp(L+wet*.55,28); e=np.clip(T/.25,0,1)*np.clip((D-T)/1.1,0,1)**1.3; x*=e[:,None]; x=np.tanh(x/np.abs(x).max()*1.25)/np.tanh(1.25)*.50
wave_=wave.open('lyd.wav','wb'); wave_.setnchannels(2); wave_.setsampwidth(2); wave_.setframerate(SR); wave_.writeframes((x*32767).astype('<i2').tobytes()); wave_.close()
print('peak',np.abs(x).max(),'rms per 2 s',[round(float(20*np.log10(np.sqrt((x[int(a*SR):int((a+2)*SR)]**2).mean()))),1) for a in range(0,28,2)])
