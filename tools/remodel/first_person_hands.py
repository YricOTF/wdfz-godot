"""Articulated left/right hands and sewn cuffs for approved sheets V01–V08.

The model is in wrist space (metres). Y follows the middle finger, Z the back
of the hand. Original HM08 finger topology and per-vertex joint bindings are
retained. All surface pigments, creases, cuff relief and watch parts are made
here. No reference photograph is sampled by the generator.
"""
from collections import defaultdict
from math import cos, pi, sin, tau
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation

from student_cast import GLB, ROOT, color
from student_model import StudentSources, embed_image

OUT = ROOT / 'assets/campus/hands/articulated'
CACHE = ROOT / 'build/student-art'
STUDENTS = {
    # hand length (wrist to middle fingertip), skin pigment, jacket, cuff
    'lin': ('male', 16, .179, 'bb947b', '303947', '252e3c'),
    'shen': ('male', 17, .186, 'c09a81', '495850', '44554c'),
    'qiao': ('female', 17, .173, 'b58a6e', '91424b', '78363c'),
    'xu': ('female', 16, .165, 'cfad97', 'dbd6ca', 'e4dfd3'),
}
POSES = {
    # proximal / intermediate / distal flexion, degrees; index through little.
    'open':    ((1, 3, 1), (1, 4, 1), (4, 6, 3), (8, 7, 4)),
    'spread':   ((-11,-13,-9),(-13,-15,-11),(-11,-16,-9),(-10,-14,-6)),
    'relax':   ((12, 18, 7), (14, 23, 9), (20, 28, 13), (25, 34, 15)),
    'reach':   ((21, 20, 9), (27, 28, 11), (36, 32, 15), (43, 40, 21)),
    'cylinder':((45, 53, 29), (48, 56, 34), (49, 58, 37), (48, 56, 36)),
    'shaft':   ((61, 74, 45), (65, 76, 47), (67, 76, 48), (64, 72, 49)),
    'steer':   ((45, 52, 39), (47, 64, 45), (48, 73, 44), (46, 65, 45)),
    'phone':   ((1, 2, 50), (1, 8, 55), (-8, -8, 40), (-12, -12, 10)),
    'pinch':   ((8, 43, 28), (39, 50, 32), (49, 59, 39), (57, 62, 43)),
    'box':     ((42, 48, 22), (43, 49, 27), (45, 56, 34), (46, 61, 36)),
    'press':   ((5, 4, 2), (50, 64, 34), (56, 75, 40), (58, 76, 43)),
    'page':    ((24, 20, 11), (30, 28, 14), (33, 32, 16), (41, 39, 22)),
}
# Thumb-end targets are in right-hand wrist space, at a 179 mm hand length.
THUMBS = {
    'open': None, 'spread':(-.095,.093,-.010), 'relax': (-.054,.084,-.031), 'reach': (-.046,.079,-.035),
    'cylinder': (-.041,.096,-.055), 'shaft': (-.017,.091,-.043),
    'steer': (-.033,.096,-.051), 'phone': (-.029,.092,-.039),
    'pinch': (-.032,.112,-.052), 'box': (-.046,.075,-.053),
    'press': (-.034,.069,-.033), 'page': (-.035,.105,-.027),
}

# Proximal, middle, distal flexion and knuckle abduction. The four differently
# sized palms wrap the same 29 mm wheel rim, with the thumb on its inside edge.
WHEEL_FLEX = {
    'lin': ((17.06,34.25,50.18,-6.99),(27.73,45.40,51.20,-3.84),(23.21,38.10,50.75,-6.76),(1.68,97.81,49.33,-3.99)),
    'shen':((18.50,34.39,50.15,-7.03),(31.82,44.54,50.77,-6.73),(24.03,38.57,51.0,-6.70),(-1.28,98.62,49.57,-2.06)),
    'qiao':((15.37,33.23,50.03,-7.0),(28.24,39.21,57.93,-3.79),(22.09,37.39,50.67,-6.77),(-6.09,95.61,55.17,-2.81)),
    'xu':  ((15.,33.,50.,-7.),(25.22,42.90,51.33,-4.57),(20.96,36.68,50.55,-6.78),(1.76,97.75,48.68,-5.38)),
}
WHEEL_THUMB = {
    'lin':(-.03260,.07866,-.06061), 'shen':(-.03237,.07952,-.05991),
    'qiao':(-.03143,.07950,-.06169), 'xu':(-.03218,.07825,-.06273),
}

