"""Build the compact onboard top/side layers from the approved ShipGallery views.
Input contains <id>-<top|side>.image. Requires numpy, Pillow, OpenCV and ModernGL.
Align to the in-flight silhouette so that extended landing gear doesn't stretch the hull.
"""
import gzip,json,sys,struct
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
import cv2
import numpy as np
import moderngl as gl

root=Path(__file__).resolve().parents[1]
assets=root/'app/src/main/assets'
models=json.loads((assets/'data/ship_models.json').read_bytes())
gallery=json.loads((assets/'data/holoviews.json').read_bytes())['models']
src=Path(sys.argv[1])
dest=Path(sys.argv[2])
dest.mkdir(exist_ok=True,parents=True)
cv2.setNumThreads(1)
ctx=gl.create_standalone_context()
program=ctx.program(vertex_shader="""#version 330
in vec3 pos;
uniform int plane;
void main(){gl_Position=vec4(pos.z,pos[plane],0.,1.);}
""",fragment_shader="""#version 330
out float mask; void main(){mask=1.;}
""")
size=192
fb=ctx.simple_framebuffer((size,size),components=1)
fb.use()

def masks(code):
    entry=models.get(str(code))
    if not entry:return {}
    raw=gzip.decompress((root/'model_data'/entry['file']).read_bytes())
    n,=struct.unpack_from('<I',raw)
    packed=entry['file'].endswith('.pack')
    offset,stride,fmt=(8,10,'<i2') if packed else (4,20,'<f4')
    pts=np.ndarray((n,3),fmt,raw,offset,(stride,np.dtype(fmt).itemsize)).astype('f4')
    span=np.ptp(pts,axis=0)
    pts=(pts-pts.min(0))/span*2-1
    vb=ctx.buffer(pts)
    ib=ctx.buffer(raw[offset+n*stride:])
    obj=ctx.vertex_array(program,[(vb,'3f','pos')],ib)
    result={}
    for i,key in enumerate(['top','side']):
        program['plane']=i
        fb.clear()
        obj.render()
        mask=np.frombuffer(fb.read(components=1),'u1').reshape(size,size)[::-1].copy()
        result[key]=(mask,span[i]/span[2])
    obj.release();ib.release();vb.release()
    return result

def align(im, geom):
    if geom is None: return (0,0,1,1),0.,0.
    target,ratio=geom
    alpha=np.array(im.getchannel('A').resize((size,size),Image.Resampling.BILINEAR))
    source=cv2.threshold(alpha,95,255,cv2.THRESH_BINARY)[1]
    target=cv2.dilate(target,np.ones((2,2),'u1'))
    def quality(box):
        x,y,s,t=box
        mat=np.float32([[s,0,x*size],[0,t,y*size]])
        shifted=cv2.warpAffine(source,mat,(size,size),flags=cv2.WARP_INVERSE_MAP|cv2.INTER_NEAREST)
        return cv2.countNonZero(cv2.bitwise_and(shifted,target))/max(1,cv2.countNonZero(cv2.bitwise_or(shifted,target)))
    best=(0.,0.,1.,1.)
    start=score=quality(best)
    # Most images differ by a nose weapon or extended wheels. Keep the original
    # for mismatched concepts, non-flight states or a weak silhouette match.
    scale=float(ratio)*im.width/im.height
    if .54<scale<1.27 and start>.40:
        for length in np.arange(.91,1.032,.015):
            height=length*scale
            for x in (0.,(1-length)/2,1-length):
                for y in (0.,.014,.034,.060,(1-height)/2,1-height):
                    box=(x,y,length,height)
                    q=quality(box)
                    if q>score:score=q;best=box
        for step in [.016,.008,.004]:
            for i in [0,1,2,3,0,1]:
                for sign in [-1,1]:
                    box=list(best);box[i]+=sign*step
                    q=quality(box)
                    if q>score:score=q;best=tuple(box)
    return (best if score>max(.68,start+.019) else (0,0,1,1)),start,score

def bake(job):
    code,key,geo=job
    path=src/f'{code}-{key}.image'
    if not path.exists():return
    im=Image.open(path).convert('RGBA')
    (x,y,s,t),before,after=align(im,geo)
    width,height=im.size
    im=im.crop(tuple(round(v) for v in (x*width,y*height,(x+s)*width,(y+t)*height)))
    large=code in (7,8,9,10,140,141,223,217,315)
    limit=2048 if large else 768
    im.thumbnail((limit,limit),Image.Resampling.LANCZOS)
    file=dest/f'{code}-{key}.webp'
    im.save(file,quality=91 if large else 77,method=4)
    return (code,key,*[round(float(v),4) for v in (x,y,s,t,before,after)],file.stat().st_size)

if __name__=='__main__':
    ids=[m['id'] for m in gallery if m['id'] not in [35,162,163,164,174,222,244,265,301,302,305] and (len(sys.argv)==3 or str(m['id']) in sys.argv[3:])]
    with ThreadPoolExecutor(4) as pool:
        tasks=[]
        for code in sorted(ids):
            shapes=masks(code)
            tasks.extend(pool.submit(bake,(code,key,shapes.get(key))) for key in ('top','side'))
        crops={}
        for task in tasks:
            row=task.result()
            if not row: continue
            code,key,x,y,dx,dy,_,_,_=row
            if (x,y,dx,dy)!=(0,0,1,1):crops[f'{code}-{key}']=[x,y,dx,dy]
            print(*row,flush=True)
        if len(sys.argv)==3:
            (dest/'crop.json').write_text(json.dumps(crops,separators=(',',':')),'utf8')
