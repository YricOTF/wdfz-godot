"""Campus sports uniforms, painted in body space so panels meet across UV seams."""
from collections import Counter, defaultdict

import numpy as np
from PIL import Image, ImageOps


# Body, contrasting panel and piping. The class uniform, track kit and knit vest share the school badge.
PALETTES = {'lin': ((53, 81, 111), (191, 203, 204), (224, 225, 212)),
            'shen': ((68, 94, 83), (194, 202, 186), (222, 224, 206)),
            'qiao': ((158, 69, 69), (192, 108, 96), (233, 219, 191)),
            'xu': ((174, 128, 87), (220, 217, 206), (120, 89, 69))}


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
    pixels[leg] = (46, 56, 71) if role != 'shen' else (54, 62, 63)
    # Outer leg piping follows the trousers, including the bend of the knees.
    pixels[leg & (width > .107) & (np.abs(z-.015) < .004)] = accent
    if role == 'xu':
        # Cream blouse and sleeves under a V-neck knitted school vest.
        sleeve = sleeves > .54
        v_neck = (z < 0) & (np.abs(x) < np.clip((y-1.336)*.55, 0, .080))
        pixels[top & (sleeve | v_neck)] = accent
        pixels[top & (np.abs(width - (y-1.336)*.55) < .004) & (z < 0) & (y > 1.336)] = trim
        pixels[top & (np.abs(sleeves-.54) < .045)] = trim
    elif role == 'qiao':
        shoulder = 1.375 - .32*np.clip(width-.07, 0, .22)
        pixels[top & (y > shoulder) & (width > .09)] = accent
        pixels[top & (np.abs(y-shoulder) < .0035) & (width > .09)] = trim
    else:
        # Dropped raglan yoke, matching piping and two knitted stripes at the sleeve cuffs.
        shoulder = 1.339 - np.maximum(width-.044, 0)*.28
        pixels[top & (y > shoulder) & (width > .04)] = accent
        pixels[top & (np.abs(y-shoulder) < .004) & (width > .04)] = trim
        pixels[top & (width > .19) & (np.abs(z+.009) < .007)] = trim
        pixels[top & (width > .18) & ((np.abs(y-.930) < .002) | (np.abs(y-.939) < .0015))] = accent
        front = top & (z < -.013)
        pixels[front & (width < .005)] = (43, 52, 55)
        pixels[front & (width < .0016)] = (156, 157, 145)
    # Small sewn shield with a two-page book mark on the left breast of each uniform.
    bx, by = (x-.077)/.014, (y-1.299)/.017
    badge = top & (z < -.035) & (abs(bx) < 1) & (by < 1) & (by > -.99+.42*abs(bx))
    pixels[badge] = (219, 213, 182)
    pixels[badge & (abs(bx) < .84) & (by < .83) & (by > -.81+.43*abs(bx))] = (62, 81, 88)
    pixels[badge & (abs(bx) < .58) & (np.abs(by - .02 - .34*abs(bx)) < .13)] = (225, 216, 182)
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
    if role not in ('lin', 'shen'):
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
    colour = '3b5671' if role == 'lin' else '536c5e'
    rows = []
    for scale, lift, tint in ((1., -.001, colour), (.96, .016, colour), (.89, .036, colour),
                              (.86, .038, 'd5d7c7'), (.85, .033, '626d69')):
        row = []
        for v, p in zip(ring, base):
            q = center + scale*(p-center)
            q[1] = p[1] + lift
            binding = [(mesh.names[i], w) for i, w in zip(garment.joints[v], garment.blend[v]) if w > 0]
            row.append(mesh.vertex(q, tint, binding))
        rows.append(row)
    for lower, upper in zip(rows, rows[1:]):
        for j in range(len(ring)):
            k = (j+1) % len(ring)
            a, b, c = np.asarray([mesh.vertices[i] for i in (lower[j], upper[j], lower[k])])
            outside = (a-center)*[1, 0, 1]
            faces = [(lower[j], upper[j], lower[k]), (lower[k], upper[j], upper[k])]
            if np.dot(np.cross(b-a, c-a), outside) < 0:
                faces = [f[::-1] for f in faces]
            mesh.tris.extend(faces)
