"""Bake the two R05 actors into textured, single-draw classroom seat meshes."""
from io import BytesIO

import numpy as np
from PIL import Image

from student_cast import posed_bones, student_pose
from student_model import image_material


def accessor(glb, key):
    item = glb.doc['accessors'][key]
    view = glb.doc['bufferViews'][item['bufferView']]
    dtype = {5121: 'u1', 5123: '<u2', 5126: '<f4'}[item['componentType']]
    width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[item['type']]
    return np.frombuffer(glb.binary, dtype, item['count']*width, view['byteOffset']).reshape(-1, width)


def atlas_cells(actor):
    # Leave one quadrant for extra textured layers, such as a separately authored scalp.
    cells = {
        'Skin': (0, 0, 512), 'male_casualsuit02': (512, 0, 512),
        'CombedHair': (0, 512, 512), 'high-poly': (512, 512, 256),
        'eyelashes01': (768, 512, 128), 'teeth_base': (768, 644, 120),
    }
    extra = []
    for m in actor.doc['materials']:
        name = m['name']
        if name.startswith('shoes'):
            cells[name] = (512, 768, 256)
        elif name not in cells and 'baseColorTexture' in m['pbrMetallicRoughness']:
            extra.append(name)
    side = max(1, int(np.ceil(np.sqrt(len(extra)))))
    width = 256 // side
    for i, name in enumerate(extra):
        cells[name] = (768 + i%side*width, 768 + i//side*width, width)
    return cells


def seated_locks(faces, pos, uv, translucent=False):
    from student_strands import SHELL
    # The Blender groom writes each disconnected sheet in root-to-tip order.
    # Preserve the trajectory and the two edges of visible locks at desk distance.
    high = np.maximum.accumulate(faces.max(axis=1))
    cuts = np.flatnonzero(faces[1:].min(axis=1) > high[:-1]) + 1
    output = []
    for group in np.split(faces, cuts):
        vertex = np.unique(group)
        if (not translucent and uv[vertex, 0].min() < SHELL) or len(vertex) % 3:
            output.append(group)
            continue
        rows = vertex.reshape(-1, 3)
        if len(rows) < 3 or np.ptp(uv[rows, 1], axis=1).max() > .001:
            output.append(group)
            continue
        width = np.linalg.norm(pos[rows[:,0]]-pos[rows[:,-1]], axis=1).max()
        front = pos[rows[:,1],2].min() < -.050
        minimum_width = .00055 if translucent else (.0034 if front else .0055)
        if width < minimum_width:
            continue
        center = pos[rows[:,1]]
        length = np.linalg.norm(np.diff(center, axis=0), axis=1).sum()
        stations = min(len(rows), max(4, int(np.ceil(length / .021)) + 1))
        station = np.linspace(0, len(rows)-1, stations).round().astype(int)
        left, right = rows[station, 0], rows[station, 2]
        strip = np.vstack((np.column_stack((left[:-1],left[1:],right[:-1])),
                           np.column_stack((right[:-1],left[1:],right[1:]))))
        a, b, c = pos[group[0]]
        u, v, w = pos[strip[0]]
        if np.dot(np.cross(b-a,c-a), np.cross(v-u,w-u)) < 0:
            strip = strip[:, ::-1]
        output.append(strip)
    return np.vstack(output) if output else faces[:0]


def cover_translucent_fibres(texture):
    # A seat has one cutout surface. Retain fractional strand coverage with a fixed
    # pattern in texture space, so it stays attached when the camera or head moves.
    alpha = np.asarray(texture.getchannel('A'), dtype=np.float32) / 255
    levels = np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]])
    y,x = np.indices(alpha.shape)
    covered = alpha > ((levels[y%4,x%4]+.5)/16)
    texture.putalpha(Image.fromarray(np.uint8(covered)*255))