def unit(vector):
    return vector / max(np.linalg.norm(vector), 1e-9)


def align(a, b):
    a, b = unit(a), unit(b)
    cross = np.cross(a, b)
    length = np.linalg.norm(cross)
    if length < 1e-9:
        return Rotation.identity()
    angle = np.arctan2(length, np.clip(a @ b, -1, 1))
    return Rotation.from_rotvec(cross * angle / length)


class Geometry:
    def __init__(self):
        self.vertices, self.uv, self.joints, self.weights, self.faces = [], [], [], [], []

    def vert(self, position, uv, joint, weight):
        self.vertices.append(position)
        self.uv.append(uv)
        self.joints.append(joint)
        self.weights.append(weight)
        return len(self.vertices) - 1

    def solid(self, position, uv=(0,0), joint=0):
        return self.vert(position, uv, [joint,0,0,0], [1.,0,0,0])

    def quad(self, a, b, c, d):
        self.faces.extend(((a,b,c),(a,c,d)))


def emit(glb, geo, material, mirror):
    """Mirror only geometry and winding. Joint index assignments stay anatomical."""
    points = np.asarray(geo.vertices) * [mirror,1.,1.]
    faces = np.asarray(geo.faces)
    if mirror < 0:
        faces = faces[:, ::-1].copy()
    cross = np.cross(points[faces[:,1]]-points[faces[:,0]], points[faces[:,2]]-points[faces[:,0]])
    normals = np.zeros_like(points)
    for i in faces.T:
        np.add.at(normals, i, cross)
    # Chart boundaries duplicate UVs, not anatomical surface normals.
    _, seam = np.unique(np.round(points,7),axis=0,return_inverse=True)
    continuous = np.zeros((seam.max()+1,3))
    np.add.at(continuous,seam,normals)
    normals=continuous[seam]
    normals /= np.maximum(np.linalg.norm(normals,axis=1)[:,None], 1e-12)
    attrs = {
        'POSITION':glb.array(points,'VEC3',bounds=True), 'NORMAL':glb.array(normals,'VEC3'),
        'TEXCOORD_0':glb.array(geo.uv,'VEC2'), 'JOINTS_0':glb.array(geo.joints,'VEC4','B'),
        'WEIGHTS_0':glb.array(geo.weights,'VEC4'),
    }
    glb.doc['meshes'][0]['primitives'].append(
        {'attributes':attrs,'material':material,'indices':glb.array(faces.ravel(),'SCALAR','H')})


def material(glb, name, shade, roughness, metal=0., texture=None):
    pbr = {'metallicFactor':metal,'roughnessFactor':roughness,'baseColorFactor':[*(color(shade) if texture is None else (1.,1.,1.)),1.]}
    if texture is not None:
        pbr['baseColorTexture'] = {'index':embed_image(glb,name,texture,False)}
    glb.doc['materials'].append({'name':name,'pbrMetallicRoughness':pbr})
    return len(glb.doc['materials']) - 1


def ellipse_band(geo, levels, segments, joint=0, radial=None):
    """Continuous oval rings. Y decreases down the arm; UV wraps around it."""
    rows = []
    for idx,(y,rx,rz) in enumerate(levels):
        row = []
        for i in range(segments+1):
            a = tau*i/segments
            k = radial(a,idx) if radial else 1.0
            row.append(geo.solid((rx*cos(a)*k,y,rz*sin(a)*k),(i/segments,idx/(len(levels)-1)),joint))
        rows.append(row)
    for top,bottom in zip(rows,rows[1:]):
        for i in range(segments):
            geo.quad(top[i],top[i+1],bottom[i+1],bottom[i])


