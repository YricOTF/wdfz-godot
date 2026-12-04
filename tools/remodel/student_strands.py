"""Build the cast's haircuts from scalp-fitted Blender Bézier guide curves."""
from functools import lru_cache
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import shutil
import subprocess
import sys

import numpy as np


# Positive x is the subject's left. Measurements are metres above the eye centre.
DEGREES = np.array([0, 14, 29, 45, 59, 70, 79, 93, 108, 127, 148, 180])
HAIRLINE = {
    'lin': [.028, .027, .024, .020, .010, -.017, -.005, .009, -.008, -.040, -.051, -.053],
    'shen': [.034, .034, .029, .024, .013, -.014, -.002, .010, -.006, -.036, -.046, -.049],
    'qiao': [.058, .061, .058, .046, .032, -.005, .005, .014, -.006, -.035, -.052, -.055],
    'xu': [.062, .060, .043, -.007, -.071, -.089, -.091, -.093, -.092, -.087, -.078, -.071],
    'teacher': [.059,.060,.057,.050,.036,.014,.015,.017,.001,-.030,-.041,-.045],
}
STYLES={'teacher':'shen','class_boy':'lin','class_girl':'qiao'}
SEEDS={'lin':85,'shen':64,'qiao':193,'xu':254,'teacher':309,'class_boy':508,'class_girl':627}
GUIDE_COLLECTION='Hair | editable guide splines and section mesh'
# UV space is split into an opaque foundation, 12 distinct lock profiles and a narrow parting.
SHELL = .42
LOCK_END = .94
LOCKS = 12
XZ = [0, 2]
UP = np.array([0., 1., 0.])


def normalized(v):
    return v / max(np.linalg.norm(v), 1e-10)


def sphere(theta, phi):
    return np.array([np.sin(theta)*np.sin(phi), np.cos(phi), -np.cos(theta)*np.sin(phi)])


def smooth(t):
    t = np.clip(t, 0., 1.)
    return t*t*(3-2*t)


def build(role, origin, axes, radii, guide_path=None, head=None):
    with TemporaryDirectory(prefix='wdfz-hair-', dir=os.environ.get('WDFZ_SCULPT_TMP')) as temp:
        work = Path(temp)
        np.savez(work/'scalp.npz', origin=origin, axes=axes, radii=radii,**(head or {}))
        command = [os.environ.get('WDFZ_BLENDER') or shutil.which('blender'), '-b',
                   '--factory-startup', '-t', '1', '--python-exit-code', '2', '-P',
                   str(Path(__file__).resolve()), '--', role, str(work)]
        if guide_path is not None:
            command.append(str(guide_path))
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode:
            raise RuntimeError(result.stdout[-4000:])
        with np.load(work/'hair.npz') as data:
            return (data['points'],data['uv'],data['triangles'],
                    int(data['cap_faces']),int(data['tail_face_start']),int(data['opaque_face_count']))


