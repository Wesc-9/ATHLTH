# A quiet room of warm stone in real sunlight. One device stands on a plinth.
# usage: rom.py job.json
import bpy,math,json,sys,os
from mathutils import Vector,Euler
J=json.load(open(sys.argv[1])); K=J['kind']
DIM=dict(phone=dict(W=7.80,H=16.34,T=.875,SW=7.29,SH=7.29*2868/1320,R=1.33,E=.20),pad=dict(W=21.55,H=28.16,T=.51,SW=19.86,SH=26.48,R=1.62,E=.17),watch=dict(W=3.9,H=4.6,T=.98,SW=3.30,SH=3.30*496/416,R=1.04,E=.40))[K]
W,H,T,SW,SH,R,E=[DIM[k] for k in('W','H','T','SW','SH','R','E')]
bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene; COL=bpy.context.collection
def ring(d,z,n=26,p=2.35):
    hw,hh,r=W/2-d,H/2-d,max(R*1.12-d,.02); o=[]
    for q,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for i in range(n+1):
            a=i/n*math.pi/2; a=a if q%2==0 else math.pi/2-a
            c=max(math.cos(a),0)**(2/p) if math.cos(a)>1e-9 else 0; s=math.sin(a)**(2/p) if math.sin(a)>1e-9 else 0
            o.append((sx*(hw-r+r*c),sy*(hh-r+r*s),z))
    return o
def mesh(name,v,f,mat,smooth=True):
    m=bpy.data.meshes.new(name); m.from_pydata(v,[],f); m.materials.append(mat); o=bpy.data.objects.new(name,m); COL.objects.link(o)
    for p in m.polygons: p.use_smooth=smooth and len(p.vertices)==4
    return o
def loft(name,rings,mat,cap0=True,cap1=True,closed=False):
    n=len(rings[0]); v=[p for r in rings for p in r]; f=[]; L=len(rings)
    for k in range(L if closed else L-1):
        for i in range(n): j=(i+1)%n; a=k*n; b=((k+1)%L)*n; f.append((a+i,a+j,b+j,b+i))
    if cap0 and not closed: f.append(tuple(range(n))[::-1])
    if cap1 and not closed: f.append(tuple((L-1)*n+i for i in range(n)))
    return mesh(name,v,f,mat)
def mat(name,col,metal,rough,bump=0,scale=1,var=0):
    m=bpy.data.materials.new(name); m.use_nodes=True; t=m.node_tree; b=t.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=(*col,1); b.inputs['Metallic'].default_value=metal; b.inputs['Roughness'].default_value=rough
    if bump or var:
        tc=t.nodes.new('ShaderNodeTexCoord'); n=t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value=scale; n.inputs['Detail'].default_value=9; n.inputs['Roughness'].default_value=.62; t.links.new(tc.outputs['Object'],n.inputs['Vector'])
        if bump: bu=t.nodes.new('ShaderNodeBump'); bu.inputs['Strength'].default_value=bump; bu.inputs['Distance'].default_value=.12; t.links.new(n.outputs[0],bu.inputs['Height']); t.links.new(bu.outputs[0],b.inputs['Normal'])
        if var:
            n2=t.nodes.new('ShaderNodeTexNoise'); n2.inputs['Scale'].default_value=scale*.12; n2.inputs['Detail'].default_value=5; t.links.new(tc.outputs['Object'],n2.inputs['Vector'])
            r=t.nodes.new('ShaderNodeMapRange'); r.inputs[1].default_value=.3; r.inputs[2].default_value=.7; r.inputs[3].default_value=1-var; r.inputs[4].default_value=1+var; t.links.new(n2.outputs[0],r.inputs[0])
            mx=t.nodes.new('ShaderNodeVectorMath'); mx.operation='SCALE'; mx.inputs[0].default_value=col; t.links.new(r.outputs[0],mx.inputs['Scale']); t.links.new(mx.outputs[0],b.inputs['Base Color'])
    return m
WALL=mat('wall',J.get('wall',[.66,.56,.45]),0,.92,.22,J.get('grain',1.1),.05); STONE=mat('stone',J.get('stone',[.70,.61,.50]),0,.75,.12,J.get('grain',1.1)*2,.06)
TI=mat('ti',J.get('metal',[.72,.58,.42]),1,.25); GL=mat('glass',(.002,.002,.002),0,.22); GL.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value=.12; GOLD=mat('gold',J.get('gold',[.83,.68,.51]),1,.17); LEATHER=mat('leather',(.0045,.0043,.0042),0,.42); BAND=mat('band',J.get('band',[.62,.52,.41]),0,.58); BAND.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value=.22

