"""Correct oblique volume on production GLBs, retaining rigs, animation, UVs and budgets."""
import argparse
import os
import subprocess
import tempfile
from pathlib import Path

import numpy as np

from finish_mesh import Finish, bell, deform, ease, unit
from glbio import Glb

HERE = Path(__file__).resolve().parent
# Individual bind-space axes. Dimensions in millimetres from the approved front
# and profile alignments, with separate eye, bridge, zygoma and ear centres.
#                 eyeY  noseX  noseZ   earZ   cheek  ear inset   jaw    nose
CAST = {
    'lin':        (1598,  -9,   -145,   -21,   4.4,     5.6,     3.1,   1.8),
    'shen':       (1588,  -5,   -138,   -14,   4.1,     4.5,     2.5,   1.7),
    'qiao':       (1587,  -1,   -124,    -4,   3.3,     2.0,     3.1,   3.2),
    'xu':         (1567,  -3,   -117,   -13,   2.8,     2.4,     3.3,   2.5),
    'class_boy':  (1573,   0,   -172,   -34,   2.9,     2.0,     2.7,   2.4),
    'class_girl': (1561,  -2,   -146,   -31,   3.2,     1.6,     2.4,   2.9),
    'teacher':    (1604,   1,   -135,   -12,   3.9,     3.0,     2.2,   1.3),
}


def head(role, points):
    h, ox, front, ear, cheek, inset, jaw, tip = CAST[role]
    p = points * 1000.
    x, y, z = p.T
    u, v, w = p.copy().T
    influence = ease((y-h+126)/44) * ease((h+95-y)/59)
    if role == 'lin':
        # Remove asymmetric shear between the temple and occiput. Ear and
        # fringe use the same deformation; don't slide the eyes under the lids.
        shear = -14*np.tanh((z+38)/54)*ease((y-1480)/75)*ease((1755-y)/83)
        u += shear * (.61+.39*ease((abs(x)-25)/40))
        u += 10*bell(x,-91,29)*bell(z,-86,35)*bell(y,1614,62)
        u -= 7*bell(x,83,36)*bell(z,32,60)*bell(y,1600,79)
        w += 5*bell(x,-78,30)*bell(z,-68,49)*influence
    a = abs(x-ox)
    sign = np.tanh((x-ox)/20)
    # Rebuild the lateral malar arc below the eyes, blending into the lower jaw.
    cheek_mask = bell(z,front+56,40)*bell(a,52,26)*bell(y,h-31,30)
    u += sign * (cheek*cheek_mask + jaw*bell(a,46,25)*bell(z,front+63,40)*bell(y,h-66,27))
    w -= cheek * .70 * cheek_mask
    w += 4.8*bell(a,55,17)*bell(y,h+2,39)*bell(z,front+28,16)
    # The outer rim remains distinct. Pull the base inward at the attachment,
    # retaining the bowl and separating the lower lobe from the jaw line.
    pinna = bell(z, ear, 25)*bell(y,h-9,32)*ease((abs(x)-54)/23)
    u -= np.sign(x) * inset * pinna
    w += 2.2*pinna
    v -= (2.3 if role in ('lin','qiao','shen') else 1.4)*pinna
    # Do not flatten the philtrum with the nose. A gradual ridge continuing
    # between the eyebrows reads better in a swept view than a pointed peak.
    w += tip*bell(x,ox,10)*bell(y,h-26,11)*bell(z,front,12)
    w -= .96*bell(x,ox,9)*bell(y,h-9,15)*bell(z,front+13,16)
    w -= .84*bell(a,10,6)*bell(y,h-29,7)*bell(z,front+10,10)
    if role in ('lin','shen','qiao','xu'):
        w -= (1.55 if role=='lin' else .94)*bell(x,ox,21)*bell(z,front+19,22)*bell(y,h-79,13)
        w += (1.85 if role=='qiao' else .85)*bell(x,ox,19)*bell(y,h-50,13)*bell(z,front+8,16)
        u -= 1.3*sign*bell(a,28,16)*bell(y,h-78,14)*bell(z,front+24,23)
    if role=='qiao':
        w -= 3.1*bell(x,2,39)*bell(z,-86,26)*bell(y,1590,20)
    if role=='xu':
        u += sign*2.1*bell(a,43,26)*bell(z,-72,27)*bell(y,1542,29)
    return np.column_stack([u,v,w]) / 1000.


def to_blender(actor, folder):
    role = actor.role
    reference = actor.by_name('Skin')['POSITION'].copy()
    for part in actor.parts:
        if part['POSITION'][:,1].max() > 1.42:
            deform(part, lambda p: head(role,p))
    p = actor.by_name('Skin')
    h, ox, front, ear, *_ = CAST[role]
    x,y,z = p['POSITION'].T*1000
    weight = ease((abs(x-ox)-28)/24)*ease((y-h+105)/38)*ease((h+50-y)/41)
    weight *= ease((ear-z-5)/30) * (1-bell(y,h,16)*bell(abs(x-ox),34,19))
    np.savez(folder/(role+'.input.npz'),xyz=p['POSITION'],faces=p['indices'],normal=p['NORMAL'],weight=weight,reference=reference)


