# Builds one realistic phone and renders it with a see-through background.
# usage: phone.py job.json ; job: {out,w,h,samples,phones:[{tex,rot,loc}],lens,cam,floor}
import bpy,math,json,sys
from mathutils import Matrix,Vector,Euler
J=json.load(open(sys.argv[1]))
W,H,T,SW,SH,R,E,BTN=J.get('dim',[7.80,16.34,.875,7.29,7.29*2868/1320,1.33,.20,1])
def ring(d,z,n=26,p=2.35):
    hw,hh,r=W/2-d,H/2-d,max(R*1.12-d,.02); o=[]
    for q,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for i in range(n+1):
            a=i/n*math.pi/2; a=a if q%2==0 else math.pi/2-a
            c,s=math.cos(a)**(2/p) if math.cos(a)>1e-9 else 0,math.sin(a)**(2/p) if math.sin(a)>1e-9 else 0
            o.append((sx*(hw-r+r*c),sy*(hh-r+r*s),z))
    return o
def loft(name,rings,mat,cap0=True,cap1=True):
    n=len(rings[0]); v=[p for r in rings for p in r]; f=[]
    for k in range(len(rings)-1):
        for i in range(n):
            j=(i+1)%n; f.append((k*n+i,k*n+j,(k+1)*n+j,(k+1)*n+i))
    if cap0: f.append(tuple(range(n))[::-1])
    if cap1: f.append(tuple((len(rings)-1)*n+i for i in range(n)))
    m=bpy.data.meshes.new(name); m.from_pydata(v,[],f); m.materials.append(mat)
    o=bpy.data.objects.new(name,m); bpy.context.collection.objects.link(o)
    for p in m.polygons: p.use_smooth=len(p.vertices)==4
    return o
def mat(name,col,metal,rough,coat=0):
    m=bpy.data.materials.new(name); m.use_nodes=True; b=m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=(*col,1); b.inputs['Metallic'].default_value=metal; b.inputs['Roughness'].default_value=rough
    if coat: b.inputs['Coat Weight'].default_value=coat
    return m
bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene
c=J.get('metal',[.30,.285,.265])
TI=mat('ti',c,1,J.get('rough',.27)); GL=mat('glass',(.002,.002,.0025),0,.06); GAP=mat('gap',(.001,.001,.001),0,.6)
def phone(tex,rot,loc,scale=1):
    e=bpy.data.objects.new('phone',None); bpy.context.collection.objects.link(e)
    pr=[]
    for i in range(9): a=i/8*math.pi/2; pr.append((E*(1-math.sin(a)),-T/2+E*(1-math.cos(a))))
    back=pr; front=[(d,-z) for d,z in reversed(pr)]
    parts=[loft('frame',[ring(d,z) for d,z in back+front+[(.115+.0,T/2+.0001),(.13,T/2-.02)]],TI,True,True)]
    parts.append(loft('glass',[ring(.135,T/2-.03),ring(.135,T/2-.006),ring(.142,T/2+.003),ring(.155,T/2+.006)],GL,False,True))
    im=bpy.data.images.load(tex); m=bpy.data.materials.new('scr'); m.use_nodes=True; t=m.node_tree; t.nodes.clear()
    o=t.nodes.new('ShaderNodeOutputMaterial'); em=t.nodes.new('ShaderNodeEmission'); ti=t.nodes.new('ShaderNodeTexImage'); ti.image=im; ti.interpolation='Cubic'
    em.inputs['Strength'].default_value=J.get('glow',1.); t.links.new(ti.outputs[0],em.inputs[0]); t.links.new(em.outputs[0],o.inputs[0])
    z=T/2+.0075; me=bpy.data.meshes.new('scr'); pp=ring((W-SW)/2+.01,z); me.from_pydata(pp,[],[tuple(range(len(pp)))])
    uv=me.uv_layers.new(); 
    for i,q in enumerate(pp): uv.data[i].uv=(q[0]/SW+.5,q[1]/SH+.5)
    me.materials.append(m); so=bpy.data.objects.new('scr',me); bpy.context.collection.objects.link(so); parts.append(so)
    # buttons
    for x,y,l in [] if not BTN else [(-1,4.75,.75),(-1,3.0,1.35),(-1,1.25,1.35),(1,2.75,2.25),(1,-2.6,1.7)]:
        bpy.ops.mesh.primitive_cube_add(size=1); b=bpy.context.object; b.scale=(.10,l,.30); b.location=(x*(W/2+.018),y,0)
        bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
        bv=b.modifiers.new('b','BEVEL'); bv.width=.045; bv.segments=4; b.data.materials.append(TI); bpy.ops.object.shade_smooth(); parts.append(b)
    for q in parts: q.parent=e
    e.rotation_euler=Euler([math.radians(a) for a in rot],'XYZ'); e.location=loc; e.scale=(scale,)*3
    bpy.context.view_layer.update(); return e
PH=[phone(p['tex'],p['rot'],p['loc'],p.get('scale',1)) for p in J['phones']]
def light(loc,to,size,power,col):
    l=bpy.data.lights.new('a','AREA'); l.shape='RECTANGLE'; l.size,l.size_y=size; l.energy=power; l.color=col
    o=bpy.data.objects.new('a',l); o.location=loc; o.rotation_euler=(Vector(to)-Vector(loc)).to_track_quat('-Z','Y').to_euler(); bpy.context.collection.objects.link(o)
for L in J['lights']: light(**L)
if J.get('floor') is not None:
    bpy.ops.mesh.primitive_plane_add(size=400,location=(0,J['floor'],0),rotation=(math.pi/2,0,0)); bpy.context.object.rotation_euler=(-math.pi/2,0,0)
    bpy.context.object.data.materials.append(mat('floor',(.004,.004,.004),0,J.get('floorrough',.18)))
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(*J.get('world',[.0,.0,.0]),1)
cd=bpy.data.cameras.new('c'); cd.lens=J.get('lens',85); cd.sensor_fit='VERTICAL'; cd.sensor_height=36
co=bpy.data.objects.new('c',cd); co.location=J['cam']; co.rotation_euler=(Vector(J.get('look',[0,0,0]))-Vector(J['cam'])).to_track_quat('-Z','Y').to_euler(); bpy.context.collection.objects.link(co); sc.camera=co
cd.shift_x,cd.shift_y=J.get('shift',[0,0])
r=sc.render; r.engine='CYCLES'; r.resolution_x,r.resolution_y=J['w'],J['h']; r.film_transparent=J.get('clear',True); r.filepath=__import__('os').path.abspath(J['out']); r.image_settings.file_format='PNG'; r.image_settings.color_mode='RGBA'; r.image_settings.color_depth='16'
sc.cycles.samples=J.get('samples',48); sc.cycles.use_denoising=True; sc.cycles.max_bounces=5; sc.view_settings.view_transform='Standard'
bpy.context.view_layer.update()
from bpy_extras.object_utils import world_to_camera_view as wc
out=[]
for e in PH:
    q=[]
    for x,y in [(-1,1),(1,1),(1,-1),(-1,-1)]:
        p=wc(sc,co,e.matrix_world@Vector((x*SW/2,y*SH/2,T/2+.0075))); q.append([p.x*J['w'],(1-p.y)*J['h']])
    out.append(q)
json.dump(out,open(J['out'].replace('.png','.json'),'w'))
bpy.ops.render.render(write_still=True)