def leather(m,scale=26,dist=.010,st=.55):
    t=m.node_tree; b=t.nodes['Principled BSDF']; tc=t.nodes.new('ShaderNodeTexCoord'); v=t.nodes.new('ShaderNodeTexVoronoi'); v.feature='DISTANCE_TO_EDGE'; v.inputs['Scale'].default_value=scale
    n=t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value=9; n.inputs['Detail'].default_value=4; mx=t.nodes.new('ShaderNodeVectorMath'); mx.operation='MULTIPLY_ADD'; mx.inputs[1].default_value=(.10,.10,.10)
    t.links.new(n.outputs['Color'],mx.inputs[0]); t.links.new(tc.outputs['Object'],mx.inputs[2]); t.links.new(tc.outputs['Object'],n.inputs['Vector']); t.links.new(mx.outputs[0],v.inputs['Vector'])
    r=t.nodes.new('ShaderNodeMapRange'); r.inputs[1].default_value=0; r.inputs[2].default_value=.16; t.links.new(v.outputs['Distance'],r.inputs[0]); bu=t.nodes.new('ShaderNodeBump'); bu.inputs['Strength'].default_value=st; bu.inputs['Distance'].default_value=dist; t.links.new(r.outputs[0],bu.inputs['Height']); t.links.new(bu.outputs[0],b.inputs['Normal'])