class Scalp:
    def __init__(self, role, source):
        self.person=role
        self.role=STYLES.get(role,role)
        self.origin = source['origin']
        self.axes = source['axes']
        self.radii = source['radii']
        self.skin_tree=None
        if 'head_points' in source:
            from mathutils.bvhtree import BVHTree
            self.skin_tree=BVHTree.FromPolygons(source['head_points'].tolist(),
                                                source['head_faces'].tolist(),all_triangles=True)

    def edge(self, angle):
        if self.person in ('qiao','class_girl'):
            from student_tied_grooms import hairline
            return hairline(self.person,angle)
        angle = (angle + np.pi) % (2*np.pi) - np.pi
        degrees = np.degrees(abs(angle))
        j = min(np.searchsorted(DEGREES, degrees, side='right')-1, len(DEGREES)-2)
        u = smooth((degrees-DEGREES[j]) / (DEGREES[j+1]-DEGREES[j]))
        heights=HAIRLINE['teacher' if self.person=='teacher' else self.role]
        y = (1-u)*heights[j] + u*heights[j+1]
        front = max(0., np.cos(angle))
        if self.person=='teacher':
            y+=.011*front*np.exp(-((angle+.54)/.31)**2)-.012*front*np.exp(-((angle-.67)/.32)**2)
        elif self.person=='class_boy':
            y-=(.007+.006*np.cos(7.3*angle))*front
        elif self.role == 'lin':
            # A gap in the fringe on the subject's right, with the long wing crossing left.
            y += .0075*np.exp(-((angle+.34)/.22)**2) - (.003+.004*np.sin(angle*5.4+.3))*front
        elif self.role == 'shen':
            y += .0022*np.sin(6.7*angle-.4)*front
        elif self.role == 'xu':
            y += .026*np.exp(-((angle+.98)/.30)**2) - .035*np.exp(-((angle-.70)/.26)**2)
        return y

    def polar_radius(self, theta, phi):
        i = np.clip((phi-.013)/(2.52-.013)*35., 0., 34.99999)
        j = (theta+np.pi)/(2*np.pi)*80 % 80
        iy, ix = int(i), int(j)
        a, b = i-iy, j-ix
        h = self.radii[iy:iy+2, ix:ix+2]
        return (1-a)*((1-b)*h[0,0]+b*h[0,1]) + a*((1-b)*h[1,0]+b*h[1,1])

    def end_phi(self, theta, extra=0.):
        y = self.edge(theta)+extra
        phi = np.arccos(np.clip(y/self.axes[1], -.93, .95))
        if self.role == 'xu' and phi>1.52:
            return phi
        # Measure the actual fitted skull, which has a flatter forehead than an ellipsoid.
        for _ in range(2):
            radial = self.polar_radius(theta, phi)
            phi = np.arccos(np.clip(y/(self.axes[1]*radial), -.96, .96))
        return phi

    def sample(self, d, lift=0.):
        d = normalized(d)
        theta = np.arctan2(d[0], -d[2])
        phi = np.arccos(np.clip(d[1], -1., 1.))
        hang = self.role == 'xu' and phi>1.51
        surface_phi = min(phi, 1.51) if hang else phi
        normal = sphere(theta, surface_phi)
        radial = self.polar_radius(theta, surface_phi)
        # Hair has its own layered volume, concentrated above the parietal ridge.
        crown = np.clip(normal[1], 0., 1.)
        side = abs(normal[0])
        depth = {'lin': .0049+.012*crown**.8, 'shen': .0039+.010*crown,
                 'qiao': .0039+.0075*crown, 'xu': .007+.007*crown}[self.role]
        if self.role == 'lin':
            depth += .0019*np.sin(3.4*normal[0]+normal[2]*5.6+.3)*crown
            depth += (.0028*np.sin(11*normal[0]-4*normal[2]+.4)
                      +.0019*np.cos(8*normal[0]+13*normal[2]))*crown**2
        if self.role == 'qiao':
            depth += .0025*(.6+.4*normal[2])*crown
            if self.person=='class_girl':
                depth+=.0068*crown+.004*side+.0028*np.sin(12*normal[0]+6*normal[2])*crown
            height = self.axes[1]*normal[1]*radial
            depth = .00065+(depth-.00065)*smooth((height-self.edge(theta)+.0025)/.023)
        if self.role == 'xu':
            depth += .0045*side**2
        p = self.origin+normal*(self.axes*radial+depth+lift)
        if hang:
            t = np.clip((phi-1.51)/.90, 0., 1.)
            p[1] = self.origin[1]+self.axes[1]*np.cos(phi)
            p[XZ] = self.origin[XZ]+(p[XZ]-self.origin[XZ])*(1+.044*np.sin(np.pi*t)-.103*t*t)
        return p, normal

    def part(self, v):
        # The roots diverge from a curved short part, not a single pole at the top.
        phi = 1.00-1.67*v if self.role == 'qiao' else .97-1.53*v
        offset = -.023 if self.role=='qiao' else -.124
        dx = offset+.029*np.sin(np.pi*(v+.03))
        return normalized(np.array([dx, np.cos(phi), -np.sin(phi)]))

    def male(self, a, t, seed, extra=0.):
        lin = self.role == 'lin'
        if self.person=='teacher':
            root=normalized(np.array([-.45+.08*np.sin(seed),.91,-.08+.06*np.cos(seed)]))
        else:
            root=normalized(np.array([(-.24 if lin else -.065)+.16*np.sin(seed),
                                      .97,(.22 if lin else .28)+.13*np.cos(seed*.73)]))
        arc = np.sin(np.pi*t)
        side = .86 if self.person=='teacher' else .54 if lin else .19
        theta = a+side*np.cos(a*.82)*arc+.09*np.sin(seed*.83+t*2.7)*arc
        phi = self.end_phi(a, extra)
        end = sphere(theta, phi)
        d = normalized((1-t)*root+t*end)
        return self.sample(d)

    def bob(self, a, t, seed, extra=0.):
        side = 1. if a >= 0 else -1.
        root = self.part(np.clip((1-np.cos(a))*.47+.07*np.sin(seed), 0., 1.))
        root[0] += side*.027
        end = sphere(a+.10*side*np.sin(np.pi*t)+.034*np.sin(seed+t*3)*np.sin(np.pi*t),
                     self.end_phi(a,extra))
        return self.sample(normalized((1-t)*root+t*end))

    def wing(self, side, q, t, lift=0.):
        """A continuous half-scalp, from the curved midsagittal root to the hairline."""
        turn=-.49 if self.person=='teacher' else 0.
        theta = turn+side*np.pi*q
        front = self.end_phi(turn)
        rear = self.end_phi(turn+np.pi)
        signed_phi = front-(front+rear)*q
        split = -.27 if self.person=='teacher' else -.026 if self.role=='qiao' else -.124
        root=sphere(turn,signed_phi)
        root[0]+=(split+.045*np.sin(q*12.)+.035*np.sin(q*20.+.2))*np.sin(q*np.pi)
        root=normalized(root)
        # The roots on each side lift away from the narrow crease between them.
        end = sphere(theta,self.end_phi(theta))
        d=normalized((1-t)*root+t*end)
        comb = (q-.31*t)/(1-.31*t) if self.role=='qiao' else q-.060*np.sin(np.pi*t)
        lobes = .00065*np.sin(comb*177+np.sin(comb*38+t*5))+.00055*np.sin(comb*79-t*3)
        ridge=(.0014 if self.role=='qiao' else .0026)*np.sin(np.pi*min(1.,t/.34))**2
        return self.sample(d,lift+(ridge+lobes*np.sin(np.pi*t))*.85)