def fabric_map(shade, role, cuff):
    n=192
    yy,xx=np.mgrid[:n,:n]
    rgb=np.asarray(tuple(bytes.fromhex(shade)),float)
    rng=np.random.default_rng(219)
    warp = np.sin(xx*tau/(4 if cuff else 3.)) * np.cos(yy*tau/4)
    rib = np.cos(xx*tau/(6 if cuff else 24))
    value = (warp*.042 + rib*(.10 if cuff else .018) + rng.normal(0,.017,(n,n)))
    img = (1+value[:,:,None])*rgb
    if not cuff and role in ('lin','shen'):
        d=np.minimum(abs(xx-n*.26),n-abs(xx-n*.26))/n
        opposite=np.minimum(abs(xx-n*.73),n-abs(xx-n*.73))/n
        d=np.minimum(d,opposite)
        stripe=d < (.014 if role=='lin' else .060)
        img[stripe]=np.array((184,185,176) if role=='lin' else (187,185,169))*(1+value[stripe,None])
        seam=abs(d-(.012 if role=='lin' else .065))<.004
        img[seam]*=.77
    # Rows of plain running stitches across the sleeve hem.
    stitch=(abs(yy-n*.08)<1.5)&((xx%9)<5)
    img[stitch]*=1.14
    return Image.fromarray(np.uint8(np.clip(img,0,255)))


UV_RANGE=(-.117,.108,-.275,.208)
def skin_map(shade, joints):
    """A dorsal and a palmar chart with metric, joint-relative folds."""
    n,m=384,640
    x0,x1,y0,y1=UV_RANGE
    yy,xx=np.mgrid[:m,:n]
    x=x0+(xx+.5)/n*(x1-x0)
    y=y1-(yy+.5)/m*(y1-y0)
    rng=np.random.default_rng(542)
    grains = rng.normal(0,.017,(m,n))
    from scipy.ndimage import gaussian_filter
    cloud=gaussian_filter(rng.normal(0,1,(m,n)),8)*.49
    grains+=cloud
    ridge=np.cos(x*4900 + .65*np.sin(y*640)+y*1200+2.1*np.sin(x*160))*np.sin(y*47+.6)**2
    grains+=.008*ridge
    large = .018*np.sin(x*42+y*31)+.013*np.sin(x*128-y*55)
    base=np.array(tuple(bytes.fromhex(shade)),float)
    maps=[]
    for dorsal in (True, False):
        tone=large+grains.copy()
        blush=np.zeros_like(x)
        def line(path, width, depth):
            nonlocal tone
            distance=np.full_like(x,1.)
            for a,b in zip(path,path[1:]):
                ax,ay=a; dx,dy=np.subtract(b,a)
                t=np.clip(((x-ax)*dx+(y-ay)*dy)/(dx*dx+dy*dy+1e-12),0,1)
                distance=np.minimum(distance,(x-ax-t*dx)**2+(y-ay-t*dy)**2)
            tone-=depth*np.exp(-distance/width**2)
        for f in range(2,6):
            for k in range(1,4):
                j=joints[f,k]
                w=.0065 if k==1 else .0045
                arc=[(j[0]+t*w,j[1]-.001+t*t*.0016) for t in np.linspace(-1,1,9)]
                line(arc,.00065,.115 if not dorsal else .085)
                line([(u,v+.0018) for u,v in arc],.00047,.046)
                blush+=.045*np.exp(-((x-j[0])/.008)**2-((y-j[1])/.007)**2)
        if not dorsal:
            line([(-.035,.080),(-.018,.072),(.003,.068),(.022,.067),(.036,.071)],.00067,.09)
            line([(-.033,.068),(-.017,.060),(-.005,.049),(-.006,.032),(-.016,.011)],.00063,.10)
            line([(-.020,.060),(-.009,.055),(.007,.050),(.035,.053)],.00052,.073)
            for h in (.003,-.001,-.006):
                line([(-.028,h),(-.016,h-.002),(.006,h+.002),(.025,h)],.0005,.075)
            for i in range(28):
                ox=rng.uniform(-.025,.027); oy=rng.uniform(.023,.085)
                length=rng.uniform(.0025,.010)
                line([(ox,oy),(ox+length*.39,oy+.0013),(ox+length,oy+.0020)],
                     rng.uniform(.00019,.00032),rng.uniform(.025,.063))
            blush+=.07*np.exp(-((x+.024)/.022)**2-((y-.039)/.024)**2)
        else:
            line([(-.014,-.11),(-.004,-.05),(.003,-.013),(.013,.013),(.013,.033),(.021,.059)],.0019,.025)
            line([(.013,.013),(.003,.029),(-.004,.054)],.0012,.025)
        rgb=base[None,None,:]*(1+tone[:,:,None])
        rgb+=blush[:,:,None]*np.array([17.,-39.,-51.])
        if not dorsal:
            warmth=np.exp(-(x/.029)**4-((y-.048)/.050)**4)
            rgb+=warmth[:,:,None]*np.array([3.,.5,-1.])
        maps.append(np.uint8(np.clip(rgb,0,255)))
    return Image.fromarray(np.concatenate(maps,axis=1))