def pw(v,k): return math.copysign(abs(v)**k,v)
def ur(P):
    """A watch with true measures: soft polished case, domed glass, crown with fine teeth, stitched leather."""
    leather(LEATHER); LEATHER.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value=.32; WHITE=mat('white',(.84,.82,.79),0,.7); leather(WHITE,30,.006,.35); THREAD=mat('thread',(.90,.885,.85),0,.7); DARK=mat('dark',(.01,.01,.01),0,.4)
    q=2.7; dz=lambda z: E*(1-(max(0,1-abs(z/(T/2))**q))**(1/q)); gd=.115
    zf=T/2*(1-(1-gd/E)**q)**(1/q); zs_=[-T/2*math.sin(i/22*math.pi/2) for i in range(22,-1,-1)]+[zf*i/18 for i in range(1,19)]
    P.append(loft('case',[ring(dz(z),z,40) for z in zs_]+[ring(gd+.012,zf-.012,40),ring(gd+.02,zf-.05,40)],GOLD))
    dome=[]
    for i in range(15): a=i/14*math.pi/2; dome.append(ring(gd+.022+.30*(1-math.cos(a)),zf-.03+.155*math.sin(a),40))
    P.append(loft('glass',[ring(gd+.022,zf-.07,40)]+dome,GL,False))
    P[-1].data.polygons[-1].use_smooth=False
    # crown: a low knurled wheel in a shallow seat
    cy,cr=.86,.335; n=72*6; prof=[(-.10,.300),(-.02,.300),(-.018,cr),(.0,cr+.010),(.085,cr+.010),(.108,cr-.008),(.118,cr-.035),(.120,cr-.075),(.112,cr-.083),(.112,cr-.10),(.122,cr-.108),(.126,.10),(.127,.001)]
    rr=[]
    for x,r_ in prof:
        teeth=.0085 if .0<=x<=.09 and r_>cr else 0; rr.append([(W/2-.015+x,cy+(r_-teeth*(.5-.5*math.cos(j/n*72*2*math.pi)))*math.cos(j/n*2*math.pi),(r_-teeth*(.5-.5*math.cos(j/n*72*2*math.pi)))*math.sin(j/n*2*math.pi)) for j in range(n)])
    P.append(loft('crown',rr,GOLD)); 
    seat=[[(W/2-.02+x,cy+r_*math.cos(j/90*2*math.pi),r_*math.sin(j/90*2*math.pi)) for j in range(90)] for x,r_ in [(-.05,.362),(.012,.362),(.014,.350),(.0,.342),(-.05,.340)]]; P.append(loft('seat',seat,GOLD,False,False))
    # the side button lies flush
    def pill(x,y0,l,w,h,mt,name):
        rr=[]
        for xx,k in [(-.06,1),(h*.4,1),(h*.8,.93),(h,.80),(h,.02)]:
            sec=[]
            for j in range(48):
                a=j/48*2*math.pi; sec.append((x+xx,y0+(l/2-w/2)*math.copysign(1,math.sin(a) if abs(math.sin(a))>1e-6 else 1)+w/2*k*math.sin(a),w/2*k*math.cos(a)))
            rr.append(sec)
        P.append(loft(name,rr,mt))
    pill(W/2-.012,-.62,1.12,.25,.006,DARK,'gap'); pill(W/2-.012,-.62,1.075,.205,.028,GOLD,'button')
    # strap
    ay,bz,cz=J.get('loop',[3.12,2.62,-2.02]); N=420; a0=math.asin((H/2-.16)/ay); raw=[]
    for i in range(N+1):
        a=a0+(2*math.pi-2*a0)*i/N; low=max(0,-math.sin(a)); raw.append((ay*pw(math.sin(a),1-.16*low),cz+bz*pw(math.cos(a),1-.08*low)))
    L=[0]
    for i in range(N): L.append(L[-1]+math.hypot(raw[i+1][0]-raw[i][0],raw[i+1][1]-raw[i][1]))
    TOT=L[-1]
    def at(s):
        s=min(max(s,0),TOT); k=max(1,min(N,next((i for i,v in enumerate(L) if v>=s),N))); f=(s-L[k-1])/(L[k]-L[k-1]); y=raw[k-1][0]+(raw[k][0]-raw[k-1][0])*f; z=raw[k-1][1]+(raw[k][1]-raw[k-1][1])*f
        i0,i1=max(0,k-3),min(N,k+2); ty,tz=raw[i1][0]-raw[i0][0],raw[i1][1]-raw[i0][1]; l=math.hypot(ty,tz); ty/=l; tz/=l; ny,nz=tz,-ty
        if ny*y+nz*(z-cz)<0: ny,nz=-ny,-nz
        return y,z,ty,tz,ny,nz
    def width(s): e_=min(s,TOT-s); return 2.42-.34*min(1,e_/5.0)
    def strip(s0,s1,off,th,grow,mt,name,ends=True,puff=0,m=170,ex=.16):
        rr=[]
        for i in range(m+1):
            s=s0+(s1-s0)*i/m; y,z,ty,tz,ny,nz=at(s); e_=min(i,m-i)/m*(s1-s0); k=1 if not ends else min(1,(max(e_,0)/.05+.0)**.5) if e_<.05 else 1; w=(width(s)+grow)*(1 if not ends else .985+.015*k); sec=[]
            for j in range(44):
                b=j/44*2*math.pi; cx=pw(math.cos(b),ex)*w/2; h=pw(math.sin(b),.55)*th/2*max(k,.25)
                if h>0 and puff: h+=puff*(1-abs(2*cx/w)**4)
                sec.append((cx,y+ny*(off+h),z+nz*(off+h)))
            rr.append(sec)
        P.append(loft(name,rr,mt)); return P[-1]
    lug=.30
    strip(-0,lug,.03,.27,.05,GOLD,'lug1',False,0,16,.12); strip(TOT-lug,TOT,.03,.27,.05,GOLD,'lug2',False,0,16,.12)
    strip(lug+.015,TOT-lug-.015,.055,.16,0,LEATHER,'strap',True,.035); strip(lug+.02,TOT-lug-.02,-.065,.085,-.012,WHITE,'lining',True)
    # white stitches along both edges, each one a small rounded thread
    vv=[];ff=[]; step=.215; s=lug+.17; 
    while s<TOT-lug-.15:
        for side in(-1,1):
            y,z,ty,tz,ny,nz=at(s); x=side*(width(s)/2-.17); hgt=.055+.08+.035*(1-abs(2*x/width(s))**4)+.004; b=len(vv); sl=.072
            for i in range(9):
                a=-1+2*i/8; rad=.0185*max(0.05,(1-a**6))**.5; lift=-.016*a*a*a*a
                for j in range(10):
                    c=j/10*2*math.pi; off=hgt+lift+rad*math.sin(c)*.8; vv.append((x+rad*math.cos(c)+side*.012*a,y+ty*sl*a+ny*off,z+tz*sl*a+nz*off))
            for i in range(8):
                for j in range(10): ff.append((b+i*10+j,b+i*10+(j+1)%10,b+(i+1)*10+(j+1)%10,b+(i+1)*10+j))
        s+=step
    P.append(mesh('stitch',vv,ff,THREAD))
    return zf-.03+.155+.003