class HairMesh:
    def __init__(self, scalp):
        import bpy
        self.scalp = scalp
        self.role = scalp.role
        self.rng = np.random.default_rng(SEEDS[scalp.person])
        self.points, self.uv, self.tris = [], [], []
        self.guides = bpy.data.curves.new('Combing guides | '+self.role, 'CURVE')
        self.guides.dimensions = '3D'
        obj = bpy.data.objects.new('Bézier roots, sections and wisps', self.guides)
        bpy.context.scene.collection.objects.link(obj)

    def sheets(self, xyz, tex, orientation):
        xyz, tex = np.asarray(xyz), np.asarray(tex)
        rows, cols = xyz.shape[:2]
        offset = len(self.points)
        self.points.extend(xyz.reshape(-1,3))
        self.uv.extend(tex.reshape(-1,2))
        grid = np.arange(rows*cols).reshape(rows,cols)+offset
        a, b, c, d = grid[:-1,:-1], grid[:-1,1:], grid[1:,:-1], grid[1:,1:]
        tri = np.stack((np.stack((a,b,c),axis=-1),np.stack((b,d,c),axis=-1)),axis=2)
        cross = np.cross(xyz[:-1,1:]-xyz[:-1,:-1],xyz[1:,:-1]-xyz[:-1,:-1])
        if np.sum(cross*np.asarray(orientation)) < 0:
            tri = tri[..., [0,2,1]]
        self.tris.extend(tri.reshape(-1,3))

    def weld_foundation(self):
        # The centre line and nape are shared smooth vertices. Strands above remain independent.
        points=np.asarray(self.points)
        key=np.column_stack((np.rint(points*1e7),np.rint(np.asarray(self.uv)*1e6)))
        _,take,remap=np.unique(key,axis=0,return_index=True,return_inverse=True)
        self.points=points[take].tolist()
        self.uv=np.asarray(self.uv)[take].tolist()
        tris=remap[np.asarray(self.tris)]
        valid=(tris[:,0]!=tris[:,1])&(tris[:,1]!=tris[:,2])&(tris[:,2]!=tris[:,0])
        tris=tris[valid]
        _,group,counts=np.unique(np.sort(tris,axis=1),axis=0,return_inverse=True,return_counts=True)
        # A pair of opposite coincident triangles at a chart pole has no exterior.
        tris=tris[counts[group]==1]
        used,compact=np.unique(tris,return_inverse=True)
        self.points=np.asarray(self.points)[used].tolist()
        self.uv=np.asarray(self.uv)[used].tolist()
        self.tris=compact.reshape(-1,3).tolist()

    def cap(self):
        if self.role in ('qiao','xu') or self.scalp.person=='teacher':
            for side in (-1,1):
                xyz,uv,normal=[],[],[]
                for t in np.linspace(0.,1.,31):
                    ps,us,ns=[],[],[]
                    for q in np.linspace(0.,1.,77):
                        p,n=self.scalp.wing(side,q,t)
                        ps.append(p);ns.append(n);us.append((.003+(SHELL-.006)*q,.003+.994*t))
                    xyz.append(ps);uv.append(us);normal.append(ns)
                self.sheets(xyz,uv,np.asarray(normal)[:-1,:-1])
            self.weld_foundation()
            return
        positions,uv,normal = [],[],[]
        count=104
        for t in np.linspace(0.,1.,24):
            ps,us,ns=[],[],[]
            for j in range(count+1):
                a=j/count*2*np.pi-np.pi
                raised = .006 if self.role in ('lin','shen') else .0008
                phi = .001 + t*(self.scalp.end_phi(a, raised)-.001)
                d = sphere(a,phi)
                p,n = self.scalp.sample(d)
                ps.append(p); ns.append(n); us.append((.002+(SHELL-.004)*j/count,.002+.995*t))
            positions.append(ps); uv.append(us); normal.append(ns)
        self.sheets(positions,uv,np.asarray(normal)[:-1,:-1])

    def path(self, controls, steps):
        # AUTO handles belong to Blender splines. Sample their evaluated cubics for the game mesh.
        from mathutils import Vector
        from mathutils.geometry import interpolate_bezier
        guide = self.guides.splines.new('BEZIER')
        guide.bezier_points.add(len(controls)-1)
        for bp, p in zip(guide.bezier_points,controls):
            bp.co = Vector((p[0],-p[2],p[1]))
            bp.handle_left_type = bp.handle_right_type = 'AUTO'
        curve=[]
        for left,right in zip(guide.bezier_points, list(guide.bezier_points)[1:]):
            values = interpolate_bezier(left.co,left.handle_right,right.handle_left,right.co,steps+1)
            curve.extend(values[:-1])
        curve.append(guide.bezier_points[-1].co)
        pts=np.array(curve)
        return pts[:,[0,2,1]]*[1,1,-1]

    def ribbon(self, guides, normals, width, tile, *, camber=.18, thin=False, part=False, steps=2):
        centers=self.path(guides,steps)
        n0=np.asarray(normals)
        phase=np.linspace(0.,1.,len(centers))
        ctrl=np.linspace(0.,1.,len(n0))
        normals=np.array([np.interp(phase,ctrl,coord) for coord in n0.T]).T
        tangents=np.gradient(centers,axis=0)
        width_axis=np.cross(tangents,normals)
        width_axis/=np.maximum(np.linalg.norm(width_axis,axis=1,keepdims=True),1e-10)
        outward=np.cross(width_axis,tangents)
        outward/=np.maximum(np.linalg.norm(outward,axis=1,keepdims=True),1e-10)
        # Width is a half-width. A broad section is domed across the lock, with an off-centre ridge.
        scale=(.045+.955*np.sin(np.pi*np.minimum(phase,.50))**.80)*(1-.984*phase**2.0)
        if thin:
            scale=(.23+.77*np.sin(np.pi*phase))*(1-.72*phase**5)
        if part:
            scale=(.18+.82*np.sin(np.pi*phase)**.55)*(.85+.15*np.sin(phase*39))
        for bp,radius in zip(self.guides.splines[-1].bezier_points,np.interp(ctrl,phase,scale)):
            bp.radius=float(width*radius/.0005)
        across=np.array([-1.,0.,1.])
        mid=np.array([0.,1.,0.])
        xyz=centers[:,None,:]+scale[:,None,None]*width*(width_axis[:,None,:]*across[None,:,None]
                                            +outward[:,None,:]*mid[None,:,None]*camber)
        if thin and width<.0010:
            tile=8+tile%2
        if self.scalp.person=='teacher' and np.mean(abs(centers[:,0]))>.055 and np.mean(centers[:,1])-self.scalp.origin[1]<.072:
            tile=10+tile%2
        u0=.950 if part else SHELL+(LOCK_END-SHELL)*tile/LOCKS
        du=.045 if part else (LOCK_END-SHELL)/LOCKS
        tex=np.stack(np.broadcast_arrays(u0+du*(.049+.904*(across[None,:]+1)*.5),
                                         .018+.960*phase[:,None]),axis=-1)
        self.sheets(xyz,tex,outward[:-1,None,:])

    def section(self, a, start, end, width, height, jitter, thin=False, extra=0.):
        controls,ns=[],[]
        f=self.scalp.bob if self.role=='xu' else self.scalp.male
        tilt=self.rng.uniform(-.16,.16)
        wave=self.rng.uniform(0.,2*np.pi)
        if self.scalp.person=='teacher':
            extra=max(extra,-.0024)
            height*=.70
            width*=.84
        for u in np.linspace(0.,1.,7):
            t=start+(end-start)*u
            a1=a+tilt*np.sin(np.pi*u)+jitter*np.sin(np.pi*u)*np.sin(4.8*u+wave)
            p,n=f(a1,t,wave,extra)
            lift=.0011+height*np.sin(np.pi*u)**.77
            if self.role in ('lin','shen'):
                # Further lift only the crest of individual locks, with shadows beneath adjacent pieces.
                lift+=height*.30*np.sin(2*np.pi*u+wave)*np.sin(np.pi*u)
            p=p+n*lift
            if u>.65:
                p[1]-=max(0.,end-.83)*.022*smooth((u-.65)/.35)
            controls.append(p);ns.append(n)
        self.ribbon(controls,ns,width,int(self.rng.integers(LOCKS)),thin=thin,
                    camber=.12)

    def loose_cut(self):
        rng=self.rng
        bob=self.role=='xu'
        lin=self.role=='lin'
        # Full locks create coherent large highlights; intermediate layers break up their boundaries.
        for count,layer in ((62,0),(78,1),(80 if lin else 54,2)):
            for i in range(count):
                a=(i+rng.uniform(-.38,.38)+.5)/count*np.pi*2-np.pi
                if bob and abs(a)<.30:
                    continue
                if layer==0:
                    s=rng.uniform(.01,.18); e=rng.uniform(.74,1.)
                    w=rng.uniform(.0038,.008) if bob else rng.uniform(.0037,.007)
                    h=rng.uniform(.0013,.0032) if bob else rng.uniform(.0018,.0055 if lin else .0045)
                elif layer==1:
                    s=rng.uniform(.18,.64);e=rng.uniform(.79,1.)
                    w=rng.uniform(.0012,.0034);h=rng.uniform(.0013,.0048 if lin else .0036)
                else:
                    s=rng.uniform(.05,.71);e=min(.99,s+rng.uniform(.25,.51))
                    w=rng.uniform(.00030,.00084);h=rng.uniform(.003,.0105 if lin else .0072)
                delta=rng.uniform(-.012,.006) if not bob else rng.uniform(-.008,.005)
                self.section(a,s,e,w,h,.09 if lin else .054,layer==2,delta)
        # Independent fringes overlap the fuzzy foundation instead of ending on one horizontal rim.
        edge_count=30 if self.scalp.person=='teacher' else 27 if bob else 86
        for i in range(edge_count):
            if bob:
                a=rng.choice([-1,1])*rng.uniform(.45,.95)
            else:
                a=rng.uniform(-1.38,1.38)
            self.section(a,rng.uniform(.53,.78),1.,rng.uniform(.00055,.0020),
                         rng.uniform(.0007,.0029),.030,False,rng.uniform(-.011,.003))

    def part_seam(self):
        s=self.scalp
        d,n=[],[]
        # Root-shadowed sliver between the two divergent wings.
        for t in np.linspace(.045,.37,9):
            p,q=s.wing(1,t,0.,.00042)
            d.append(p);n.append(q)
        self.ribbon(d,n,.00060 if self.role=='xu' else .00050,0,part=True,camber=.02)

    def ponytail(self):
        s,rng=self.scalp,self.rng
        base,_=s.sample(normalized([0.,.17,.985]))
        knots=np.array([[0,0,.000],[.001,.006,.016],[.004,-.004,.032],[.006,-.036,.045],
                        [.006,-.090,.052],[.001,-.150,.052],[-.008,-.197,.045],[-.010,-.221,.039]])
        braided=s.person=='class_girl'
        if braided:
            knots[:,2]*=.70
            knots[:,0]+=.010*np.sin(np.arange(len(knots))*.80)
        centers=self.path(knots+base,4)
        phase=np.linspace(0.,1.,len(centers))
        radii=np.interp(phase,np.linspace(0.,1.,len(knots)),[.013,.014,.020,.023,.020,.017,.011,.0012])
        tangent=np.gradient(centers,axis=0)
        transverse=np.cross(np.broadcast_to([1.,0.,0.],tangent.shape),tangent)
        transverse/=np.linalg.norm(transverse,axis=1,keepdims=True)
        side=np.cross(tangent,transverse)
        side/=np.linalg.norm(side,axis=1,keepdims=True)
        def trace(angles):
            normal=np.cos(angles)[:,None]*side+np.sin(angles)[:,None]*transverse
            bunch=(1.+.24*np.cos(3*angles+phase*48.)) if braided else (1.+.105*np.sin(6*angles+phase*4.4)+.055*np.cos(10*angles-phase*2.))
            return centers+radii[:,None]*bunch[:,None]*normal,normal
        points,ns,tex=[],[],[]
        for j in range(37):
            q,n=trace(np.full(len(phase),j/36*2*np.pi))
            points.append(q);ns.append(n);tex.append(np.column_stack((np.full(len(phase),.004+(SHELL-.008)*j/36),.12+.85*phase)))
        self.sheets(np.transpose(points,(1,0,2)),np.transpose(tex,(1,0,2)),np.transpose(ns,(1,0,2))[:-1,:-1])
        for i in range(48):
            a=i*2*np.pi/48+rng.uniform(-.10,.10)
            spin=-13.0*phase if braided else .21*phase
            q,n=trace(a+.13*np.sin(phase*(4.+rng.random())+i)+spin)
            indices=np.linspace(7 if i%2 else 2,len(q)-1,8).astype(int)
            q=q[indices]+n[indices]*(.0011+.0013*np.sin(np.pi*phase[indices]))[:,None]
            q[-1]+=[rng.uniform(-.004,.004),rng.uniform(-.010,.006),rng.uniform(-.004,.004)]
            self.ribbon(q,n[indices],rng.uniform(.0012,.0041),int(rng.integers(LOCKS)),camber=.18)
        # The elastic is wrapped transverse to the tail at the nape; separate ridges catch its rim.
        angular=np.linspace(0.,2*np.pi,33)
        for span in (-.0034,0.,.0032):
            ps,uv,ns=[],[],[]
            for t in np.linspace(-1,1,5):
                rad=.0149+.0014*np.sqrt(max(0.,1-t*t))
                n=np.column_stack((np.cos(angular),np.sin(angular),np.zeros(len(angular))))
                ps.append(base+[.001,.004,.011+span+t*.0021]+n*rad)
                ns.append(n);uv.append(np.column_stack((np.full(len(angular),.945),np.linspace(.02,.97,len(angular)))))
            self.sheets(ps,uv,np.asarray(ns)[:-1,:-1])

    def soft_outline(self):
        rng,s=self.rng,self.scalp
        for i in range(68 if self.role=='qiao' else 45):
            a=rng.uniform(-np.pi,np.pi)
            cap_limit=s.end_phi(a)-.060
            if s.person=='qiao' and abs(a)<1.47:
                a=(1 if a>=0 else -1)*max(.20,abs(a))
                cap_limit*=.75
            start=rng.uniform(.31,min(1.15,cap_limit-.20))
            arc=rng.uniform(.20,.48)
            turn=rng.uniform(-.27,.30)
            height=rng.uniform(.0014,.0053) if self.role=='qiao' else rng.uniform(.0018,.0058)
            controls,ns=[],[]
            for t in np.linspace(0.,1.,6):
                angle=a+turn*t
                maximum=s.end_phi(angle)-.045
                if s.person=='qiao' and abs(angle)<1.47:
                    maximum*=.76
                d=sphere(angle,min(maximum,start+arc*t))
                p,n=s.sample(d, .0009+height*np.sin(np.pi*t))
                controls.append(p);ns.append(n)
            self.ribbon(controls,ns,rng.uniform(.00020,.00046),int(rng.integers(LOCKS)),thin=True)

    def crown_break(self):
        # Neighbouring filaments leave the head together in small, irregular cowlicks.
        # Their tips end at different heights instead of tracing an unbroken dome.
        s,rng=self.scalp,self.rng
        lin=self.role=='lin'
        count=23 if lin else 14
        for i in range(count):
            a=rng.uniform(-np.pi,np.pi)
            phi=rng.uniform(.095,.51)
            sweep=rng.uniform(-.30,.51)
            extension=rng.uniform(.17,.38)
            lift=rng.uniform(.0055,.013 if lin else .0085)
            for child in range(3):
                controls=[];ns=[]
                angle=a+rng.uniform(-.055,.055)
                shift=rng.uniform(-.028,.028)
                for u in np.linspace(0.,1.,7):
                    d=sphere(angle+(sweep+.12*child)*u,phi+extension*u+shift)
                    h=.0004+lift*(.87*np.sin(np.pi*u)+.27*u)
                    p,n=s.sample(d,h)
                    controls.append(p);ns.append(n)
                self.ribbon(controls,ns,rng.uniform(.00035,.00135),
                            int(rng.integers(LOCKS)),thin=child!=0,camber=.13)

    def forelock(self):
        s,rng=self.scalp,self.rng
        teacher=s.person=='teacher'
        ends=([-.92,-.71,-.48,-.15,.21,.42,.68,.93,1.16] if not teacher
              else [-1.2,-.90,-.66,.04,.41,.73,.96,1.2])
        for i,target in enumerate(ends):
            start=target*.42-.25
            depth=.0036+.003*np.sin(i*4.1)
            for j in range(5):
                controls=[];ns=[]
                end=target+rng.uniform(-.055,.060)
                for u in np.linspace(0.,1.,8):
                    a=start+(end-start)*smooth(u)
                    p,n=s.male(a,.30+.70*u,i*.64,-.0005 if teacher else -depth)
                    p+=n*((.0012+.00022*j)+(.0036+.0012*np.sin(i))*np.sin(np.pi*u))
                    p[1]-=(.001 if teacher else .0045)*u**3
                    controls.append(p);ns.append(n)
                self.ribbon(controls,ns,.0044 if j==0 else rng.uniform(.0006,.00165),
                            int(rng.integers(LOCKS)),camber=.13)

    def mature_cut(self):
        s,rng=self.scalp,self.rng
        for side in (-1,1):
            for i in range(102):
                q0=(i+.5)/102
                small=i%3==2
                start=rng.uniform(.0,.21) if i%2 else rng.uniform(.24,.51)
                end=rng.uniform(.81,.99)
                controls=[];ns=[]
                for u in np.linspace(0.,1.,8):
                    v=(1-u)*start+u*end
                    # The long bank sweeps across the forehead, the narrow bank is brushed back.
                    sweep=(.19 if side>0 else .080)*(1-q0)*np.sin(np.pi*v*.83)
                    q=q0+sweep
                    p,n=s.wing(side,q,v,.00035+.0025*np.sin(np.pi*u))
                    controls.append(p);ns.append(n)
                self.ribbon(controls,ns,rng.uniform(.0003,.00078) if small else rng.uniform(.0015,.0046),
                            int(rng.integers(LOCKS)),thin=small,camber=.13)
        self.part_seam()

    def generate(self):
        if self.scalp.person in ('qiao','class_girl'):
            from student_tied_grooms import cap,cushion,swept,root_band,fine_roots,wet_forehead
            cap(self)
            if self.scalp.person=='class_girl':
                cushion(self)
            self.cap_faces=len(self.tris)
            swept(self)
            self.soft_outline()
            self.tail_face_start=len(self.tris)
            self.ponytail()
            self.opaque_face_count=len(self.tris)
            if self.scalp.person=='qiao':
                root_band(self)
                fine_roots(self)
            else:
                wet_forehead(self)
            return np.asarray(self.points,dtype=np.float32),np.asarray(self.uv,dtype=np.float32),np.asarray(self.tris,dtype=np.int32)
        self.cap()
        self.cap_faces=len(self.tris)
        if self.scalp.person=='teacher':
            self.mature_cut()
        else:
            self.loose_cut()
            if self.role=='xu':
                self.part_seam()
            elif self.scalp.person!='teacher':
                self.crown_break()
            if self.role=='lin' or self.scalp.person=='teacher':
                self.forelock()
        self.soft_outline()
        self.tail_face_start=len(self.tris)
        return np.asarray(self.points,dtype=np.float32),np.asarray(self.uv,dtype=np.float32),np.asarray(self.tris,dtype=np.int32)


