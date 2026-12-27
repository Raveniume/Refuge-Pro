"""Orthographic inventory pass for StarBreaker 0.4 entity exports. Requires moderngl, numpy, Pillow."""
from pathlib import Path
from io import BytesIO
from PIL import Image
import struct, json, sys
import numpy as np
import moderngl as gl

base, dest = map(Path,sys.argv[1:3])
dest.mkdir(exist_ok=True,parents=True)
ctx=gl.create_standalone_context()
ctx.enable(gl.DEPTH_TEST)
program=ctx.program(vertex_shader="""#version 330
in vec3 vertex, normal;
in vec2 uv;
out vec3 N;
out vec2 st;
out vec3 surfacePos;
void main(){gl_Position=vec4(vertex,1.);surfacePos=vertex;N=normal;st=uv;}
""",fragment_shader="""#version 330
in vec3 N,surfacePos;
in vec2 st;
uniform vec3 base;
uniform vec2 scale;
uniform sampler2D diffuse, bump;
uniform float spec,roughness,detail;
uniform int decal;
out vec4 rgba;
void main(){
 vec3 n=normalize(N+vec3(.00001));
 if(n.z<0.)n=-n;
 vec4 px=texture(diffuse,st*scale);
 if(decal>0 && px.a<.42)discard;
 vec2 uv=st*scale;
 // Derive a cotangent frame from the actual UV chart instead of adding
 // tangent-space red/green directly to the screen-space normal.
 vec3 du=dFdx(surfacePos),dv=dFdy(surfacePos);
 vec2 u=dFdx(uv),v=dFdy(uv);
 vec3 T=cross(dv,n)*u.x+cross(n,du)*v.x;
 vec3 B=cross(dv,n)*u.y+cross(n,du)*v.y;
 float norm=max(dot(T,T),dot(B,B));
 vec2 grain=texture(bump,uv).rg*2.-1.;
 if(norm>1.e-16)n=normalize(n+(T*grain.x+B*grain.y)*inversesqrt(norm)*.43);
 vec3 pigment=max(base,vec3(.009))*mix(vec3(1.),pow(px.rgb,vec3(1.65)),decal>0?.92:detail);
 vec3 l=normalize(vec3(-.35,.63,.75));
 vec3 r=reflect(vec3(0.,0.,-1.),n);
 float edge=pow(1.-clamp(n.z,0.,1.),3.);
 float beam=exp(-pow(abs(r.y-.58)/(.095+.16*roughness),2.));
 float sheen=pow(max(0.,dot(n,normalize(vec3(-.33,.58,1.4)))),mix(96.,18.,roughness));
 vec3 metal=mix(vec3(.86,.94,1.),sqrt(pigment),spec*.62);
 vec3 lit=pigment*(.42+1.03*max(0.,dot(n,l))+.24*max(0.,n.x));
 lit+=metal*(.005+.119*beam*(.55+spec)+.145*edge+.16*sheen);
 lit+=vec3(.079,.046,.025)*max(0.,dot(n,normalize(vec3(.74,-.64,-.27))));
 lit+=vec3(.025,.051,.085)*max(0.,dot(n,normalize(vec3(-.35,.74,-.61))));
 if(detail>.60){
   float strip=exp(-pow(abs(r.y-.12)/.15,2.))+.55*exp(-pow(abs(r.y+.73)/.16,2.));
   lit+=vec3(.84,.91,1.)*strip*spec*(.48-.40*roughness);
   if(spec>.96 && roughness<.22){
     float studio=smoothstep(.05,.10,r.y)*(1.-smoothstep(.46,.55,r.y));
     lit+=vec3(.74,.79,.86)*(.9*studio+.13*max(0.,n.y));
   }
 }
 // Narrow overhead strip plus cool edge and a weaker warm bounce. Keep
 // matte furniture diffuse and metal edges bright without lifting the blacks.
 float polish=smoothstep(.1,.76,spec)*(1.-roughness*.66);
 float key=exp(-pow(abs(r.y-.39)/(.055+.085*roughness),2.));
 float lower=exp(-pow(abs(r.y+.54)/(.06+.11*roughness),2.));
 lit*=.82+.23*max(n.y,0.);
 lit+=vec3(.74,.87,1.)*(.055+.32*polish)*key;
 lit+=vec3(1.,.86,.7)*(.018+.13*polish)*lower;
 lit+=vec3(.42,.64,.92)*pow(max(0.,n.y),4.)*.28;
 vec3 rgb=pow(lit,vec3(.46));
 float y=dot(rgb,vec3(.2126,.7152,.0722));
 rgba=vec4(mix(vec3(y),rgb,1.16),1.);
}""")
program['diffuse']=0
program['bump']=1
# Contact shading in view space. The coverage channel remains premultiplied
# only inside the MSAA target. WebP stores straight alpha.
finish=ctx.program(vertex_shader="""#version 330
out vec2 uv;
void main(){uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(uv*2.-1.,0,1);}
""",fragment_shader="""#version 330
uniform sampler2D frame,depth;
in vec2 uv;
out vec4 color;
void main(){
 vec4 sampleColor=texture(frame,uv);
 if(sampleColor.a<.01)discard;
 vec2 texel=1./vec2(textureSize(frame,0));
 float z=texture(depth,uv).r;
 float occ=0.;
 for(int k=0;k<24;k++){
   float u=float(k)+.5;
   vec2 d=vec2(cos(2.4*u),sin(2.4*u));
   float delta=z-texture(depth,uv+d*texel*(1.4+u*.63)).r;
   occ+=smoothstep(.002,.026,delta)*(1.-smoothstep(.16,.39,delta));
 }
 vec3 rgb=sampleColor.rgb/sampleColor.a;
 rgb*=1.-.030*occ;
 vec3 adjacent=vec3(0.);
 for(int k=0;k<4;k++){
   vec2 p=vec2(cos(float(k)*1.5707963),sin(float(k)*1.5707963));
   vec4 side=texture(frame,uv+p*texel*2.);
   adjacent+=side.a>.98?side.rgb:rgb;
 }
 rgb+=clamp((rgb-adjacent*.25)*.38,vec3(-.07),vec3(.07));
 color=vec4(clamp((rgb-.29)*1.10+.29,0.,1.),sampleColor.a);
}""")
finish['frame']=0
finish['depth']=1
quad=ctx.vertex_array(finish,[])
view=np.array([[0.,0.,1.],[-.125,.992,0.],[-.992,-.125,0.]])
def matrix(node):
    return np.array(node.get('matrix',np.eye(4))).reshape(4,4).T