def device():
    e=bpy.data.objects.new('dev',None); COL.objects.link(e); P=[]; pr=[(E*(1-math.sin(i/10*math.pi/2)),-T/2+E*(1-math.cos(i/10*math.pi/2))) for i in range(11)]
    gd=.135 if K!='watch' else .17
    zf=T/2 if K!='watch' else T/2-E+math.sqrt(E*E-(E-gd)**2)
    front=[(d,-z) for d,z in reversed(pr) if K!='watch' or d<gd]
    if K=='watch': zs=ur(P)
    else: P.append(loft('frame',[ring(d,z) for d,z in pr+front+[(gd-.005,zf+.0001),(gd+.01,zf-.03)]],TI))
    if K=='watch': pass
    elif 0: P.append(loft('glass',[ring(gd,zf-.03)]+[ring(gd+.26*(1-math.cos(a)),zf-.004+.10*math.sin(a)) for a in [i/8*math.pi/2 for i in range(9)]],GL,False)); zs=zf-.004+.10+.004
    else: P.append(loft('glass',[ring(.135,T/2-.03),ring(.135,T/2-.006),ring(.142,T/2+.003),ring(.155,T/2+.006)],GL,False)); zs=T/2+.0075
    m=bpy.data.materials.new('scr'); m.use_nodes=True; t=m.node_tree; t.nodes.clear(); o=t.nodes.new('ShaderNodeOutputMaterial'); em=t.nodes.new('ShaderNodeEmission'); ti=t.nodes.new('ShaderNodeTexImage'); ti.image=bpy.data.images.load(J['tex']); em.inputs[1].default_value=.9; t.links.new(ti.outputs[0],em.inputs[0]); t.links.new(em.outputs[0],o.inputs[0])
    pp=ring((W-SW)/2+.01,zs); so=mesh('scr',pp,[tuple(range(len(pp)))],m); uv=so.data.uv_layers.new()
    for i,q in enumerate(pp): uv.data[i].uv=(q[0]/SW+.5,q[1]/SH+.5)
    P.append(so)
    def box(x,y,z,sx,sy,sz,mt,bv):
        bpy.ops.mesh.primitive_cube_add(size=1); b=bpy.context.object; b.scale=(sx,sy,sz); b.location=(x,y,z); bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
        q=b.modifiers.new('b','BEVEL'); q.width=bv; q.segments=5; b.data.materials.append(mt); bpy.ops.object.shade_smooth(); P.append(b)
    if K=='phone':
        for x,y,l in [(-1,4.75,.75),(-1,3.0,1.35),(-1,1.25,1.35),(1,2.75,2.25),(1,-2.6,1.7)]: box(x*(W/2+.018),y,0,.10,l,.30,TI,.045)
    if 0:
        bpy.ops.mesh.primitive_cylinder_add(vertices=96,radius=.37,depth=.34,location=(W/2+.13,.92,0),rotation=(0,math.pi/2,0)); b=bpy.context.object; q=b.modifiers.new('b','BEVEL'); q.width=.05; q.segments=4; b.data.materials.append(TI); bpy.ops.object.shade_smooth(); P.append(b)
        box(W/2+.0,-.62,0,.09,1.15,.26,TI,.04)
        # the band is one soft loop behind the case
        ay,bz,cz=J.get('loop',[3.42,2.75,-2.5]); n=140; a0=math.asin((H/2-.40)/ay); OUT=[];INN=[]; pw=lambda v,k: math.copysign(abs(v)**k,v)
        WHITE=mat('white',(.86,.85,.83),0,.55)
        pts=[]
        for i in range(n+1):
            a=a0+(2*math.pi-2*a0)*i/n; low=max(0,-math.sin(a)); k=1-.22*low
            pts.append((ay*pw(math.sin(a),k),cz+bz*pw(math.cos(a),1-.12*low)))
        def strip(off,th,grow,mt,name):
            rr=[]
            for i,(y,z) in enumerate(pts):
                y0,z0=pts[max(0,i-1)]; y1,z1=pts[min(n,i+1)]; ty,tz=y1-y0,z1-z0; l=math.hypot(ty,tz); ny,nz=tz/l,-ty/l
                if ny*y+nz*(z-cz)<0: ny,nz=-ny,-nz
                s_=min(i,n-i)/n; w=3.0-.7*min(1,s_/.20)+grow; sec=[]
                for j in range(32):
                    b=j/32*2*math.pi; cx=pw(math.cos(b),.2)*w/2; h=off+pw(math.sin(b),.6)*th/2; sec.append((cx,y+ny*h,z+nz*h))
                rr.append(sec)
            return loft(name,rr,mt)
        P.append(strip(.06,.15,0,BAND,'band')); P.append(strip(-.075,.13,-.02,WHITE,'lining'))
    for q in P: q.parent=e
    e.rotation_euler=Euler([math.radians(a) for a in J['rot']],'XYZ'); e.location=J['loc']; bpy.context.view_layer.update()
    if J.get('rest'):   # stand exactly on the plinth
        low=min((q.matrix_world@v.co).y for q in P for v in q.data.vertices); e.location.y-=low-.004; bpy.context.view_layer.update()
    return e,zs