@lru_cache(maxsize=7)
def fiber_maps(role):
    from PIL import Image
    y,x=np.mgrid[0:384,0:1024]
    u,v=(x+.5)/1024,(y+.5)/384
    person=role
    role=STYLES.get(person,person)
    rng=np.random.default_rng(SEEDS[person]+31)
    # Each lock has an independent group of fine dark fibres, never a photographed hair card.
    tile=np.floor((u-SHELL)/(LOCK_END-SHELL)*LOCKS).astype(int)
    q=((u-SHELL)/(LOCK_END-SHELL)*LOCKS)%1
    lock=(u>=SHELL)&(u<LOCK_END)
    base=u/SHELL
    if role=='qiao':
        base=(base-.31*v)/(1.-.31*v)
    elif person=='teacher':
        base=(base-.15*v)/(1.-.15*v)
    elif role=='xu':
        base=base-.060*np.sin(np.pi*v)
    flow_shell=base+.0036*np.sin(v*8.1+u*30.)+.0016*np.sin(v*15.-u*18.)
    flow_lock=q+.029*np.sin(v*5.4+tile*48.1)+.015*np.sin(v*12.7+tile*7.8)
    phase=np.where(lock,flow_lock*9.7,flow_shell*177.)
    wave=(.53*np.sin(2*np.pi*phase)+.30*np.sin(2*np.pi*(phase*1.91+.18*v))
           +.17*np.sin(2*np.pi*(phase*.43+v*.16)))
    coarse=np.where(lock,.6*np.sin(q*11+tile*41+v*2)+.4*np.sin(q*6.9-tile*4.1),
                    .64*np.sin(flow_shell*151-v*1.2)+.36*np.cos(flow_shell*99+v*2.5))
    color=np.array({'lin':[28,26,26],'shen':[24,23,23],'qiao':[30,27,26],'xu':[35,28,25]}[role])
    tone=(7.7*wave+5.3*coarse+1.8*rng.normal(0,1,x.shape)
          +np.where(lock,1.8*np.sin(tile*14.2),0.)+1.9*np.sin(np.pi*v))
    if person=='teacher':
        temples=smooth((abs(np.sin(u/SHELL*np.pi))-.72)/.28)*smooth((v-.29)/.55)
        silver=np.where(lock,(tile>=10)*.91,temples)
        tone+=silver*(8.+22.*smooth((wave+.29)/.80))
    elif person.startswith('class_'):
        tone+=-5.+2.8*np.sin(2*np.pi*phase*.237+v*1.8)
    rgb=np.clip(color+tone[:,:,None],4,255)
    # At the perimeter the fibre groups end at slightly different depths across a lock.
    cap_tip=.974+.012*np.sin(flow_shell*123)+.009*np.cos(flow_shell*2711)+.006*wave
    strand_tip=.966+.017*wave+.025*np.sin(flow_lock*31.7+tile)+.028*np.cos(flow_lock*13.1)
    alpha=np.clip((np.where(lock,strand_tip,cap_tip)-v)*31.+.4,0,1)
    # Thin gaps open up between fibres as a section leaves the dense undercoat.
    gap=np.abs(np.sin(np.pi*(flow_lock*7.7+.12*np.sin(tile+v*3.))))
    separation=.04+.15*smooth((v-.22)/.68)
    split_ends=lock&(v>.22)&(tile!=8)&(tile!=9)
    alpha*=np.where(split_ends,np.clip((gap-separation)*15+.5,0,1),1.)
    cap_feather=np.clip((1.0-v)*9.0+.41*wave+.32*np.cos(flow_shell*781.)+.1,0,1)
    if person=='qiao':
        edge=.889+.111*smooth((u/SHELL*np.pi-1.47)/.78)
        cap_feather=np.clip((edge-v)*18.+.45+.29*wave+.30*coarse,0.,1.)
    if role=='xu' or person=='teacher':
        # The forehead is an endpoint of the sagittal part as well as a perimeter.
        # Short roots grow into bare skin along both parameters of this half-scalp chart.
        edge_distance=np.minimum(u/SHELL,1.-u/SHELL)
        cap_feather*=np.clip((edge_distance-.005)*34.+.42*wave+.35,0.,1.)
    alpha*=np.where(u<SHELL,cap_feather,1.)
    alpha*=np.where(lock,np.clip((.50-abs(q-.5))*26.,0,1),1.)
    rim=u>=LOCK_END
    rgb[rim]=[18,17,17]
    part=u>=.95
    part_brightness=(.74+.21*np.sin(v*np.pi)+.05*coarse)[part]
    rgb[part]=np.array([58,48,44])*part_brightness[:,None]
    alpha[rim]=1.
    rgba=np.dstack((rgb,255*alpha)).astype('uint8')
    # Tangent-space microrelief follows the strand length (V); roughness/anisotropy handles direct light.
    dx=(.092*np.cos(2*np.pi*phase)+.048*np.cos(2*np.pi*(phase*1.91+.18*v))+.037*coarse)
    dy=.020*np.sin(phase*2*np.pi-v*3.)
    dx[rim]*=.22;dy[rim]*=.22
    if person in ('qiao','class_girl'):
        from student_tied_grooms import painted_scalp
        scalp_color,sx,sy,_,_=painted_scalp(np.clip(u/SHELL,0.,1.)*np.pi,v,person=='class_girl')
        shell=u<SHELL
        rgba[shell,:3]=np.clip(scalp_color[shell],4.,255.).astype('uint8')
        dx[shell]=sx[shell]
        dy[shell]=sy[shell]
    normal=np.stack((dx,dy,np.sqrt(np.maximum(0.,1.-dx*dx-dy*dy))),axis=-1)
    return Image.fromarray(rgba),Image.fromarray(np.rint((normal*.5+.5)*255).astype('uint8'))


