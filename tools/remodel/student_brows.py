"""Measured brow volumes and continuous tapered follicles on the native skin UV."""
import numpy as np


# Millimetres from the pupil midpoint: lateral station, height, half-thickness.
BROWS={
    'lin':[(10.3,18.7,3.75),(24.1,18.9,3.5),(37.8,17.2,3.2),(47.8,14.0,2.35),(53.3,10.1,1.4)],
    'shen':[(14.3,16.6,4.3),(31.1,20.8,2.9),(44.3,21.9,2.8),(53.8,19.3,2.2),(59.7,13.8,1.4)],
    'qiao':[(14.4,13.0,3.6),(28.9,16.3,3.1),(40.7,17.7,2.8),(48.9,16.3,2.15),(53.4,13.8,1.45)],
    'xu':[(14.3,16.1,4.3),(29.0,18.6,2.7),(40.4,18.3,2.6),(49.1,15.4,2.),(54.9,10.2,1.4)],
    'class_boy':[(13.3,6.1,3.3),(28.3,9.6,2.4),(40.1,11.6,2.6),(48.8,11.3,2.2),(54.2,9.,1.8)],
    'class_girl':[(13.4,8.1,3.7),(28.3,12.2,2.6),(40.2,14.4,2.6),(49.1,13.3,2.2),(54.6,9.7,1.6)],
    'teacher':[(13.9,16.6,4.4),(29.7,19.8,2.9),(42.2,19.8,2.7),(51.4,16.3,2.),(57.5,10.2,1.2)]}


def brow_band(x,y,role):
    data=np.array(BROWS[role])*.001
    height,breadth=brow_shape(x,role)
    edge=np.clip((abs(x)-data[0,0]+.002)/.004,0,1)*np.clip((data[-1,0]-abs(x)+.002)/.006,0,1)
    outer=np.clip((abs(x)-data[0,0])/(data[-1,0]-data[0,0]),0,1)
    across=(y-height)/(breadth*1.06+.00024)
    # Converging follicle directions give the body of the brow a soft, continuous shadow.
    # Individual hairs interrupt its perimeter without separate depth-fighting cards.
    fibre=np.sin(6500*abs(x)-(2900+3400*outer)*y+1.4*np.sin(abs(x)*680+220*y))
    density=.91+.09*fibre
    return np.exp(-(across**2)*(.79+.11*fibre))*edge*density


def brow_shape(x, role):
    data=np.array(BROWS[role])*.001
    w=abs(x)
    y=np.interp(w,data[:,0],data[:,1])
    half=np.interp(w,data[:,0],data[:,2])
    if role=='lin':
        medial=np.exp(-((w-.022)/.019)**2)
        # His own right brow rises and pulls towards the glabella when worried.
        y+=np.where(x>0,.00265,-.00125)*medial
        y-=.0026*np.exp(-((w-.047)/.015)**2)
    elif role=='qiao':
        y+=.00065*np.sign(x)*np.exp(-((w-.033)/.021)**2)
        half*=.87
    elif role=='class_girl':
        y-=.0017*np.exp(-((w-.017)/.013)**2)
        y+=.0011*np.sign(x)*np.exp(-((w-.041)/.018)**2)
    elif role=='xu':
        y-=.0012*np.sign(x)*np.exp(-((w-.021)/.019)**2)
    return y,half


def paint_follicles(image, role, world, polygons, uv, eye):
    """Bake fine curved hairs directly where the editable brow ridge meets its UV triangles."""
    from PIL import Image, ImageDraw, ImageFilter
    corners=np.array([[f[0],f[i],f[i+1]] for f in polygons for i in range(1,len(f)-1)])
    xyz=world[corners[:,:,0]]
    front=(xyz[:,:,1].max(1)>eye[1]+.002)&(xyz[:,:,1].min(1)<eye[1]+.034)&(xyz[:,:,2].min(1)<eye[2]+.014)
    xyz=xyz[front]
    tex=uv[corners[front,:,1]]
    a,b,c=xyz.transpose(1,0,2)
    u,v=b-a,c-a
    det=u[:,0]*v[:,1]-u[:,1]*v[:,0]
    valid=abs(det)>1e-11
    det[~valid]=1.
    # Draw only this small atlas rectangle at double resolution, preserving subpixel hairs.
    selected=tex[xyz[:,:,2].mean(1)<eye[2]+.006].reshape(-1,2)
    start=np.maximum(0,np.floor(selected.min(0)*image.width-3).astype(int))
    end=np.minimum(image.width,np.ceil(selected.max(0)*image.width+3).astype(int))
    tile=Image.new('L',tuple((end-start)*2))
    draw=ImageDraw.Draw(tile)
    def at(x,y):
        dx=x-a[:,0]; dy=y-a[:,1]
        f=(dx*v[:,1]-dy*v[:,0])/det
        g=(u[:,0]*dy-u[:,1]*dx)/det
        hits=np.flatnonzero(valid&(f>=0)&(g>=0)&(f+g<=1))
        if not len(hits): return None
        i=hits[np.argmin((a[:,2]+f*u[:,2]+g*v[:,2])[hits])]
        st=tex[i,0]+f[i]*(tex[i,1]-tex[i,0])+g[i]*(tex[i,2]-tex[i,0])
        return tuple((st*image.width-start)*2)
    data=np.array(BROWS[role])*.001
    rng=np.random.default_rng(1143+list(BROWS).index(role))
    for sign in (-1,1):
        for _ in range(410):
            t=rng.uniform(0,1)
            x=data[0,0]+t*(data[-1,0]-data[0,0])
            height,half=brow_shape(sign*x,role)
            lane=np.clip(rng.normal(-.17,.57),-1.32,1.18)
            root=np.array([sign*x,eye[1]+height+lane*half])
            l=rng.uniform(.002,.0042)
            delta=np.array([sign*l*(.21+1.08*t),l*(1.11-1.18*t-.43*lane)])
            bend=np.array([sign*.00011,.00032])
            points=[at(*p) for p in (root,root+.52*delta+bend,root+delta)]
            if any(p is None for p in points): continue
            strength=int(rng.uniform(76,157)*(.86 if role=='qiao' else 1.)*min(1,.40+4*min(t,1-t)))
            draw.line(points[:2],fill=strength,width=2)
            draw.line(points[1:],fill=int(.74*strength),width=1)
    mask=tile.filter(ImageFilter.GaussianBlur(.42)).resize(tuple(end-start),Image.Resampling.LANCZOS)
    patch=image.crop((*start,*end))
    pigment=Image.new('RGB',patch.size,{'teacher':(49,45,44),'class_boy':(32,32,33)}.get(role,(34,31,31)))
    patch.paste(pigment,(0,0),mask)
    image.paste(patch,tuple(start))