def anatomy_detail(pigment, source, triangles):
    """Bake only this wrist's HM08 skin islands into the two metric charts."""
    from scipy.ndimage import distance_transform_edt
    base=np.asarray(pigment,dtype=float)
    photo=np.asarray(source.convert('RGB'),dtype=float)
    height,width=base.shape[:2]
    atlas=np.zeros_like(base)
    depth=np.full((height,width),-1e3)
    for island,uv,z in triangles:
        screen=island*[width-1,height-1]
        lo=np.maximum(np.floor(screen.min(axis=0)).astype(int),0)
        hi=np.minimum(np.ceil(screen.max(axis=0)).astype(int),[width-1,height-1])
        x0,y0=lo; x1,y1=hi
        if x1<x0 or y1<y0: continue
        a,b=screen[1:]-screen[0]
        det=a[0]*b[1]-a[1]*b[0]
        if abs(det)<1e-5: continue
        yy,xx=np.mgrid[y0:y1+1,x0:x1+1]
        xx=xx-screen[0,0]; yy=yy-screen[0,1]
        w1=(b[1]*xx-b[0]*yy)/det
        w2=(a[0]*yy-a[1]*xx)/det
        w0=1-w1-w2
        zbuf=depth[y0:y1+1,x0:x1+1]
        weight=np.stack([w0,w1,w2],axis=-1)
        dz=weight@z
        mask=(weight.min(axis=-1)>=-1e-5)&(dz>zbuf)
        if not mask.any(): continue
        at=(weight[mask]@uv)*[photo.shape[1]-1,photo.shape[0]-1]
        x,y=at.T
        ix,iy=x.astype(int),y.astype(int)
        fx,fy=(x-ix)[:,None],(y-iy)[:,None]
        sampled=(1-fy)*((1-fx)*photo[iy,ix]+fx*photo[iy,ix+1])+fy*((1-fx)*photo[iy+1,ix]+fx*photo[iy+1,ix+1])
        atlas[y0:y1+1,x0:x1+1][mask]=sampled
        zbuf[mask]=dz[mask]
    valid=depth>-1e3
    # Extend the islands into their mipmap gutter, including narrow finger edges.
    nearest=distance_transform_edt(~valid,return_distances=False,return_indices=True)
    median=np.median(atlas[valid],axis=0)
    detail=atlas[tuple(nearest)]/np.maximum(median,1.)
    return Image.fromarray(np.uint8(np.clip(base*(.16+.84*np.clip(detail,.60,1.39)),0,255)))