def seated_mesh(out, actor, mesh, role, groom):
    # These are the same tailored skins, eye/hair cards, clothes and fraying as the standing
    # actor. The whole seated class shares two immutable meshes and evaluates no skeletons.
    posed = posed_bones(mesh.bones, *student_pose(mesh.bones, role, 'sit', .2))
    matrices = []
    for name, (_, rest) in mesh.bones.items():
        transform = posed[name].copy()
        transform[:3, 3] -= transform[:3, :3] @ rest
        matrices.append(transform)
    matrices = np.array(matrices)[:, :3]
    atlas = Image.new('RGBA', (1024, 1024), (255, 255, 255, 255))
    streams = {attr: [] for attr in ('POSITION', 'NORMAL', 'TEXCOORD_0', 'COLOR_0')}
    triangles = []
    cells = atlas_cells(actor)
    start = 0
    for primitive in actor.doc['meshes'][0]['primitives']:
        attributes = primitive['attributes']
        material = actor.doc['materials'][primitive['material']]
        name = material['name']
        base = material['pbrMetallicRoughness']
        translucent = material.get('alphaMode') == 'BLEND'
        # Textureless coloured geometry samples a dedicated white gutter pixel.
        x, y, w = cells.get(name, (1006, 710, 8))
        p = accessor(actor, attributes['POSITION'])
        affine = np.einsum('ni,nijk->njk', accessor(actor, attributes['WEIGHTS_0']),
                           matrices[accessor(actor, attributes['JOINTS_0'])])
        v = np.einsum('nij,nj->ni', affine[:, :, :3], p) + affine[:, :, 3]
        n = np.einsum('nij,nj->ni', affine[:, :, :3], accessor(actor, attributes['NORMAL']))
        uv = np.full((len(p), 2), .5)
        paint = np.ones((len(p), 4))
        if 'COLOR_0' in attributes:
            paint = accessor(actor, attributes['COLOR_0']).astype(float)/65535
        if 'baseColorTexture' in base:
            texture = actor.doc['textures'][base['baseColorTexture']['index']]
            source = actor.doc['images'][texture['source']]
            view = actor.doc['bufferViews'][source['bufferView']]
            lo = view['byteOffset']
            tex = Image.open(BytesIO(actor.binary[lo:lo+view['byteLength']])).convert('RGBA')
            tex = tex.resize((w-4, w-4), Image.Resampling.LANCZOS)
            if translucent:
                cover_translucent_fibres(tex)
            atlas.paste(tex, (x+2, y+2))
            uv = accessor(actor, attributes['TEXCOORD_0'])
        paint *= base.get('baseColorFactor', [1,1,1,1])
        faces = accessor(actor, primitive['indices']).reshape(-1,3)
        if name == 'CombedHair' or translucent:
            faces = seated_locks(faces, p, uv, translucent)
            if not len(faces):
                continue
        if name in ('high-poly','teeth_base'):
            # The eyelids and mouth obscure the rear hemisphere, molars and gum roots.
            depth=p[faces,2].mean(1)
            faces=faces[depth < np.percentile(p[:,2], 47 if name=='high-poly' else 26)]
        active, inverse = np.unique(faces, return_inverse=True)
        faces = inverse.reshape(-1, 3)
        v, p, n, uv, paint = (stream[active] for stream in (v, p, n, uv, paint))
        step = np.full(len(v), .039)
        uv_cells = np.full(len(v), 3)
        if name == 'Skin':
            step[:] = .021
            local = p - groom.origin
            face = (local[:,1] > -.13) & (local[:,1] < .052) & (local[:,2] < .022)
            detail = face & ((np.abs(local[:,1]) < .019) | (np.abs(p[:,0]) < .037))
            step[face], step[detail] = .009, .0055
            uv_cells[face] = 8
        elif name in ('high-poly','eyelashes01','teeth_base','OralLining'):
            step[:] = .0038
        elif name == 'CombedHair':
            from student_strands import SHELL
            strip = uv[:,0] >= SHELL
            step[:], step[strip] = .016, .0015
            uv_cells[:], uv_cells[strip] = 5, 128
        elif translucent:
            step[:] = .0014
            uv_cells[:] = 128
        elif name == 'CampusCloth':
            step[:] = .0065
        elif name.startswith('shoes'):
            step[:] = .025
        # Keep disconnected UV islands and the edges of hair cards separate when welding.
        key = np.column_stack((np.rint(v/step[:,None]), np.round(uv*uv_cells[:,None]), uv_cells))
        _, index = np.unique(key.astype(np.int32), axis=0, return_inverse=True)
        counts = np.bincount(index)
        def mean(data):
            result = np.zeros((len(counts), data.shape[1]))
            np.add.at(result, index, data)
            return result/counts[:, None]
        normal = mean(n)
        normal /= np.maximum(1e-8, np.linalg.norm(normal, axis=1, keepdims=True))
        streams['POSITION'].append(mean(v))
        streams['NORMAL'].append(normal)
        streams['TEXCOORD_0'].append(([x+2, y+2] + mean(np.clip(uv,0,1))*(w-4))/1024)
        streams['COLOR_0'].append(np.rint(65535*mean(paint)))
        faces = index[faces]
        keep = (faces[:,0] != faces[:,1]) & (faces[:,0] != faces[:,2]) & (faces[:,1] != faces[:,2])
        triangles.append(faces[keep]+start)
        start += len(counts)
    if start >= 65536:
        raise ValueError(f'Seated {role} exceeds uint16 index capacity')
    name = 'SeatedBoy' if role.endswith('boy') else 'SeatedGirl'
    material = image_material(out, name+'Twill', atlas, .86, cutoff=.31)
    attrs = {k: out.array(np.vstack(values), 'VEC2' if k == 'TEXCOORD_0' else 'VEC4' if k == 'COLOR_0' else 'VEC3',
                          'H' if k == 'COLOR_0' else 'f', bounds=k=='POSITION', normalized=k=='COLOR_0')
             for k,values in streams.items()}
    index = len(out.doc['meshes'])
    out.doc['nodes'].append({'name': name, 'mesh': index})
    if index:
        out.doc['scenes'][0]['nodes'].append(index)
    out.doc['meshes'].append({'name': name, 'primitives': [{'attributes': attrs, 'material': material,
                              'indices': out.array(np.concatenate(triangles).ravel(), 'SCALAR','H')}]})
