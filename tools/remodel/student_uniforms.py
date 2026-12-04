"""Campus sports uniforms, painted in body space so panels meet across UV seams."""
from collections import Counter, defaultdict

import numpy as np
from PIL import Image, ImageOps
from student_gear import panel_box


# Albedos inferred under the neutral light of the approved turnarounds.
PALETTES = {'lin': ((38, 44, 62), (108, 119, 142), (167, 171, 171)),
            'shen': ((53, 65, 62), (160, 156, 144), (203, 198, 180)),
            'qiao': ((146, 58, 64), (138, 52, 60), (227, 207, 178)),
            'xu': ((83, 61, 54), (181, 175, 165), (65, 49, 48)),
            'class_boy': ((34, 40, 50), (134, 139, 145), (177, 178, 172)),
            'class_girl': ((37, 41, 52), (137, 143, 147), (182, 181, 176)),
            'teacher': ((58, 59, 66), (120, 137, 157), (75, 74, 78))}


def paint_uniform(role, garment, top, bottom, occlusion):
    size = occlusion.width
    xyz = np.zeros((size, size, 3), dtype=np.float32)
    panel = np.zeros((size, size), dtype=np.uint8)
    sleeves = np.zeros((size, size), dtype=np.float32) if role == 'xu' else None
    for region, polygons in ((1, top), (2, bottom)):
        for poly in polygons:
            for i in range(1, len(poly)-1):
                vs, vt = np.asarray([poly[0], poly[i], poly[i+1]]).T
                triangle = garment.uv[vt] * size
                a, b, c = triangle
                axes = np.column_stack((b-a, c-a))
                if abs(np.linalg.det(axes)) < .0001:
                    continue
                left, low = np.clip(np.floor(triangle.min(0)).astype(int), 0, size-1)
                right, high = np.clip(np.ceil(triangle.max(0)).astype(int), 0, size-1)
                yy, xx = np.mgrid[low:high+1, left:right+1]
                xy = np.stack((xx+.5-a[0], yy+.5-a[1]), axis=-1)
                u, v = (xy @ np.linalg.inv(axes).T).transpose(2, 0, 1)
                inside = (u >= 0) & (v >= 0) & (u+v <= 1)
                barycentric = np.stack((1-u-v, u, v), axis=-1)
                sample = barycentric @ garment.layout[vs]
                xyz[yy[inside], xx[inside]] = sample[inside]
                panel[yy[inside], xx[inside]] = region
                if sleeves is not None:
                    sleeves[yy[inside], xx[inside]] = (barycentric @ garment.sleeves[vs])[inside]
    x, y, z = xyz.transpose(2, 0, 1)
    width = np.abs(x)
    top, leg = panel == 1, panel == 2
    body, accent, trim = PALETTES[role]
    pixels = np.full(xyz.shape, body, dtype=float)
    leg_tones = {'lin': (41, 45, 60), 'qiao': (43, 48, 63), 'shen': (56, 58, 56), 'teacher': (52, 54, 59)}
    pixels[leg] = leg_tones.get(role, (40, 44, 52))
    if role.startswith('class') or role == 'lin':
        pixels[leg & (width > .106) & (np.abs(z-.015) < .0028)] = (125, 130, 133)
    face = top & (z < -.014)
    if role == 'xu':
        # Knit armhole bindings and a deep double-rib V over the ivory blouse.
        sleeve = sleeves > .42
        neck_edge = np.clip((y-1.314)*.69, 0, .081)
        v_neck = face & (width < neck_edge)
        pixels[top & sleeve | v_neck] = accent
        pixels[face & ~sleeve & (np.abs(width-neck_edge-.002) < .006) & (y > 1.306)] = trim
        pixels[top & (np.abs(sleeves-.42) < .035)] = trim
        knits = top & ~sleeve & ~v_neck
        band = knits & (y < 1.020)
        pixels[band] = np.array(body)-[6,6,5]
        # Each pair of diagonal yarns meets in a V at its centre.
        knit = np.mod((y*290 + (np.abs(np.mod(x*410, 2)-1))*.48), 1)
        pixels[knits] += (4.4*np.sin(knit[knits]*2*np.pi))[:, None]
    elif role == 'qiao':
        # Narrow cream raglan welts follow the upper arm from collar to underarm.
        shoulder = 1.469 - .615*width - .025*np.abs(z)
        pixels[top & (y > shoulder) & (width > .045)] = accent
        pixels[top & (np.abs(y-shoulder) < .0024) & (width > .048)] = trim
    elif role == 'teacher':
        opening = np.interp(y, [1.035, 1.18, 1.33, 1.44], [.019, .031, .058, .089])
        pixels[face & (width < opening)] = accent
        pixels[face & (width < .003)] = (121, 136, 156)
        for level in (1.08, 1.15, 1.222, 1.295, 1.365):
            pixels[face & ((x/.0028)**2+((y-level)/.0028)**2 < 1)] = (188, 194, 193)
        lapel = face & (width > opening) & (width < opening+.019) & (y > 1.18)
        pixels[lapel] = trim
    else:
        # The front yoke crosses the whole chest, and the back yoke rises at the nape.
        shoulder = 1.314 - .33*np.maximum(width-.096, 0) + .010*np.maximum(z,0)/.1
        pixels[top & (y > shoulder)] = accent
        pixels[top & (np.abs(y-shoulder) < .0026)] = trim
        pixels[top & (width > .203) & (np.abs(z+.002) < .0048)] = trim
        pixels[top & (width > .184) & (np.abs(y-.924) < .002)] = accent
        pixels[face & (width < .0046)] = (39, 43, 45)
        pixels[face & (width < .0011)] = (154, 151, 144)
        # The dark turn-down wings are cut in 3-D. The opening shows the Oxford
        # placket underneath, between two narrow zipper tapes that meet below it.
        half_open = np.clip((y-1.391)*.69, 0, .049)
        shirt = face & (width < half_open)
        pixels[shirt] = (143,144,147) if role == 'lin' else (150,148,140)
        fold = shirt & (np.abs(width-(y-1.397)*.38) < .0027) & (y > 1.405)
        pixels[fold] -= 16
        pixels[shirt & (np.abs(x+.0021) < .0013)] -= 19
        pixels[shirt & ((x/.0023)**2 + ((y-1.408)/.0024)**2 < 1)] = (115,117,115)
        tape = face & (y > 1.391) & (np.abs(width-half_open-.0025)<.0025)
        pixels[tape] = (57,62,73)
        if role.startswith('class'):
            # Tired seams, flecks of chalk and oxidised cuff fabric.
            wear = np.sin(61*x+29*y)*np.sin(47*y-53*z)+.5*np.cos(91*x+40*z)
            flecks = top & (width > .17) & (y < 1.04) & (wear > .49)
            pixels[flecks] += 11
    ao = np.asarray(ImageOps.grayscale(occlusion), dtype=float) / 255
    yy, xx = np.mgrid[:size, :size]
    weave = np.sin((xx+2*yy)*np.pi/3) * (1.5 if role == 'xu' else .85)
    grain = np.random.default_rng(93).normal(0, .85, ao.shape)
    pixels = np.clip(pixels * (.82+.18*ao[:, :, None]) + (weave + grain)[:, :, None], 0, 255).astype(np.uint8)
    # Fill UV gutters with the neighbouring dye so reduced mip levels keep the same coloured seam.
    filled = panel != 0
    for _ in range(5):
        new = filled.copy()
        for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
            adjacent = np.roll(filled, step, axis) & ~new
            pixels[adjacent] = np.roll(pixels, step, axis)[adjacent]
            new |= adjacent
        filled = new
    return Image.fromarray(pixels)