def hair_material(role, glb, material_index, embed):
    from math import pi
    material=glb.doc['materials'][material_index]
    material['pbrMetallicRoughness']['roughnessFactor']={'lin':.62,'shen':.64,'qiao':.59,'xu':.57,
                                                         'teacher':.60,'class_boy':.49,'class_girl':.50}[role]
    material['normalTexture']={'index':embed(glb,'Combed fibre relief',fiber_maps(role)[1],True),'scale':.76}
    material['alphaCutoff']=.40
    extensions=material.setdefault('extensions',{})
    extensions['KHR_materials_anisotropy']={'anisotropyStrength':.38,'anisotropyRotation':pi*.5}
    if role in ('qiao','class_girl'):
        from student_tied_grooms import direction_map
        direction=embed(glb,'Combed tangent direction',direction_map(role),True)
        extensions['KHR_materials_anisotropy']={'anisotropyStrength':.49,'anisotropyRotation':0.,
                                               'anisotropyTexture':{'index':direction}}
    extensions['KHR_materials_specular']={'specularFactor':.48}
    used=glb.doc.setdefault('extensionsUsed',[])
    if 'KHR_materials_anisotropy' not in used:
        used.append('KHR_materials_anisotropy')
    if 'KHR_materials_specular' not in used:
        used.append('KHR_materials_specular')