e,zs=device()
if J.get('empty'):   # only the wall and the light
    for c in e.children: c.hide_render=True
# room
u=J['unit']   # size of the room follows the device
def rbox(x0,x1,y0,y1,z0,z1,mt,bv):
    bpy.ops.mesh.primitive_cube_add(size=1); b=bpy.context.object; b.scale=(x1-x0,y1-y0,z1-z0); b.location=((x0+x1)/2,(y0+y1)/2,(z0+z1)/2); bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    q=b.modifiers.new('b','BEVEL'); q.width=bv; q.segments=5; b.data.materials.append(mt); bpy.ops.object.shade_smooth(); return b
fl=J['floor']*u; B=60*u
if J.get('arch'):
    aw,ah,zw=[v*u for v in J['arch']]; fl=J['floor']*u; N=48
    arc=[(aw,fl)]+[(aw*math.cos(i/N*math.pi),ah+aw*math.sin(i/N*math.pi)) for i in range(N+1)]+[(-aw,fl)]
    B=60*u; v=[];f=[]
    # wall with an arch: strips from the arch out to a large frame
    out=[(B,fl)]+[(B if math.cos(i/N*math.pi)>.7 else (-B if math.cos(i/N*math.pi)<-.7 else B*math.cos(i/N*math.pi)/.7),(B if abs(math.cos(i/N*math.pi))<=.7 else ah+(B-ah)*math.sin(i/N*math.pi)/.714)) for i in range(N+1)]+[(-B,fl)]
    z=zw
    for a,o in zip(arc,out): v+=[(a[0],a[1],z),(o[0],o[1],z)]
    for i in range(len(arc)-1): f.append((2*i,2*i+1,2*i+3,2*i+2))
    mesh('wall',v,f,WALL,False)
    dp=J['depth']*u; r=.35*u; prof=[(0,0)]; v=[];f=[]
    for a in arc: v+=[(a[0],a[1],z),(a[0],a[1],z-dp)]
    for i in range(len(arc)-1): f.append((2*i,2*i+2,2*i+3,2*i+1))
    mesh('niche',v,f,WALL,True)
    mesh('back',[(x,y,z-dp) for x,y in arc],[tuple(range(len(arc)))],WALL,False)
    mesh('floor',[(-B,fl,40*u),(B,fl,40*u),(B,fl,z-dp),(-B,fl,z-dp)],[(0,1,2,3)],STONE,False)
else:
    z=J['back']*u; mesh('wall',[(-B,fl,z),(B,fl,z),(B,B,z),(-B,B,z)],[(0,1,2,3)],WALL,False); mesh('floor',[(-B,fl,40*u),(B,fl,40*u),(B,fl,z),(-B,fl,z)],[(0,1,2,3)],STONE,False)