def school_collar(mesh, role, garment, top):
    # Follow the open neckline on the actual garment. Both rings inherit its skin weights.
    if role not in ('lin', 'shen', 'class_boy', 'class_girl'):
        return
    edges = Counter()
    for poly in top:
        ids = [i for i, _ in poly]
        for a, b in zip(ids, ids[1:] + ids[:1]):
            edges[tuple(sorted((a, b)))] += 1
    neighbours = defaultdict(list)
    for (a, b), count in edges.items():
        if count == 1:
            neighbours[a].append(b)
            neighbours[b].append(a)
    unseen = set(neighbours)
    loops = []
    while unseen:
        first = min(unseen)
        ring = [first]
        unseen.remove(first)
        while True:
            next_id = next((v for v in neighbours[ring[-1]] if v in unseen), None)
            if next_id is None:
                break
            ring.append(next_id)
            unseen.remove(next_id)
        if len(ring) > 5:
            loops.append(ring)
    ring = max(loops, key=lambda ids: np.mean(garment.world[ids, 1]))
    base = garment.world[ring]
    center = base.mean(0)
    front = base[base[:,2].argmin()]
    side_scale = (base[:,0].max()-base[:,0].min())/.140
    tint = {'lin':'505a70', 'shen':'4e5950'}.get(role, '4a5060')
    thread = 'afb0ae' if role == 'lin' else 'a6a797'
    triangles = np.array([[face[0][0], face[i][0], face[i+1][0]]
                          for face in top for i in range(1,len(face)-1)])
    surface = garment.world[triangles]
    a, b, c = surface.transpose(1,0,2)
    u, v = b-a, c-a
    det = u[:,0]*v[:,1]-u[:,1]*v[:,0]
    valid = np.abs(det)>1e-8
    denom = np.where(valid, det, 1.)

    def on_front(x, y, fallback):
        dx, dy = x-a[:,0], y-a[:,1]
        r = (dx*v[:,1]-dy*v[:,0])/denom
        t = (u[:,0]*dy-u[:,1]*dx)/denom
        cover = valid & (r>=0) & (t>=0) & (r+t<=1)
        if cover.any():
            return min(fallback,(a[:,2]+r*u[:,2]+t*v[:,2])[cover].min()-.0018)
        return fallback

    # A zip jacket ends in pointed wings that sit flat on the clavicles.
    # Each cross-section lists the inner neckline, its raised fold, and its
    # outside seam, in metres relative to the original front neckline vertex.
    sections = np.array([
        # inner x,y,z         roll x,y,z             outside x,y,z
        [.001,-.045,-.027,   .002,-.045,-.028,       .003,-.046,-.028],
        [.009,-.023,-.013,   .012,-.018,-.015,       .013,-.034,-.024],
        [.019,-.004,-.006,   .026, .010,-.001,       .026,-.023,-.016],
        [.030, .007, .003,   .047, .027, .010,       .048,-.015,-.012],
        [.042, .016, .011,   .061, .039, .023,       .079,-.012,-.008],
        [.053, .025, .019,   .071, .046, .033,       .107,-.016,-.002],
        [.060, .030, .029,   .075, .049, .042,       .105,-.008, .012],
        [.068, .035, .044,   .079, .051, .052,       .102, .004, .025],
        [.070, .040, .057,   .078, .052, .063,       .100, .010, .044],
        [.066, .042, .076,   .073, .052, .080,       .088, .019, .071],
        [.052, .042, .094,   .059, .052, .099,       .074, .026, .097],
        [.028, .042, .105,   .032, .052, .109,       .040, .028, .117],
        [.000, .042, .109,   .000, .052, .113,       .000, .028, .126],
    ]).reshape(-1,3,3)
    # Interpolate around the nape as a continuous strip, from one zip edge
    # to the other. The piping has its own radius and never dyes the cloth.
    ribbon=[]
    for sign, parts in ((-1,sections),(1,sections[-2::-1])):
        for section in parts:
            curve=section.copy()
            curve[:,0]=front[0]+sign*side_scale*curve[:,0]
            curve[:,1:]+=front[1:]
            inner,roll,edge=curve
            if edge[2] < center[2]-.021:
                edge[2]=on_front(edge[0],edge[1],edge[2])-.0007
            mid=.46*roll+.54*edge
            mid[1]+=.0017
            mid[2]-=.0010
            weight_i = ring[int(np.argmin(np.sum((base-inner)**2,axis=1)))]
            bind=[(mesh.names[j],w) for j,w in zip(garment.joints[weight_i],garment.blend[weight_i]) if w>0]
            ribbon.append(([mesh.vertex(p,tint,bind) for p in (inner,roll,mid,edge)],edge))
    for (left,_),(right,_) in zip(ribbon,ribbon[1:]):
        for i in range(3):
            for tri in ((left[i],right[i],left[i+1]),(right[i],right[i+1],left[i+1])):
                pts=np.array([mesh.vertices[j] for j in tri])
                out=pts.mean(0)-center
                out[1]=.030 if i else .004
                n=np.cross(pts[1]-pts[0],pts[2]-pts[0])
                mesh.tris.append(tri if np.dot(n,out)>0 else tri[::-1])
    mesh.tube([edge for _,edge in ribbon],.00135,thread,'Chest',6)
    # Both Oxford points turn over the neutral shirt and underneath the jacket.
    # They break up the bright flat opening without altering the neck geometry.
    for sign in (-1,1):
        seam=[]
        for x,y,gap in ((.004,.000,.001),(.024,.015,.003),(.040,.020,.001),
                        (.033,-.003,.004),(.014,-.021,.003)):
            x=front[0]+sign*x*side_scale
            y+=front[1]
            seam.append(np.array([x,y,on_front(x,y,front[2]+.013)-gap]))
        mesh.patch(seam,'a4a4a5','Chest')
        mesh.tube(seam[2:5],.0008,'888b91','Chest',5)
    # Slider and a pierced zipper pull meet at the junction of the two wings.
    y=front[1]-.052
    z=on_front(front[0],y,front[2]-.018)-.0025
    panel_box(mesh,(front[0],y,z),(.0068,.010,.0036),.0011,'696b70','Chest')
    drop=np.array([[.000,.000],[-.002,-.002],[-.002,-.011],[.002,-.011],[.002,-.002],[.000,.000]])
    pull=[np.array([front[0]+x,y+d,z-.0035]) for x,d in drop]
    mesh.tube(pull,.00062,'8e9191','Chest',5)
