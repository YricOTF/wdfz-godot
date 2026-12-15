"""Restore volume at the temple and palm without new skinning, surfaces or LOD cost."""
import argparse
import shutil
from pathlib import Path

import numpy as np

from finish_mesh import Finish, bell, deform, ease, unit
from rotation_fit import budget_save

# Eye plane height, cheek depth, zygoma, jaw and temple corrections (mm).
# Intentionally preserve the expression, directional tears and head stretch.
HEADS = {
    'patroller': (46, -71, 2.7, 2.1, 2.4),
    'roam': (45, -69, 3.6, 2.5, 1.7),
    'corridor': (42, -65, 2.0, 2.3, 2.9),
    'teacher': (43, -67, 3.0, 1.9, 1.8),
    'sit': (36, -63, 2.2, 2.9, 2.1),
    'person': (36, -63, 2.2, 2.9, 2.1),
    'perimeter': (44, -68, 2.9, 3.2, 2.3),
    'x07': (36, -64, 2.1, 1.5, 2.9),
    'x07b': (36, -63, 2.4, 1.8, 2.4),
    'wide': (37, -61, 1.7, 2.2, 2.5),
    'mouthless': (37, -62, 1.9, 2.2, 1.6),
    'offset': (39, -62, 2.2, 2.4, 1.4),
}
PALMS = {'lin': (.86, .94), 'qiao': (.77, .72), 'shen': (.92, .87), 'xu': (.71, .76)}


def visage(points, spec):
    eyes, depth, cheek, jaw, temple = spec
    x, y, z = (points * 1000.).T
    r = abs(x)
    pad = bell(r, 58, 21) * bell(z,depth,29) * bell(y,eyes-36,23)
    corner = bell(r,54,23) * bell(z,depth+24,32) * bell(y,eyes-74,24)
    outer = bell(r,70,16) * bell(z,depth+27,35) * bell(y,eyes+4,31)
    # Shared field on all facial layers, including gum line and the split
    # skin. Fade to zero before the iris, jaw seam, collar and hair roots.
    hold = ease((r-25)/31) * (1-bell(y,eyes,15)*bell(r,34,18))
    result = points.copy()
    result[:,0] += np.sign(x)*hold*(pad*cheek+corner*jaw+outer*temple)*.001
    result[:,2] -= hold*(pad*cheek*.43+corner*jaw*.29)*.001
    return result


def palm(points, amount, right):
    x,y,z = (points*1000).T
    x = x if right else -x
    thumb = bell(x,-23,19)*bell(y,35,24)
    edge = bell(x,24,15)*bell(y,49,33)
    arch = bell(x,0,36)*bell(y,68,31)
    # Keep the distal phalanges, props, wrist, cuff and grip surface pinned.
    result = points.copy()
    pad = (.96*thumb+.68*edge+arch)*ease(y/20)*ease((109-y)/28)
    result[:,2] += amount*.001*pad*np.tanh((z+5)/14)
    return result


def weighted(part, strength):
    # Bias toward large planes, but only within a smooth fan. Never bridge a
    # hard edge, cross UV/normal splits or round a piece of flat stationery.
    p = part['POSITION'].astype(float)
    n = part['NORMAL'].astype(float)
    triangles = part['indices']
    a,b,c = p[triangles].transpose(1,0,2)
    area = np.cross(b-a,c-a)
    weight = np.linalg.norm(area,axis=1)
    face = unit(area)
    smooth = np.zeros_like(p)
    for k in range(3):
        idx = triangles[:,k]
        side = np.sum(n[idx]*face,axis=1)
        use = ease((side-.62)/.30)*np.sqrt(weight)
        np.add.at(smooth,idx,face*use[:,None])
    soft = unit(smooth)
    dot = (n*soft).sum(axis=1)
    active = (dot>.91)&(dot<.999995)
    if not active.any():
        return
    normal = unit(n[active] + strength*(soft[active]-n[active]))
    part['NORMAL'][active] = normal
    if 'TANGENT' in part:
        t = part['TANGENT'][active,:3]
        part['TANGENT'][active,:3] = unit(t-normal*(t*normal).sum(axis=1,keepdims=True))


def adjust(path, target):
    model = Finish(path)
    role = model.role
    figure = 'otherworld' in path.parts
    masks = {s['attributes']['POSITION']: mesh.get('name','') for mesh in model.doc['meshes'] for s in mesh['primitives']}
    for part, spec in zip(model.parts,model.specs,strict=True):
        name = masks[spec['attributes']['POSITION']]
        if figure:
            if role=='hand':
                def knuckle(p):
                    x,y,z = (p*1000).T
                    q = p.copy()
                    q[:,1] += .0017*bell(z,-29,40)*bell(x,-5,39)*ease((y-8)/21)
                    return q
                deform(part,knuckle)
            elif name in ('Visage','Enamel','Face','Hair','Mouth'):
                deform(part, lambda p: visage(p,HEADS[role]))
        elif role.rsplit('_',1)[0] in PALMS:
            actor,side = role.split('_')
            deform(part, lambda p: palm(p,PALMS[actor][int(side=='R')],side=='R'))
        else:
            # Hard-surface models share draw calls on low and high. Orthogonal
            # faces stay planar, while radiused rims and bevels lose fan dents.
            bias = .38 if 'sedan' in name or 'driver_rim' in name else .24
            weighted(part,bias)
    if any(not np.array_equal(old[k],new[k]) for old,new in
           zip(model.g.primitives(),model.parts,strict=True) for k in ('POSITION','NORMAL')):
        budget_save(model, target)
        if target.stat().st_size > path.stat().st_size:
            raise ValueError(f'Oversize {target}')
        print(path.name, 'refined')
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)
        print(path.name, 'no relevant curved surface')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=Path)
    parser.add_argument('output',type=Path)
    args = parser.parse_args()
    if args.source.resolve() == args.output.resolve():
        parser.error("use a separate, unmodified source tree")
    for directory in ['figures','hands','props','architecture','anomalies/falling','fx']:
        for file in sorted((args.source/'assets/campus'/directory).rglob('*.glb')):
            adjust(file, args.output/file.relative_to(args.source))