for x0,x1,y0,y1,z0,z1 in J['blocks']: rbox(x0*u,x1*u,y0*u,y1*u,z0*u,z1*u,STONE,.10*u)
# sun through a tall window
s=J['sun']; d=Vector(s['dir']).normalized(); l=bpy.data.lights.new('sun','SUN'); l.energy=s['power']; l.angle=math.radians(s.get('soft',1.6)); l.color=s.get('col',[1,.83,.62]); o=bpy.data.objects.new('sun',l); o.rotation_euler=(-d).to_track_quat('-Z','Y').to_euler(); COL.objects.link(o)
if s.get('window'):
    c=Vector(s['at'])*u+d*26*u; q=d.to_track_quat('Z','Y'); X=q@Vector((1,0,0)); Y=q@Vector((0,1,0)); BL=mat('b',(.05,.05,.05),0,1)
    for x0,x1,y0,y1 in s['window']:
        p=[c+X*(a*u)+Y*(b*u) for a,b in [(x0,y0),(x1,y0),(x1,y1),(x0,y1)]]; m=mesh('g',[tuple(k) for k in p],[(0,1,2,3)],BL,False); m.visible_camera=False; m.visible_diffuse=False; m.visible_glossy=False
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(*J.get('sky',[.80,.80,.84]),1); w.node_tree.nodes['Background'].inputs[1].default_value=J.get('fill',.62)
if J.get('cards'):
    t=w.node_tree; bg=t.nodes['Background']; o_=t.nodes['World Output']; b2=t.nodes.new('ShaderNodeBackground'); b2.inputs[0].default_value=(*J.get('dark',[.16,.135,.115]),1); lp=t.nodes.new('ShaderNodeLightPath'); m=t.nodes.new('ShaderNodeMixShader'); t.links.new(lp.outputs['Is Glossy Ray'],m.inputs[0]); t.links.new(bg.outputs[0],m.inputs[1]); t.links.new(b2.outputs[0],m.inputs[2]); t.links.new(m.outputs[0],o_.inputs[0])
    for loc,sz,pwr,col in J['cards']:
        m=bpy.data.materials.new('card'); m.use_nodes=True; tt=m.node_tree; tt.nodes.clear(); em=tt.nodes.new('ShaderNodeEmission'); em.inputs[0].default_value=(*col,1); em.inputs[1].default_value=pwr; oo=tt.nodes.new('ShaderNodeOutputMaterial'); tt.links.new(em.outputs[0],oo.inputs[0])
        x,y=sz[0]/2*u,sz[1]/2*u; c=mesh('card',[(-x,-y,0),(x,-y,0),(x,y,0),(-x,y,0)],[(0,1,2,3)],m,False); c.location=Vector(loc)*u; c.rotation_euler=(e.location-Vector(loc)*u).to_track_quat('Z','Y').to_euler(); c.visible_camera=False; c.visible_diffuse=False; c.visible_shadow=False
V=J['view']; dist=V*85/36; cd=bpy.data.cameras.new('c'); cd.lens=85; cd.sensor_fit='VERTICAL'; cd.sensor_height=36; cd.clip_end=5000; cd.dof.use_dof=bool(J.get('fstop')); cd.dof.aperture_fstop=J.get('fstop',8); cd.dof.focus_distance=dist-e.location.z-.4; co=bpy.data.objects.new('c',cd); co.location=(0,J['eye'],dist); COL.objects.link(co); sc.camera=co; cd.shift_y=(J['mid']-J['eye'])/V
r=sc.render; r.engine='CYCLES'; r.resolution_x,r.resolution_y=J['w'],J['h']; r.filepath=os.path.abspath(J['out']); r.image_settings.file_format='PNG'; r.image_settings.color_depth='16'
sc.cycles.samples=J.get('samples',24); sc.cycles.use_denoising=True; sc.cycles.max_bounces=6; sc.view_settings.view_transform='AgX' if J.get('agx') else 'Standard'; sc.view_settings.exposure=J.get('exp',0)
bpy.context.view_layer.update()
from bpy_extras.object_utils import world_to_camera_view as wc
q=[]
for x,y in [(-1,1),(1,1),(1,-1),(-1,-1)]: p=wc(sc,co,e.matrix_world@Vector((x*SW/2,y*SH/2,zs))); q.append([p.x*J['w'],(1-p.y)*J['h']])
json.dump(dict(q=q,r=(R*1.12-(W-SW)/2)/SW),open(J['out']+'.json','w')); bpy.ops.render.render(write_still=True)
