"""Bake a compact lower-hull colour projection from StarBreaker colour GLBs.

Supply a folder containing <class>.glb and targets.json (holoview ID -> class).
Only the compressed material projection goes into the app. GLB +Y is up.
"""
from pathlib import Path
import argparse
import json
import re
import struct
import sys
import moderngl
import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[1] / "app/src/main/assets/ships/underside"


def surface(file):
    raw = file.read_bytes()
    size, = struct.unpack_from("<I", raw, 12)
    doc = json.loads(raw[20:20+size])
    points, faces, colors = [], [], []
    count = 0

    def read(i):
        a = doc["accessors"][i]
        view = doc["bufferViews"][a["bufferView"]]
        assert "byteStride" not in view
        dtype = {5121:"u1", 5123:"<u2", 5125:"<u4", 5126:"<f4"}[a["componentType"]]
        start = size + 28 + view.get("byteOffset",0) + a.get("byteOffset",0)
        cols = {"VEC3":3,"SCALAR":1}[a["type"]]
        return np.frombuffer(raw,dtype,count=a["count"]*cols,offset=start).reshape(-1,cols)

    def walk(i, matrix):
        nonlocal count
        node = doc["nodes"][i]
        name = node.get("name","").lower()
        if re.search("proxy|^lg_|^bone_lg_|damage|debris|landing_?gear(?!_door)|^dmg_",name):
            return
        if "matrix" in node:
            matrix = matrix @ np.asarray(node["matrix"],dtype="f4").reshape(4,4).T
        assert not set(node).intersection(("scale","translation","rotation"))
        for child in node.get("children", []):
            walk(child,matrix)
        if "mesh" not in node:
            return
        for part in doc["meshes"][node["mesh"]]["primitives"]:
            if "material" not in part or "indices" not in part:
                continue
            mat = doc["materials"][part["material"]]
            label = mat.get("name","").lower()
            if re.search("proxy|damage|_rtt_|invisible|hologram|decal|shield_fx|glass_inner",label):
                continue
            c = np.asarray(mat.get("pbrMetallicRoughness",{}).get("baseColorFactor",[.17,.17,.17])[:3])
            c = np.clip(c,0,1)**(1/2.2)
            if not np.isfinite(c).all():
                continue
            c = .10 + .77*c
            if "glass" in label:
                c = [.12,.18,.21]
            idx = read(part["indices"]).ravel()
            pos = read(part["attributes"]["POSITION"])
            if len(pos)==0 or len(idx)==0 or len(idx)%3 or idx.max()>=len(pos):
                continue
            used, dense = np.unique(idx,return_inverse=True)
            points.append(pos[used] @ matrix[:3,:3].T + matrix[:3,3])
            faces.append(dense.ravel().astype("u4")+count)
            colors.append(np.broadcast_to(c.astype("f4") if isinstance(c,np.ndarray) else np.array(c,"f4"),(len(used),3)))
            count += len(used)
            if count > 5500000:
                raise ValueError("Excessive mesh count")

    for n in doc["scenes"][doc.get("scene",0)]["nodes"]:
        walk(n,np.eye(4,dtype="f4"))
    ix = np.concatenate(faces)
    vertices = np.concatenate(points)
    visible = vertices[np.unique(ix)]
    size = np.ptp(visible,axis=0)
    assert np.isfinite(size).all() and min(size) > 0
    packed = np.column_stack(((vertices-visible.min(0))/size, np.concatenate(colors))).astype("f4")
    return packed,ix,size


def bake(folder,targets,out,angle="bottom"):
    out.mkdir(exist_ok=True,parents=True)
    ctx = moderngl.create_standalone_context()
    ctx.enable(moderngl.DEPTH_TEST)
    view={"bottom":"pos.z*2.-1.,1.-pos.x*2.,pos.y*1.98-.99",
          "top":"pos.z*2.-1.,1.-pos.x*2.,.99-pos.y*1.98",
          "side":"pos.z*2.-1.,1.-pos.y*2.,pos.x*1.98-.99"}[angle]
    prog=ctx.program(vertex_shader="""#version 330
in vec3 pos, rgb;
out vec3 color;
out vec3 p;
uniform vec3 span;
void main(){p=pos*span;color=rgb;gl_Position=vec4("""+view+""",1.);}
""",fragment_shader="""#version 330
in vec3 color,p;
out vec4 frag;
void main(){
    vec3 n=normalize(cross(dFdx(p),dFdy(p)));
    float edge=abs(n."""+("x" if angle=="side" else "y")+""");
    frag=vec4(color*(.60+.40*sqrt(edge)),1.);
}""")
    import gc
    for code,cls in targets.items():
        if str(code) in {"35", "174", "222", "244", "265", "301", "302", "305"}: continue  # Flight hulls own their underside colors.
        gc.collect()
        file=folder/f"{cls}.glb"
        if not cls or not file.is_file() or (out/f"{code}.webp").exists():
            continue
        log=file.with_suffix(".log")
        if log.exists():
            chosen=re.search(r"using shortest match: EntityClassDefinition\.(\w+)",log.read_text("utf8"))
            if chosen and chosen[1].lower()!=cls:
                print("skip mismatch",cls,chosen[1]);continue
        try:
            vertices,ix,span=surface(file)
            height=span[1 if angle=="side" else 0]
            w,h=[max(144,round(v*640/max(height,span[2]))) for v in (span[2],height)]
            fb=ctx.simple_framebuffer((w*2,h*2),components=4)
            vb=ctx.buffer(vertices.tobytes());ib=ctx.buffer(ix.tobytes())
            vao=ctx.vertex_array(prog,[(vb,"3f 3f","pos","rgb")],ib)
            try:
                prog["span"].value=tuple(span)
                fb.use();fb.clear(0,0,0,0,depth=1);vao.render()
                im=Image.frombytes("RGBA",fb.size,fb.read(components=4)).resize((w,h),Image.Resampling.LANCZOS)
            finally:
                vao.release();ib.release();vb.release();fb.release()
            mask=np.array(im)[:,:,3]>180
            if mask.mean()<.08 or np.array(im)[:,:,:3][mask].std()<5:
                print("skip coverage",cls);continue
            im.save(out/f"{code}.webp", quality=82,method=5)
            print(code,cls,span.round(2),round(mask.mean(),2),flush=True)
        except Exception as exc:
            print("skip",cls,str(exc)[:110], file=sys.stderr)
    ctx.release()


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("targets",type=Path)
    parser.add_argument("--out",type=Path,default=OUT)
    parser.add_argument("--angle",choices=["bottom","top","side"],default="bottom")
    args=parser.parse_args()
    bake(args.folder,json.loads(args.targets.read_bytes()),args.out,args.angle)