def keep_guides(groom, points, uv, triangles, path):
    import bpy
    collection=bpy.data.collections.new(GUIDE_COLLECTION)
    bpy.context.scene.collection.children.link(collection)
    guides=next(obj for obj in bpy.context.scene.objects if obj.type=='CURVE')
    guides.data.bevel_depth=.0005
    guides.data.bevel_resolution=1
    guides.data.resolution_u=4
    for parent in list(guides.users_collection):
        parent.objects.unlink(guides)
    collection.objects.link(guides)
    surface=bpy.data.meshes.new('Combed sections and root surface')
    surface.from_pydata((points[:,[0,2,1]]*[1.,-1.,1.]).tolist(),[],triangles.tolist())
    surface.update()
    surface.polygons.foreach_set('use_smooth',np.ones(len(surface.polygons),dtype=bool))
    native_uv=uv[triangles.ravel()].copy()
    native_uv[:,1]=1.-native_uv[:,1]
    surface.uv_layers.new(name='Combed fibres').uv.foreach_set('vector',native_uv.ravel())
    obj=bpy.data.objects.new(groom.scalp.person+' | editable groom surface',surface)
    collection.objects.link(obj)
    obj['scalp_triangle_count']=groom.cap_faces
    obj['ponytail_triangle_start']=groom.tail_face_start
    collection.hide_render=True
    collection.hide_viewport=True
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(path),compress=True)


def append_guides(path, root):
    import bpy
    if not Path(path).is_file():
        return
    with bpy.data.libraries.load(str(path),link=False) as (available,wanted):
        wanted.collections=[GUIDE_COLLECTION]
    root.children.link(wanted.collections[0])


if __name__=='__main__':
    import bpy
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    role,folder,*project=sys.argv[sys.argv.index('--')+1:]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    folder=Path(folder)
    with np.load(folder/'scalp.npz') as source:
        groom=HairMesh(Scalp(role,source))
    points,uv,triangles=groom.generate()
    np.savez(folder/'hair.npz',points=points,uv=uv,triangles=triangles,
             cap_faces=groom.cap_faces,tail_face_start=groom.tail_face_start,
             opaque_face_count=getattr(groom,'opaque_face_count',len(triangles)))
    if project:
        keep_guides(groom,points,uv,triangles,Path(project[0]))