def from_blender(actor, folder):
    data = np.load(folder/(actor.role+'.input.out.npz'))
    p = actor.by_name('Skin')
    p['POSITION'][:] = data['xyz']
    p['NORMAL'][:] = data['normal']
    if 'TANGENT' in p:
        n = p['NORMAL']
        t = p['TANGENT'][:,:3]
        t[:] = unit(t - n*np.sum(t*n,axis=1,keepdims=True))


def fine_hair(actor):
    """A subpixel strand crossing a cheek otherwise breaks into isolated black
    specks. Taper in the existing 128 x 64 hair ramp, including its mip chain."""
    from io import BytesIO

    from PIL import Image

    strength = {'lin': .54, 'qiao': .38, 'shen': .69}.get(actor.role)
    if strength is None:
        return
    slot = actor.source(actor.by_name('CombedLocks'))
    raw = actor.g.image_bytes(slot)
    atlas = np.array(Image.open(BytesIO(raw)))
    along = np.linspace(0., 1., len(atlas))
    fade = strength * (1. - .92 * ease((along - .38) / .49))
    atlas[:, :, 3] = np.rint(atlas[:, :, 3] * fade[:, None])
    data = BytesIO()
    Image.fromarray(atlas).save(data, 'PNG', optimize=True)
    if len(data.getvalue()) > len(raw):
        raise ValueError('Hair ramp too large: ' + actor.role)
    actor.changes[actor.doc['images'][slot]['bufferView']] = data.getvalue()


def bake_temples(actor):
    """Bake a cheek/temple material in *object space*. Multi-view ear projections
    must end at the pinna. Keep the original central features, hair and pores."""
    from io import BytesIO

    from PIL import Image
    from boy.raster import zbuffer

    # Diffuse samples on the cheeks just outside the mouth folds, in sRGB.
    tones = {'lin':(166,136,125), 'shen':(164,139,122), 'qiao':(170,132,113),
             'xu':(181,144,135), 'teacher':(157,128,114)}
    if actor.role not in tones:
        return
    role = actor.role
    h, ox, front, ear, *_ = CAST[role]
    skin = actor.by_name('Skin')
    slot = actor.source(skin)
    surface = np.array(Image.open(BytesIO(actor.g.image_bytes(slot))).convert('RGB'))
    height,width = surface.shape[:2]
    xyz = skin['POSITION']*1000
    triangles = skin['indices']
    triangles = triangles[np.max(xyz[triangles,1],axis=1)>h-150]
    _, ids, bary = zbuffer(skin['TEXCOORD_0']*[width,height],np.zeros(len(xyz)),triangles,(height,width))
    for row in range(0,height,128):
        band = slice(row,row+128)
        used = ids[band]>=0
        if not np.any(used):
            continue
        point = np.einsum('ij,ijk->ik',bary[band][used],xyz[triangles[ids[band][used]]])
        x,y,z = point.T
        side = np.abs(x)
        down = h-y
        depth = z-front
        hinge = ease((side-29)/24)*ease((depth-12)/31)
        hinge *= ease((down+11)/24)*ease((115-down)/27)*ease((ear+4-z)/27)
        # Let the natural dark hairline and the edge of the glasses survive.
        hinge *= 1-.95*bell(z,ear,23)*bell(down,12,28)
        if role == 'xu':
            hinge *= ease((79-side)/11)*ease((down-2)/15)
        if role == 'qiao':
            hinge *= ease((down-2)/23)
        if role == 'lin':
            hinge *= 1-.75*bell(depth,84,13)*bell(down,1,24)
        source = surface[band][used].astype(float)
        # Soft falloff at the hinge, more red over the malar pad, occlusion
        # under the chin. High frequencies are retained only from skin texels.
        value = (1.03-.19*ease((depth-28)/72)-.12*ease((down-49)/39)
                 -.12*bell(down,3,12) + .06*bell(down,26,18))
        base = value[:,None]*np.array(tones[role])
        base[:,0] += 4.*bell(down,32,22)
        residual = source-base
        strength = .75+.23*ease((np.abs(residual[:,1])-15)/37)
        shading = base + 7*np.tanh(residual/28.)
        surface[band][used] = np.clip(np.round(source+(strength*hinge)[:,None]*(shading-source)),0,255)
    # Extend only the new material into the UV gutters, including the split
    # islands around each ear. Otherwise mip samples can reveal the old jaw.
    from scipy.ndimage import distance_transform_edt
    pad, ref = distance_transform_edt(ids<0, return_indices=True)
    near = (ids<0)&(pad<7.5)
    r,c = ref[:,near]
    old = np.asarray(Image.open(BytesIO(actor.g.image_bytes(slot))).convert('RGB'))
    changed = np.any(surface[r,c] != old[r,c],axis=1)
    border = surface[near]
    border[changed] = surface[r[changed],c[changed]]
    surface[near] = border

    # Keep the original pixel dimensions and the maximum encoded payload per
    # material. Use an optimized progressive scan where it saves space.
    original = Image.open(BytesIO(actor.g.image_bytes(slot)))
    baked = Image.fromarray(surface)
    baked.format, baked.layer = original.format, original.layer
    baked.quantization = original.quantization
    original_size = len(actor.g.image_bytes(slot))
    for quality in ['keep', 97, 96, 95, 94, 93, 92, 91, 90, 89, 88]:
        buf = BytesIO()
        baked.save(buf, 'JPEG', quality=quality, optimize=True, progressive=True, subsampling='keep')
        if buf.tell() <= original_size:
            actor.changes[actor.doc['images'][slot]['bufferView']] = buf.getvalue()
            break
    else:
        raise ValueError(f'{actor.role} exceeds source material size')