class Hand:
    def __init__(self,src,role):
        self.role=role
        sex,age,length,skin,_,_=STUDENTS[role]
        model=src.shapes[sex+'-child']+(src.shapes[sex+'-young']-src.shapes[sex+'-child'])*((age-10)/15)
        marker=lambda tag:src.base.joint('r-'+tag,model)
        wrist=marker('hand')
        middle=marker('finger-3-1')-wrist
        y=unit(middle)
        across=marker('finger-5-1')-marker('finger-2-1')
        x=unit(across-y*(y@across))
        axes=np.column_stack([x,y,np.cross(x,y)])
        scale=length/np.linalg.norm(marker('finger-3-4')-wrist)
        def canonical(v):
            return (v-wrist)@axes*scale
        self.joints={(f,i):canonical(marker(f'finger-{f}-{i}')) for f in range(1,6) for i in range(1,5)}
        self.bones={'Wrist':(None,np.zeros(3)),'Forearm':('Wrist',np.zeros(3)),
                    'UpperArm':('Forearm',np.array([0.,-.241*(length/.179),0.]))}
        for f in range(1,6):
            for i in range(1,4):
                self.bones[f'F{f}_{i}']=('Wrist' if i==1 else f'F{f}_{i-1}',self.joints[f,i])
        self.positions=canonical(model)
        elbow=canonical(marker('elbow'))
        # The root bone is the wrist; the forearm emerges along -Y so its
        # offscreen elbow can be aligned independently from the grasp.
        t=np.clip(self.positions[:,1]/elbow[1],0.,1.25)
        self.positions[:,0]-=t*elbow[0]
        self.positions[:,2]-=t*elbow[2]
        influences=defaultdict(lambda:defaultdict(float))
        names=list(self.bones)
        for name,values in src.weights.items():
            if not name.endswith('.R'): continue
            if name.startswith('finger'):
                f,i=name[6:-2].split('-')
                j=names.index(f'F{f}_{i}')
            elif name.startswith(('wrist','metacarpal')): j=0
            elif name.startswith('lowerarm'): j=1
            else: continue
            for v,w in values: influences[int(v)][j]+=float(w)
        self.geo=Geometry()
        lookup={}
        depth_limit=-.248 if role=='qiao' else -.066
        self.skin_points=[]
        atlas_triangles=[]
        for polygon in src.base.groups['body']:
            ids=[v for v,_ in polygon]
            if any(v not in influences for v in ids) or self.positions[ids,1].min()<depth_limit: continue
            p=self.positions[ids]
            dorsal=np.cross(p[1]-p[0],p[2]-p[0])[2]>=0
            corners=[]
            for v in ids:
                key=(v,bool(dorsal))
                if key not in lookup:
                    weights=sorted(influences[v].items(),key=lambda e:-e[1])[:4]
                    weight=sum(w for _,w in weights)
                    joints=[j for j,_ in weights]; blend=[w/weight for _,w in weights]
                    pos=self.positions[v]
                    x0,x1,y0,y1=UV_RANGE
                    uv=[(.5 if not dorsal else 0)+.5*(pos[0]-x0)/(x1-x0),(y1-pos[1])/(y1-y0)]
                    lookup[key]=self.geo.vert(pos,uv,joints+[0]*(4-len(joints)),blend+[0.]*(4-len(blend)))
                    self.skin_points.append(pos)
                corners.append(lookup[key])
            for i in range(1,len(corners)-1):
                tri=(corners[0],corners[i],corners[i+1])
                self.geo.faces.append(tri)
                atlas_triangles.append((np.asarray([self.geo.uv[k] for k in tri]),
                                        src.base.uv[[polygon[k][1] for k in (0,i,i+1)]],
                                        p[[0,i,i+1],2]*(1 if dorsal else -1)))
        self.skin_points=np.asarray(self.skin_points)
        pigment=skin_map(skin,self.joints)
        source=src.image(f'skins/young_asian_{sex}/young_lightskinned_{sex}_diffuse3.png',2048)
        self.skin_texture=anatomy_detail(pigment,source,atlas_triangles)

    def nail_mesh(self):
        geo=Geometry()
        for f in range(1,6):
            a,b=self.joints[f,3],self.joints[f,4]
            forward=unit(b-a)
            dorsal=np.array([-.55 if f==1 else 0.,0.,1.])
            dorsal=unit(dorsal-forward*(forward@dorsal))
            side=unit(np.cross(forward,dorsal))
            length=np.linalg.norm(b-a)
            middle=b-forward*.005
            query=self.skin_points-middle
            patch=(abs(query@forward)<.009)&(abs(query@side)<.006)
            if not np.any(patch): continue
            top=np.percentile(query[patch]@dorsal,85)
            center=middle+dorsal*(top+.00018)
            width=(.0058,.00445,.0047,.0042,.0037)[f-1]
            joint=list(self.bones).index(f'F{f}_3')
            core=geo.solid(center+dorsal*.00065,joint=joint)
            rim=[]
            for step in range(24):
                t=tau*step/24
                delta=side*(width*cos(t)) + forward*(min(.0063,length*.39)*sin(t))
                rim.append(geo.solid(center+delta-dorsal*(.0004+.0014*cos(t)**2),joint=joint))
            for i in range(len(rim)):
                geo.faces.append((core,rim[i],rim[(i+1)%len(rim)]))
        return geo

    def rotations(self,pose,mirror):
        result={}
        # Finger axes are derived separately, so the natural splay survives a grasp.
        for f, angles in enumerate(POSES[pose],2):
            forward=unit(self.joints[f,2]-self.joints[f,1])
            axis=unit(np.cross(forward,np.array([0,0,-1.])))
            abduction = 0.
            if pose=='steer':
                grip=WHEEL_FLEX[self.role][f-2]
                angles,abduction=grip[:3],grip[3]
            elif pose=='spread':
                abduction=(7,1,-4,-10)[f-2]
            for i,angle in enumerate(angles,1):
                rot=Rotation.from_rotvec(axis*np.deg2rad(angle))
                if i==1 and abduction:
                    rot=Rotation.from_euler('z',abduction,degrees=True)*rot
                result[f'F{f}_{i}']=rot
        t=WHEEL_THUMB[self.role] if pose=='steer' else THUMBS[pose]
        target=np.array(t) if t is not None else self.joints[1,4]+np.array([-.003,.008,.004])
        length=np.linalg.norm(self.joints[3,4])
        if t is not None:
            target=target*(length/.179)
        # Three-link thumb opposition. A lightly bent starting plane keeps
        # the thumb pad across the grip and the base of the thumb anatomical.
        rests=np.array([self.joints[1,k] for k in range(1,5)])
        chain=rests.copy()
        chain[1:,2]-=np.array([.003,.009,.016])
        lengths=np.linalg.norm(np.diff(rests,axis=0),axis=1)
        for _ in range(12):
            chain[-1]=target
            for i in range(2,-1,-1):
                chain[i]=chain[i+1]+unit(chain[i]-chain[i+1])*lengths[i]
            chain[0]=rests[0]
            for i in range(3):
                chain[i+1]=chain[i]+unit(chain[i+1]-chain[i])*lengths[i]
        parent=Rotation.identity()
        for i in range(3):
            world=align(rests[i+1]-rests[i],chain[i+1]-chain[i])
            result[f'F1_{i+1}']=parent.inv()*world
            parent=world
        return {name:(rotation.as_quat()*[1,mirror,mirror,1]).tolist() for name,rotation in result.items()}

    def save(self,role,mirror):
        side='R' if mirror==1 else 'L'
        glb=GLB(); g=glb.doc
        g['asset']['generator']='WDFZ V01 articulated student hands'
        g['materials']=[]; g['meshes']=[{'name':'ArticulatedHand','primitives':[]}]
        names=list(self.bones)
        g['nodes']=[{'name':role+'_'+side,'children':[1,len(names)+1]}]
        mirror3=np.array([mirror,1.,1.])
        binds=[]
        for name,(parent,pos) in self.bones.items():
            delta=(pos-self.bones[parent][1] if parent else pos)*mirror3
            node={'name':name,'translation':delta.tolist()}
            children=[names.index(n)+1 for n,(p,_) in self.bones.items() if p==name]
            if children: node['children']=children
            g['nodes'].append(node)
            matrix=np.eye(4);matrix[:3,3]=-pos*mirror3;binds.append(matrix.T.flatten())
        g['nodes'].append({'name':'StudentHand','mesh':0,'skin':0})
        g['skins']=[{'name':'FingerRig','skeleton':1,'joints':list(range(1,len(names)+1)),
                     'inverseBindMatrices':glb.array(binds,'MAT4')}]
        _,_,length,skin,fabric,cuff=STUDENTS[role]
        emit(glb,self.geo,material(glb,'Hand skin',skin,.57,texture=self.skin_texture),mirror)
        nail_color=np.rint(np.array(tuple(bytes.fromhex(skin)))*[1.075,.97,1.04]+7)
        nails=material(glb,'Natural nail',bytes(nail_color.astype('uint8')).hex(),.41)
        emit(glb,self.nail_mesh(),nails,mirror)
        self.sleeve(glb,role,mirror,length/.179,fabric,cuff)
        # Constant transforms inside short clips let AnimationPlayer blend to
        # any grip while retaining the same mesh, joints, paint and silhouettes.
        times=glb.array([0.,1.],'SCALAR',bounds=True)
        for pose in POSES:
            clip={'name':pose,'channels':[],'samplers':[]}
            for n,q in self.rotations(pose,mirror).items():
                sampler=len(clip['samplers'])
                clip['samplers'].append({'input':times,'output':glb.array([q,q],'VEC4'),'interpolation':'LINEAR'})
                clip['channels'].append({'sampler':sampler,'target':{'node':names.index(n)+1,'path':'rotation'}})
            g['animations'].append(clip)
        glb.save(OUT/(role+'_'+side+'.glb'))

    def sleeve(self,glb,role,mirror,s,fabric,cuff):
        if role=='qiao':
            y0=-.183
            levels=[(y0,.044,.041),(-.190,.047,.043),(-.214,.048,.045),(-.237,.052,.047),(-.275,.052,.047)]
        else:
            levels=[(-.038,.038,.029),(-.046,.043,.034),(-.057,.046,.037),(-.069,.044,.035),
                    (-.091,.048,.039),(-.105,.049,.041),(-.131,.048,.040),(-.16,.051,.044),
                    (-.184,.052,.044),(-.208,.050,.043),(-.242,.054,.047),(-.28,.054,.047)]
        levels.extend([(-.300,.054,.047),(-.340,.058,.050),(-.400,.060,.052),(-.475,.063,.056),
                       (-.55,.066,.061),(-.63,.071,.067)])
        shape=Geometry()
        ellipse_band(shape,[(y*s,x*s,z*s) for y,x,z in levels],48,1,
                     lambda a,i:1+.03*sin(a*6+i*.8)+.017*cos(a*9-i*.7))
        for i,v in enumerate(shape.vertices):
            upper=np.clip((-v[1]/s-.220)/.045,0.,1.)
            shape.joints[i]=[1,2,0,0]
            shape.weights[i]=[1-upper,upper,0,0]
        emit(glb,shape,material(glb,'School sleeve',fabric,.83,texture=fabric_map(fabric,role,False)),mirror)
        if role!='qiao':
            band=Geometry()
            levels=[(.005,.028,.020),(.003,.032,.023),(-.004,.034,.024),(-.029,.036,.026),(-.041,.038,.029)]
            ellipse_band(band,[(y*s,x*s,z*s) for y,x,z in levels],96,1,
                         lambda a,i:1+(.008 if role=='xu' else .018)*cos(48*a))
            emit(glb,band,material(glb,'Sewn cuff',cuff,.88,texture=fabric_map(cuff,role,True)),mirror)
        if role=='qiao' and mirror<0:
            band=Geometry()
            ellipse_band(band,[(-.011*s,.033*s,.023*s),(-.013*s,.035*s,.025*s),
                               (-.029*s,.0355*s,.0255*s),(-.031*s,.033*s,.024*s)],48,1)
            emit(glb,band,material(glb,'Watch silicone','2c3031',.72),mirror)
            self.watch_or_button(glb,mirror,(-.001,-.021,.025),.018,'Sports watch','272c2e')
            buckle=Geometry(); holes=Geometry()
            for i in range(6):
                a=-1.90+i*.17
                center=np.array([.0355*cos(a),-.021,.0258*sin(a)])
                tangent=np.array([-.0355*sin(a),0,.0258*cos(a)])
                tangent=unit(tangent)*.0015
                along=np.array([0,.00145,0])
                holes.quad(*[holes.solid(v,joint=1) for v in
                             (center-tangent-along,center-tangent+along,center+tangent+along,center+tangent-along)])
            for t0,t1 in [(-.035,-.032),(-.014,-.011)]:
                points=[]
                for y in (t0,t1):
                    points.append([buckle.solid((.036*cos(a),y,.026*sin(a)),joint=1) for a in np.linspace(-2.05,-1.18,12)])
                for j in range(11): buckle.quad(points[0][j+1],points[0][j],points[1][j],points[1][j+1])
            emit(glb,holes,material(glb,'Watch strap holes','111919',.83),mirror)
            emit(glb,buckle,material(glb,'Strap keepers','232a2a',.61),mirror)
        elif role=='xu':
            self.watch_or_button(glb,mirror,(.014,-.016,.023),.004,'Cuff button','dad5c6')

    def watch_or_button(self,glb,mirror,center,radius,name,shade):
        geo=Geometry()
        origin=np.array(center)
        faces=[]
        for z,k in [(0.,1.),(.002,1.),(.003,.88)]:
            ring=[geo.solid(origin+[radius*k*cos(tau*i/36),radius*k*sin(tau*i/36),z],joint=1) for i in range(36)]
            if faces:
                previous=faces[-1]
                for i in range(36): geo.quad(previous[i],previous[(i+1)%36],ring[(i+1)%36],ring[i])
            faces.append(ring)
        c=geo.solid(origin+[0,0,.003],joint=1)
        for i in range(36): geo.faces.append((c,faces[-1][i],faces[-1][(i+1)%36]))
        emit(glb,geo,material(glb,name,shade,.38),mirror)
        if name=='Sports watch':
            ticks=Geometry()
            for i in range(12):
                v=np.array([cos(tau*i/12),sin(tau*i/12),0.])
                w=np.array([-v[1],v[0],0.])*.00032
                p=origin+[0,0,.0032]
                lo,hi=p+v*radius*.68,p+v*radius*.81
                ticks.quad(*[ticks.solid(k,joint=1) for k in (lo-w,hi-w,hi+w,lo+w)])
            for v in (np.array([.006,.007,0.]),np.array([-.009,.001,0.])):
                p=origin+[0,0,.0033]
                w=unit(np.array([-v[1],v[0],0.]))*.00048
                ticks.quad(*[ticks.solid(k,joint=1) for k in (p-w,p+v-w,p+v+w,p+w)])
            emit(glb,ticks,material(glb,'Watch dial','b0b4a9',.49),mirror)