def geometry(src):
    raw=src.read_bytes()
    length=struct.unpack_from('<I',raw,12)[0]
    g=json.loads(raw[20:20+length])
    buf=memoryview(raw)[28+length:]
    def data(i):
        v=g['bufferViews'][i];start=v.get('byteOffset',0)
        return buf[start:start+v['byteLength']]
    def attr(i):
        a=g['accessors'][i];count=a['count']
        size={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
        return np.frombuffer(data(a['bufferView']),{5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1'}[a['componentType']],
            count=count*size,offset=a.get('byteOffset',0)).reshape(count,size)
    transforms={}
    def walk(i,parent):
        n=g['nodes'][i];t=parent @ matrix(n);transforms[i]=t
        for child in n.get('children',[]):walk(child,t)
    for i in g['scenes'][0]['nodes']:walk(i,np.eye(4))
    bones={};meshes=[]
    for i,t in transforms.items():
        n=g['nodes'][i]
        label=n.get('name','').lower()
        bones.setdefault(label,view @ t[:3,3])
        if 'mesh' not in n:continue
        joints=None
        if 'skin' in n:
            skin=g['skins'][n['skin']]
            joints=np.array([transforms[k] for k in skin['joints']]) @ attr(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
        for pr in g['meshes'][n['mesh']]['primitives']:
            m=g['materials'][pr['material']] if 'material' in pr else {}
            name=m.get('name','').lower()
            if any(x in name for x in ('proxy','nodraw','_pom_','_poms_','collider')):continue
            a=pr['attributes'];idx=attr(pr['indices']).ravel()
            indices,reverse=np.unique(idx,return_inverse=True)
            v=attr(a['POSITION'])[indices];norm=attr(a['NORMAL'])[indices] if 'NORMAL' in a else np.zeros_like(v)
            uv=attr(a['TEXCOORD_0'])[indices] if 'TEXCOORD_0' in a else np.zeros((len(v),2))
            if joints is not None and 'JOINTS_0' in a:
                j=attr(a['JOINTS_0'])[indices];w=attr(a['WEIGHTS_0'])[indices]
                tr=np.einsum('ni,nijk->njk',w,joints[j])
                tr[w.sum(1)<.001]=t
                pos=(np.einsum('nij,nj->ni',tr[:,:3,:3],v)+tr[:,:3,3]) @ view.T
                normal=np.einsum('nij,nj->ni',tr[:,:3,:3],norm) @ view.T
            else:
                pos=(v @ t[:3,:3].T+t[:3,3]) @ view.T
                normal=norm @ t[:3,:3].T @ view.T
            meshes.append((pos,normal,uv,reverse.astype('i4'),m))
    def image(i):
        img=g['images'][g['textures'][i]['source']]
        return Image.open(BytesIO(data(img['bufferView']))).convert('RGBA')
    return meshes,bones,image

def finish_for_part(family, name, color, spec, rough, standard, slot):
    # These exports bake the same tint slot into unrelated surfaces.
    # Keep furniture, metal and rubber separate even with a custom livery.
    part=name.lower().split('mtl_')[-1]
    if standard and slot and family.endswith('_energy_01') and family.startswith('volt_'):
        if slot==3:return (.52,.319,.058),.64,.38,.81
        return ((.024,.113,.24) if slot==1 else (.022,.09,.19)),.18,.50,.80
    if standard and family in ('lbco_sniper_energy_01','lbco_sniper_energy_imp01','lbco_rifle_energy_01','lbco_pistol_energy_01'):
        imperial=family=='lbco_sniper_energy_imp01'
        if slot==3 and 'wood' in part:
            return ((.025,.021,.018) if imperial else (.185,.023,.012)),.26,.39,.84
        if slot==1 and imperial:return (.62,.43,.16),.70,.29,.79
        if slot==1:return (.049,.052,.060),.45,.44,.77
    if standard and family in ('behr_rifle_ballistic_01','behr_rifle_ballistic_02_civilian',
            'behr_smg_ballistic_01','behr_pistol_ballistic_01','behr_sniper_ballistic_01',
            'behr_lmg_ballistic_01') and slot:
        if slot==1 and not name.startswith('mgzn'):
            silver=.19 if family in ('behr_rifle_ballistic_01','behr_lmg_ballistic_01') else .52
            return (silver*.92,silver*.97,silver),.34,.41,.70
        return (.017,.019,.022),.16,.63,.80
    if family=='none_rifle_multi_01':
        if part.startswith('trim_01'):return (.32,.16,.12),.19,.42,.99
        if part.startswith('secondary_body'):return ((.37,.052,.041) if standard else color),.45,.46,.87
        for key,material in [
            ('metal_internal',(.27,.27,.27)),('metal_external',(.18,.18,.21)),
            ('metal_lasercut',(.13,.13,.13)),('copper',(.86,.52,.12)),
            ('blue_plastic',(.023,.052,.095)),('red_plastic',(.32,.022,.019)),
            ('yellow_plastic',(.57,.36,.084)),('orange_plastic',(.53,.10,.045)),
            ('black_',(.036,.039,.042)),('primary_body',(.057,.061,.068)),
            ('trim_02',(.28,.041,.025))]:
            if part.startswith(key):return material,.44 if 'metal' in part else .14,.53,.86
    if family=='hdgw_rifle_ballistic_01':
        if part.startswith('primary_body') and not name.startswith('mgzn'):
            return ((.42,.078,.034) if standard else color),.18,.33,.90
        if part.startswith(('secondary_01','tertiary_parts')):
            return ((.18,.20,.23) if standard else color),1.,.19,.64
    if family=='behr_rifle_ballistic_03':
        if part.startswith('primary_body') and not name.startswith('mgzn'):
            return ((.63,.66,.70) if standard else color),.30,.39,.62
        if part.startswith(('secondary_body','tertiary_body','rubber_grip','plastic_grip')):
            return ((.025,.028,.034) if standard else color),.18,.61,.89
    return color,spec,rough,.60

def render(src,variantColors):
    chunks,bones,image=geometry(src)
    world=np.concatenate([v for v,*rest in chunks])
    lo=world.min(0);hi=world.max(0);span=hi-lo;center=(lo+hi)*.5
    # Remove the view tilt before measuring model length, height and width.
    measured=np.ptp(world @ np.linalg.inv(view.T),axis=0)
    # Two exports have loose cosmetic objects outside the gun. Reject only
    # triangles inside those reviewed isolated components, before measuring.
    detached = {'klwe_pistol_energy_01':(.403,.458,.777,.916), 'gmni_rifle_ballistic_01':(0,.045,.46,.57)}
    for family,(left,right,top,bottom) in detached.items():
        if not src.stem.startswith(family):continue
        trimmed=[]
        for v,n,uv,idx,m in chunks:
            x,y=(((v-center)/span*[.97,-.97,1])+.5)[:,:2].T
            outside=(x>left)&(x<right)&(y>top)&(y<bottom)
            triangles=idx.reshape(-1,3)
            remaining=triangles[~outside[triangles].all(axis=1)]
            if len(remaining):
                ids,ii=np.unique(remaining.ravel(),return_inverse=True)
                trimmed.append((v[ids],n[ids],uv[ids],ii.astype('i4'),m))
        chunks=trimmed
        world=np.concatenate([v for v,*rest in chunks])
        lo=world.min(0);hi=world.max(0);span=hi-lo;center=(lo+hi)*.5
        measured=np.ptp(world @ np.linalg.inv(view.T),axis=0)
    width=1640;height=round(width*span[1]/span[0])
    if height<40 or height>2180:raise ValueError('invalid bounds')
    textures={};draws=[]
    def tex(spec,unit):
        key=spec.get('index',-unit-1)
        if key not in textures:
            if key<0:t=ctx.texture((1,1),3,bytes([128,128,255] if unit else [255]*3))
            else:
                px=image(key)
                t=ctx.texture(px.size,4,px.tobytes())
            t.build_mipmaps(); textures[key]=t
        return textures[key]
    for v,n,uv,idx,m in chunks:
        if 'stencil_decal' in m.get('name','').lower():continue  # runtime serial-number surface
        positions=(v-center)/span*[1.94,1.94,-1.92]
        vb=ctx.buffer(np.hstack([positions,n,uv]).astype('f4').tobytes());eb=ctx.buffer(idx.tobytes())
        vao=ctx.vertex_array(program,[(vb,'3f 3f 2f','vertex','normal','uv')],eb)
        pbr=m.get('pbrMetallicRoughness',{})
        albedo=pbr.get('baseColorTexture',{})
        scale=albedo.get('extensions',{}).get('KHR_texture_transform',{}).get('scale',[1,1])
        draws.append((vao,vb,eb,m,tex(albedo,0),tex(m.get('normalTexture',{}),1),scale,pbr))
    ms=ctx.simple_framebuffer((width,height),components=4,samples=4)
    plane=ctx.texture((width,height),4)
    depth=ctx.depth_texture((width,height))
    depth.compare_func=''
    flat=ctx.framebuffer([plane],depth)
    out=ctx.simple_framebuffer((width,height),components=4)
    ports={}
    for i,k in enumerate(('sight_attachment','barrel_attachment','underbarrel_attachment')):
        if k not in bones:continue
        a=((bones[k]-center)/span*[.97,-.97,1]+.5)[:2]
        if max(a)<1.09 and min(a)>-.09:ports[k]=a.clip(0,1).round(4).tolist()
    for name,colors in variantColors.items():
        ms.use();ms.clear()
        for vao,vb,eb,m,d,b,scale,pbr in draws:
            d.use(0);b.use(1)
            key=m.get('extras',{}).get('palette_tint')
            color=pbr.get('baseColorFactor',[.19,.21,.24])[:3]
            if colors and key in (1,2,3):color=colors[key-1]
            program['scale'].value=scale
            program['decal'].value=int('decal' in m.get('name','').lower())
            color,spec,rough,detail=finish_for_part(src.stem,m.get('name',''),color,
                float(pbr.get('metallicFactor',.2)),float(pbr.get('roughnessFactor',.58)),name==src.stem,key)
            program['base'].value=color
            program['detail'].value=detail
            program['spec'].value=spec
            program['roughness'].value=rough
            vao.render()
        ctx.copy_framebuffer(flat,ms)
        out.use();out.clear()
        plane.use(0);depth.use(1)
        quad.render(mode=gl.TRIANGLES,vertices=3)
        pic=Image.frombytes('RGBA',(width,height),out.read(components=4),'raw','RGBA',0,-1)
        pic.save(dest/(name+'.webp'),quality=87,method=5)
        inventory[name]={'ratio':width/height,'ports':ports,'span':measured.round(4).tolist()}
    for vao,vb,eb,*rest in draws:vao.release();vb.release();eb.release()
    for tex in textures.values():tex.release()
    ms.release();flat.release();plane.release();depth.release();out.release()

inventory={}
links=json.loads((base.parent/'index.json').read_text())
colors={}
for line in (base.parent/'palette.log').open(encoding='utf8'):
    cls,_,record=line.partition('\t')
    name=cls.split('.')[-1].lower()
    if name not in links:continue
    try:
        palette=json.loads(record)['RootRecord']['root']
        colors[name]=tuple(tuple(round((palette['entry'+k]['tintColor'][c]/255)**2.2,6) for c in 'rgb') for k in 'ABC')
    except (KeyError,TypeError,ValueError):continue
keys=sys.argv[3:] or sorted(p.stem for p in base.glob('*.glb'))
for key in keys:
    try:
        mapped={colors.get(key):key}
        replacements={key:None}
        if len(sys.argv)==3:
            for name,parent in links.items():
                if parent!=key or name in keys or name not in colors:continue
                if colors[name] not in mapped:
                    mapped[colors[name]]=name
                    replacements[name]=colors[name]
        render(base/(key+'.glb'),replacements)
        for name,parent in links.items():
            if parent==key and name not in keys and name not in inventory:
                alias=mapped.get(colors.get(name),key)
                inventory[name]=dict(inventory[alias],alias=alias)
        print(key,inventory[key]['span'],len(replacements),flush=True)
    except Exception as e:
        print('ERROR',key,repr(e),flush=True)
(dest/'manifest.json').write_text(json.dumps(inventory),'utf8')