def seated(source, target):
    """Transfer the two exact sit_loop bind edits through the original row
    palette, including the lightweight instanced pupils. No re-decimation."""
    from scipy.spatial import cKDTree
    from seated import skin_at_rest

    row = Finish(source/'classmates.glb')
    for p,name in zip(row.parts, ('class_boy', 'class_girl'), strict=True):
        actor = Glb(source/(name+'.glb'))
        rig = skin_at_rest(actor)
        before, after, normals = [], [], []
        for old,new in zip(actor.primitives(),Glb(target/(name+'.glb')).primitives(),strict=True):
            trans = np.einsum('ni,nijk->njk',old['WEIGHTS_0'],rig[old['JOINTS_0']])
            rot, shift = trans[:,:,:3], trans[:,:,3]
            before.append(np.einsum('nij,nj->ni',rot,old['POSITION'])+shift)
            # The simplified row has a different triangulation. Transfer the
            # continuous deformation before the dense mesh relaxation pass.
            xyz = head(name,old['POSITION'].astype(float)) if old['POSITION'][:,1].max()>1.42 else old['POSITION']
            after.append(np.einsum('nij,nj->ni',rot,xyz)+shift)
            normals.append(unit(np.einsum('nij,nj->ni',rot,new['NORMAL'])))
        dist, index = cKDTree(np.concatenate(before)).query(p['POSITION'])
        if dist.max() > .00002:
            raise ValueError(f'{name} row no longer matches the sit_loop: {dist.max()}')
        delta = (np.concatenate(after)-np.concatenate(before))[index]
        # The row's simplifier can retain very long thin triangles. Interpolate
        # the offset of the middle vertex along the long edge if a nonlinear
        # field would pull that vertex over it. Recheck its neighbours too.
        pos = p['POSITION'].astype(float)
        tri = p['indices']
        a,b,c = pos[tri].transpose(1,0,2)
        area = np.cross(b-a,c-a)
        signed = (area*area).sum(1)
        for _ in range(16):
            i,j,k = (pos+delta)[tri].transpose(1,0,2)
            new = np.cross(j-i,k-i)
            small = (signed>1e-24)&((new*area).sum(1)<signed*.3)
            if not small.any():
                break
            for corners in tri[small]:
                start = np.argmax(np.linalg.norm(pos[corners]-pos[np.roll(corners,-1)],axis=1))
                l,r,m = np.roll(corners,-start)
                edge = pos[r]-pos[l]
                mix = np.dot(pos[m]-pos[l],edge)/np.dot(edge,edge)
                delta[m] = delta[l] + mix*(delta[r]-delta[l])
        else:
            raise ValueError('Local inversion in '+name)
        move = np.linalg.norm(delta,axis=1)>1e-7
        p['POSITION'][move] += delta[move]
        p['NORMAL'][move] = np.concatenate(normals)[index[move]]
    budget_save(row,target/'classmates.glb')


def budget_save(actor, path):
    # Compact exactly representable f32 bounds. Do not change clip data.
    from relief import pack
    path.parent.mkdir(parents=True, exist_ok=True)
    actor.save(path)
    g = Glb(path)
    for m in g.doc['meshes']:
        for p in m['primitives']:
            a = g.doc['accessors'][p['attributes']['POSITION']]
            for flag in ('min','max'):
                if flag in a:
                    a[flag] = [float(str(np.float32(v))) for v in a[flag]]
    pack(g,path,{})


def actors(source, target):
    sub = Path('assets/characters/approved')
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        lib = work/'fit.so'
        subprocess.run(['cc','-O3','-fPIC','-shared',str(HERE/'boy/r05_fit.c'),'-lm','-o',str(lib)],check=True)
        os.environ['APPROVED_RASTER_LIB'] = str(lib)
        batch = [Finish(source/sub/(name+'.glb')) for name in CAST]
        for actor in batch:
            to_blender(actor, work)
        subprocess.run(['blender','-b','--factory-startup','--python-exit-code','1',
                        '--python',str(HERE/'round_faces.py'),'--',str(work)],check=True)
        for actor in batch:
            from_blender(actor,work)
            bake_temples(actor)
            fine_hair(actor)
            budget_save(actor,target/sub/(actor.role+'.glb'))


    seated(source/sub, target/sub)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=Path)
    parser.add_argument('output',type=Path)
    args = parser.parse_args()
    if args.source.resolve() == args.output.resolve():
        parser.error("use a separate, unmodified source tree")
    actors(args.source, args.output)