def surface_maps(role, albedo):
    from scipy.ndimage import gaussian_filter
    out=OUT/'skin_detail'
    out.mkdir(exist_ok=True)
    image=np.asarray(albedo.convert('RGB'),dtype=float)/255
    y,x=np.mgrid[:image.shape[0],:image.shape[1]]
    lum=image@np.array((.30,.59,.11))
    # A 1.5–5 mm band carries the knuckle folds and small palmar furrows.
    # Pigment changes spanning larger distances never become raised features.
    fine=gaussian_filter(lum,.5)-gaussian_filter(lum,6.)
    height=.00230*fine
    height+=.0000065*np.cos(x*1.59+.52*np.sin(y*.38)+y*.22)
    dy,dx=np.gradient(height)
    pitch_x=(UV_RANGE[1]-UV_RANGE[0])/(image.shape[1]*.5)
    pitch_y=(UV_RANGE[3]-UV_RANGE[2])/image.shape[0]
    normals=np.stack([-dx/pitch_x,dy/pitch_y,np.ones_like(dx)],axis=2)
    normals/=np.linalg.norm(normals,axis=2)[:,:,None]
    normal=Image.fromarray(np.uint8(np.rint((normals*.5+.5)*255)))
    normal.save(out/(role+'_normal.png'),optimize=True)
    palm=x>=image.shape[1]//2
    rough=np.clip(.60-.075*palm-.20*fine+.03*(gaussian_filter(lum,1.3)-.52),.43,.70)
    Image.fromarray(np.uint8(np.rint(rough*255))).save(out/(role+'_roughness.png'),optimize=True)


def main():
    OUT.mkdir(exist_ok=True,parents=True)
    base=CACHE/'hm08.obj'
    sources=StudentSources(base,CACHE,CACHE/'system-assets.zip')
    for role in STUDENTS:
        hand=Hand(sources,role)
        surface_maps(role,hand.skin_texture)
        for mirror in [-1,1]:
            hand.save(role,mirror)
        print(role,len(hand.geo.faces),'skin triangles')
    sources.pack.close()
    subprocess.run(['blender','-b','--factory-startup','--python-exit-code','1','-P',
                    str(Path(__file__).with_name('blender_hand_surface.py')),'--',
                    *(str(p) for p in sorted(OUT.glob('*.glb')))],check=True)

if __name__=='__main__':
    main()
