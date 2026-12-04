"""Fit full-body MakeHuman students and their clothing to the campus animation rig."""
from dataclasses import dataclass
import hashlib
import json
from io import BytesIO
from pathlib import Path
from tempfile import NamedTemporaryFile
from shutil import copyfileobj
import urllib.request
from zipfile import ZipFile

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

from student_gear import add_gear
from student_complexion import complexion
from student_groom import Groom, frayed_cuffs
from student_portrait import fit_portrait
from student_blender import sculpt
from student_eyes import eye_apertures, iris_material, opaque_eyes
from student_rig import SKIRT_WAIST, fit_skirt, fit_student_rig, pattern_coordinates, shape_build
from student_uniforms import paint_uniform, school_collar


PACK_URL = 'https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip'
PACK_HASH = 'b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107'
TARGET_URL = ('https://raw.githubusercontent.com/makehumancommunity/makehuman/'
              'a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data/targets/macrodetails/')
TARGET_HASH = {
    'male-child': 'c1b56e9cc549cd7c463f407557d7adceaa217b528c600d34c19df98bc3d6472e',
    'male-old': '36dc5a3a135ded33885e814806b0e3668ca5bf44bddcebdee48ae75ae68bc3d3',
    'male-young': 'ed2e8c191cb6b87b4a2d97c80486acb2604fa549316c7aa2a738a5d5a14334dc',
    'female-child': 'a4fffea45a475a24a0a7332dac28a07dfd60a9af9eb50b61ed5abd1178197f75',
    'female-young': '095fe79694fa19e1fe98d93009ec116199bd524e081c640351a10eccf2cca1eb',
}


@dataclass(frozen=True)
class Features:
    shape: str
    age: float
    complexion: tuple
    jaw: float
    cheek: float
    bridge: float
    face_height: float


FEATURES = {
    'class_boy': Features('male', 16.5, (.75, .70, .70), .012, .050, .023, .986),
    'class_girl': Features('female', 16.5, (.79, .74, .74), -.006, .078, -.012, .980),
    'teacher': Features('male', 44.0, (.92, .88, .84), .018, .032, .042, 1.0),
    'lin': Features('male', 16.0, (.92, .85, .82), .014, .10, .012, .971),
    'qiao': Features('female', 17.0, (.91, .82, .77), .027, .12, -.018, .979),
    'shen': Features('male', 17.0, (.92, .87, .83), .041, .045, .031, .990),
    'xu': Features('female', 16.0, (.96, .90, .87), -.041, .095, -.035, .972),
}


def checked_source(path, url, digest):
    """Validate local inputs too. Interrupted downloads never become cached inputs."""
    def checksum(source):
        digest = hashlib.sha256()
        with source.open('rb') as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                digest.update(chunk)
        return digest.hexdigest()

    if path.exists():
        if checksum(path) != digest:
            raise ValueError(f'Unexpected SHA-256 for {path}')
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=path.parent, delete=False) as output:
        temporary = Path(output.name)
    try:
        with urllib.request.urlopen(url, timeout=90) as response, temporary.open('wb') as output:
            copyfileobj(response, output, 1024 * 1024)
        if checksum(temporary) != digest:
            raise ValueError(f'Unexpected SHA-256 from {url}')
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return path


class Obj:
    """Keep Wavefront's separate position/UV indices until normals are computed."""
    def __init__(self, text):
        vertices, uv = [], []
        self.groups = {}
        group = ''
        for line in text.splitlines():
            words = line.split()
            if not words:
                continue
            tag = words[0]
            if tag == 'v':
                vertices.append([float(value) for value in words[1:4]])
            elif tag == 'vt':
                u, v = map(float, words[1:3])
                uv.append((u, 1 - v))  # glTF has its image origin at the top left.
            elif tag == 'g':
                group = words[1]
            elif tag == 'f':
                polygon = [tuple(int(n) - 1 for n in point.split('/')[:2]) for point in words[1:]]
                self.groups.setdefault(group, []).append(polygon)
        self.vertices = np.asarray(vertices)
        self.uv = np.asarray(uv)

    def joint(self, name, positions):
        indices = {vertex for polygon in self.groups['joint-' + name] for vertex, _ in polygon}
        return positions[sorted(indices)].mean(axis=0)


class Proxy:
    """One garment or facial layer, with the author's bindings to the body topology."""
    def __init__(self, sources, directory, asset, body):
        self.name = asset
        self.prefix = f'{directory}/{asset}/{asset}'
        obj = Obj(sources.pack.read(self.prefix + '.obj').decode())
        self.uv = obj.uv
        self.faces = [poly for polygons in obj.groups.values() for poly in polygons]
        text = sources.pack.read(self.prefix + '.mhclo').decode()
        bindings, weights, offsets = [], [], []
        scale = np.ones(3)
        reading = False
        for line in text.splitlines():
            words = line.split()
            if not words:
                continue
            if words[0] in ('x_scale', 'y_scale', 'z_scale'):
                axis = 'xyz'.index(words[0][0])
                a, b = map(int, words[1:3])
                scale[axis] = abs(body[a, axis] - body[b, axis]) / float(words[3])
            elif words[0] == 'verts':
                reading = True
            elif reading and words[0].isdecimal():
                if len(words) == 1:
                    bindings.append([int(words[0])] * 3)
                    weights.append([1, 0, 0])
                    offsets.append([0, 0, 0])
                else:
                    bindings.append([int(v) for v in words[:3]])
                    weights.append([float(v) for v in words[3:6]])
                    offsets.append([float(v) for v in words[6:9]])
                if len(bindings) == len(obj.vertices):
                    break
        if len(bindings) != len(obj.vertices):
            raise ValueError(f'Incomplete surface binding for {asset}')
        self.refs = np.asarray(bindings)
        self.weights = np.asarray(weights)
        self.points = np.einsum('vi,vij->vj', self.weights, body[self.refs]) + np.asarray(offsets) * scale
        self.hidden = set()
        if 'delete_verts' in text:
            for line in text.split('delete_verts', 1)[1].splitlines():
                fields = line.split()
                if fields and not fields[0].isdigit():
                    break
                it = iter(fields)
                for token in it:
                    if token == '-':
                        self.hidden.update(range(previous + 1, int(next(it)) + 1))
                    else:
                        previous = int(token)
                        self.hidden.add(previous)


def textured_primitive(glb, points, uv, polygons, joints, weights, material):
    # Smooth source topology across UV islands before splitting the seam vertices.
    corners = np.asarray([[polygon[0], polygon[i], polygon[i + 1]]
                          for polygon in polygons for i in range(1, len(polygon) - 1)])
    triangles = corners[:, :, 0]
    a, b, c = points[triangles].transpose(1, 0, 2)
    area = np.cross(b - a, c - a)
    normals = np.zeros_like(points)
    for corner in triangles.T:
        np.add.at(normals, corner, area)
    normals /= np.maximum(1e-12, np.linalg.norm(normals, axis=1, keepdims=True))
    unique, indices = np.unique(corners.reshape(-1, 2), axis=0, return_inverse=True)
    v, vt = unique.T
    if len(v) > 65535:
        raise ValueError('Student surface exceeds uint16 index capacity')
    attrs = {'POSITION': glb.array(points[v], 'VEC3', bounds=True),
             'NORMAL': glb.array(normals[v], 'VEC3'), 'TEXCOORD_0': glb.array(uv[vt], 'VEC2'),
             'JOINTS_0': glb.array(joints[v], 'VEC4', 'B'), 'WEIGHTS_0': glb.array(weights[v], 'VEC4')}
    glb.doc['meshes'][0]['primitives'].append({'attributes': attrs, 'material': material,
                                               'indices': glb.array(indices.ravel(), 'SCALAR', 'H')})


def embed_image(glb, name, image, lossless):
    # Embed each image so the runtime recovery path can load the original GLB alone.
    stream = BytesIO()
    if not lossless:
        image.convert('RGB').save(stream, 'JPEG', quality=93, subsampling=0)
        mime = 'image/jpeg'
    else:
        image.save(stream, 'PNG', optimize=True)
        mime = 'image/png'
    data = stream.getvalue()
    view = len(glb.doc['bufferViews'])
    glb.doc['bufferViews'].append({'buffer': 0, 'byteOffset': len(glb.binary), 'byteLength': len(data)})
    glb.binary.extend(data)
    glb.binary.extend(b'\0' * (-len(glb.binary) % 4))
    images = glb.doc.setdefault('images', [])
    textures = glb.doc.setdefault('textures', [])
    images.append({'name': name, 'bufferView': view, 'mimeType': mime})
    if 'samplers' not in glb.doc:
        glb.doc['samplers'] = [{'magFilter':9729, 'minFilter':9987, 'wrapS':10497, 'wrapT':10497}]
    textures.append({'source': len(images) - 1, 'sampler':0})
    return len(textures) - 1


def image_material(glb, name, image, roughness, tint=(1, 1, 1), cutoff=None):
    texture = embed_image(glb, name, image, cutoff is not None)
    desc = {'name': name, 'pbrMetallicRoughness': {'baseColorTexture': {'index': texture},
            'baseColorFactor': [*tint, 1], 'roughnessFactor': roughness, 'metallicFactor': 0}}
    if cutoff is not None:
        desc.update(alphaMode='MASK', alphaCutoff=cutoff, doubleSided=True)
    glb.doc['materials'].append(desc)
    return len(glb.doc['materials']) - 1


class StudentSources:
    def __init__(self, base_path, cache, pack_path):
        self.base = Obj(base_path.read_text())
        self.shapes = {}
        for shape, digest in TARGET_HASH.items():
            name = f'asian-{shape}.target'
            target = np.loadtxt(checked_source(cache / name, TARGET_URL + name, digest))
            positions = self.base.vertices.copy()
            positions[target[:, 0].astype(int)] += target[:, 1:]
            self.shapes[shape] = positions
        weights_url = TARGET_URL.split('targets/')[0] + 'rigs/default_weights.mhw'
        weights_hash = '0f3641d651ae3d00ad6b4ccee43142edb109d3bd909d27d9e4139ef1beed8625'
        self.weights = json.loads(checked_source(cache / 'default_weights.mhw', weights_url, weights_hash).read_bytes())['weights']
        self.pack = ZipFile(checked_source(pack_path, PACK_URL, PACK_HASH))

    def image(self, path, size):
        with Image.open(BytesIO(self.pack.read(path))) as source:
            source.thumbnail((size, size), Image.Resampling.LANCZOS)
            return source.copy()


# Each row names the actual editable landmark and the strength on each student.
FACIAL_TARGETS = {
    'head/head-square': ('001d0d135d964daf4ad99ba46a0f77c5bc2378f04e53c2b5a20242ab19cbf265',
                         dict(lin=.10, shen=.22, qiao=.08, xu=0)),
    'head/head-oval': ('a17cd3a600588a344babe520fbd4d4edcb096db3328051fe692dfb997a1a678d',
                       dict(lin=.12, shen=.15, qiao=.02, xu=.31)),
    'head/head-round': ('bd96b745b19432ac838f15438aa87e9002f597e59353861721e12e6da0f2c625',
                        dict(lin=.26, shen=.06, qiao=.41, xu=.18)),
    'head/head-age-decr': ('dce4ba0fcd18e7a4e5bc86d98785452ac5ca6d33b993d7c37ffdb339e50ff568',
                           dict(lin=.87, shen=.66, qiao=.70, xu=.92)),
    'chin/chin-height-decr': ('acf83b5b7f2d6665f19d0d91205472878c23ab78b3f43d48420f75afe8e82818',
                              dict(lin=.46, shen=.33, qiao=.38, xu=.53)),
    'chin/chin-prominent-incr': ('d2493ca5f69aabeb8557d77a56c49cfcf2062ff90c0cad03073d87990d11448b',
                                 dict(lin=.04, shen=.12, qiao=.04, xu=0)),
    'nose/nose-scale-vert-decr': ('a154747135740f63f60df812024fcde24df2a6713effa3c6f27797aeee7d3311',
                                  dict(lin=.32, shen=.12, qiao=.20, xu=.40)),
    'eyebrows/eyebrows-trans-forward': ('b02d5416bf663e3b77d3ccb44348f735a3a046f5c7df7dd4160b88485a02e7bd',
                                        dict(lin=.06, shen=.12, qiao=.02, xu=0)),
    'mouth/mouth-lowerlip-volume-decr': ('45f1fe355546cdaa86581512810ee1cd2c6971ac67ffb46d3391ac438e539d15',
                                         dict(lin=.23, shen=.30, qiao=.13, xu=.07)),
    'mouth/mouth-upperlip-volume-decr': ('20b285d94ecb62cf605907d65659ab11ff760dbb938ba9ae7fc13429b1e3ba16',
                                         dict(lin=.19, shen=.25, qiao=.09, xu=.05)),
    'expression/units/asian/mouth-compression': ('b7abd0826708d7e4344559583edd0fc80e098b08b91f3e6d67d83b1eed20ccbe',
                                                 dict(lin=.38, shen=.35, qiao=.32, xu=.29)),
    'mouth/mouth-angles-up': ('8ddc2f53f4264742f4e10ddafd128e059e09c6a4268a2722e9495bad0f274898',
                              dict(lin=.10, shen=.02, qiao=.16, xu=.14)),
}
CLASSROOM_EXPRESSION = {
    'eye-left-slit': ('95fdd2d24f2a1b2a2d3c9fdaed6e64f5653bc829301b17749739771ca48edfc8', 0.37, 0.31),
    'eye-right-slit': ('2fbcf811893a44cff66ef7139441d48ac0cfc5896c62e562083862be49c8bfc7', 0.25, 0.42),
    'eyebrows-left-down': ('89999e77f486dda420fde6d67ca7e32e885d80e816111e776ff292efe41b209d', 0.73, 0.64),
    'eyebrows-right-down': ('86f0d1440944fa4754d24c128f7d105f6a93dbd6ce9204be972bcb2ad5be4cec', 0.62, 0.71),
    'mouth-open': ('2222072e34027f7bc05e53548878832b041cb9b749062e369468d6946e68a32b', .12, .115),
    'mouth-upward-retraction': ('aaaed4ee0c13401352b4b6dc8d0bccb61bfda0996ed2718a456a0c32e5f32d0a', 0.27, 0.24),
    'mouth-part-later': ('e376a90552d7112a536a7e0804909747393c9fe0df8d2d24aaeeab02e626abc9', 0.23, -0.15),
    'nose-left-elevation': ('5a63b622bfb21bd0cf530f64a66eb8ebfe01e81e1edbfc706161ca8472b3656e', 0.58, 0.2),
    'nose-right-elevation': ('4ebad1433573bc5b9577dc5808537752e93c68e59f4422472b2e753b53a260f0', 0.22, 0.65),
}


WARDROBE = {'class_boy': ('male_casualsuit02', 'shoes04'),
            'class_girl': ('male_casualsuit02', 'shoes04'), 'teacher': ('male_elegantsuit01', 'shoes03'),
            'lin': ('male_casualsuit02', 'shoes02'), 'qiao': ('female_casualsuit01', 'shoes05'),
            'shen': ('male_casualsuit02', 'shoes04'), 'xu': ('male_casualsuit02', 'shoes01')}



def rig_bone(source):
    name, _, side = source.partition('.')
    # The authored game axes face -Z, so MakeHuman's +X left side is the rig's right.
    side = {'L': 'R', 'R': 'L', '': ''}[side]
    for stem, joint in (('upperarm', 'Arm'), ('lowerarm', 'Elbow'), ('upperleg', 'Thigh'),
                        ('lowerleg', 'Knee'), ('finger', 'Fingers'), ('metacarpal', 'Hand'),
                        ('wrist', 'Hand'), ('clavicle', 'Clavicle'), ('shoulder', 'Clavicle'),
                        ('toe', 'Toe'), ('foot', 'Foot')):
        if name.startswith(stem):
            return joint + side
    if name.startswith('neck'):
        return 'Neck'
    if name in ('root', 'pelvis', 'spine05'):
        return 'Hips'
    if name in ('spine03', 'spine04'):
        return 'Spine'
    if name in ('spine01', 'spine02', 'breast'):
        return 'Chest'
    return 'Head'  # Face, eyes, tongue and jaw move together in the game's animation set.


class StudentModel:
    def __init__(self, sources, role, mesh, cache, editable=False):
        self.sources = sources
        self.role = role
        self.mesh = mesh
        self.look = FEATURES[role]
        # HM08 defines the child endpoint at 10 and the young endpoint at 25. Interpolate the whole
        # anatomy at the student's age before fitting eyes, skin, hair, clothes and their bindings.
        child = sources.shapes[self.look.shape + '-child']
        young = sources.shapes[self.look.shape + '-young']
        if role == 'teacher':
            old = sources.shapes['male-old']
            self.body = young + (old-young) * ((self.look.age-25) / 45)
        else:
            self.body = child + (young - child) * ((self.look.age - 10) / 15)
        for target, (digest, strengths) in FACIAL_TARGETS.items():
            identity = {'class_boy': 'lin', 'class_girl': 'qiao'}.get(role, role)
            strength = strengths.get(identity, 0)
            if strength:
                name = target + '.target'
                url = TARGET_URL.rsplit('macrodetails/', 1)[0] + name
                delta = np.loadtxt(checked_source(cache / name, url, digest))
                self.body[delta[:, 0].astype(int)] += delta[:, 1:] * strength
        eyes = self.joint('l-eye')
        x, y, z = self.body.T.copy()
        y -= eyes[1]
        jaw = np.exp(-((y + .77) / .38) ** 2)
        cheek = np.exp(-((y + .25) / .30) ** 2 - ((abs(x) - .45) / .31) ** 2)
        self.body[:, 0] *= 1 + self.look.jaw * jaw + .29*self.look.cheek * cheek
        self.body[:, 2] += self.look.bridge * np.exp(-(x / .2) ** 2 - ((y + .22) / .34) ** 2) * np.clip((z - eyes[2]) * 6, 0, 1)
        frontal_basis = self.body.copy()
        fit_portrait(self.body, sources.base, role, eyes, self.look.face_height)
        self.dental_basis=self.body.copy() if role=='class_girl' else None
        if role in ('lin','shen','qiao','xu','teacher'):
            strength={'lin':.265,'shen':.095,'qiao':.228,'xu':.165,'teacher':.42}[role]
            for side in ('left','right'):
                expression=f'eye-{side}-slit'
                name=f'expression/units/asian/{expression}.target'
                url=TARGET_URL.rsplit('macrodetails/',1)[0]+name
                d=np.loadtxt(checked_source(cache/name,url,CLASSROOM_EXPRESSION[expression][0]))
                self.body[d[:,0].astype(int)] += d[:,1:]*strength
        if role.startswith('class_'):
            plane = 1 if role=='class_boy' else 2
            for name, entry in CLASSROOM_EXPRESSION.items():
                filename = f'expression/units/asian/{name}.target'
                url = TARGET_URL.rsplit('macrodetails/', 1)[0] + filename
                deltas = np.loadtxt(checked_source(cache / filename, url, entry[0]))
                ids = deltas[:,0].astype(int)
                deform = deltas[:,1:] * entry[plane]
                if name.startswith('mouth'):
                    side = .25 + .75*np.clip((self.body[ids,0]+.28)/.56, 0, 1)
                    deform *= side[:,None]
                self.body[ids] += deform
        # The neutral reference mouths close at rest. Match the homologous upper/lower HM08
        # lip edges in each aged mesh; R05 exposes the teeth on one corner only.
        upper = np.array([474,7229,7228,7227,7226,11964,7225,7179,7178,7193])
        lower = np.array([493,7242,7236,7230,7197,7204])
        neutral = sources.base.vertices
        x0,y0,z0 = neutral.T
        opening = CLASSROOM_EXPRESSION['mouth-open'][0]
        filename = 'expression/units/asian/mouth-open.target'
        action = np.loadtxt(checked_source(cache/filename, TARGET_URL.rsplit('macrodetails/',1)[0]+filename, opening))
        ids = action[:,0].astype(int)
        lower_weight = np.clip((-action[:,2]-.035)/.23,0,1)
        up = np.interp(abs(x0[ids]),neutral[upper,0],self.body[upper,1])
        down = np.interp(abs(x0[ids]),neutral[lower,0],self.body[lower,1])
        unilateral = np.clip((x0[ids]+.024)/.17,0,1)
        gap = .008 + .084*unilateral if role.startswith('class_') else .0020
        near = np.exp(-((y0[ids]-6.59)/.27)**2)*np.clip((z0[ids]-1.20)/.23,0,1)*np.clip((.32-abs(x0[ids]))/.10,0,1)
        self.body[ids,1] += lower_weight*near*np.clip(up-down-gap,-.067,.085)
        if role.startswith('class_'):
            upper_lip=(1-lower_weight)*near*np.exp(-((y0[ids]-6.68)/.12)**2)
            self.body[ids,1] += .046*unilateral*upper_lip
            self.body[ids,2] -= .026*unilateral*upper_lip
            # Lift the vermilion and the canine fossa together across the visible incisors.
            # Pulling just the mouth corner exposes a single canine in a rounded opening.
            arc=np.interp(abs(x0),neutral[upper,0],neutral[upper,1])
            high=(y0>=arc-.0010)
            lo,hi=neutral[upper[0],1]-.32,neutral[upper[0],1]+.31
            relief=np.exp(-((y0-arc-.036)/.142)**2)*np.exp(-((x0-.066)/.196)**4)
            side=.27+.73*np.clip((x0+.045)/.240,0,1)
            front=np.clip((z0-1.210)/.24,0,1)*np.clip((y0-lo)/.07,0,1)*np.clip((hi-y0)/.09,0,1)
            self.body[:,1] += front*relief*(high*(.025+.048*side)-(1-high)*(.011+.008*side))
            self.body[:,2] -= front*relief*high*(.011+.025*side)
            if role=='class_girl':
                # Her closed hemilip drops towards the left, while the other corner retracts
                # up and out across the incisors. Both lips follow the same oblique mouth.
                arc=np.exp(-((y0-6.625)/.170)**2)
                tilt=np.tanh(x0/.126)*.056*np.exp(-((abs(x0)-.146)/.150)**4)
                self.body[:,1]+=front*arc*tilt
                contact=np.exp(-((x0+.166)/.081)**4)*front*relief
                self.body[:,1]+=contact*((1-high)*.028-high*.016)
                # Only the lip commissure stays sealed on this side. Draw the rest to
                # a long opening over the maxillary incisors and one canine, with a
                # shallow rising edge instead of a triangular gap at the high corner.
                expose=front*arc*np.exp(-((x0+.014)/.135)**4)
                self.body[:,1]+=expose*(high*.034-(1-high)*.037)
                high_corner=front*arc*np.exp(-((x0-.163)/.079)**2)
                self.body[:,1]-=high_corner*high*.032
                # Roll her lower lip back over the mandibular incisal margins while
                # retaining the long opening over the maxillary incisors and canine.
                lower_rim=np.exp(-((x0-.057)/.160)**4-((y0-6.600)/.078)**2)
                self.body[:,1]+=front*(1-high)*lower_rim*.020
                self.body[:,2]+=(1-high)*contact*.018
        shape_build(self.body, sources.base, role)
        self.pre_profile = self.body.copy()
        self.sculpt_workspace, self.body = sculpt(sources.base, role, frontal_basis, self.body, self.look.face_height, editable)
        self.frames, self.cloth_scale = fit_student_rig(mesh, sources.base, self.body, role, self.look.face_height)
        self.influences = np.zeros((len(self.body), len(mesh.names)))
        for name, rows in sources.weights.items():
            entries = np.asarray(rows)
            self.influences[entries[:, 0].astype(int), mesh.names.index(rig_bone(name))] += entries[:, 1]
        self.clothes = []
        garment, shoe = WARDROBE[role]
        wardrobe = [garment, shoe]
        if role == 'qiao':
            wardrobe.append('male_casualsuit02')  # Woven warm-up trousers worn with the track jersey.
        for name in wardrobe:
            asset = Proxy(sources, 'clothes', name, self.body)
            influence = np.einsum('vi,vij->vj', asset.weights, self.influences[asset.refs])
            asset.world, asset.joints, asset.blend = self.bind(asset.points, influence)
            self.clothes.append(asset)
        # Rest on the actual outsole. Hair, anatomy, clothes, joint pivots and motion use one floor.
        sole = self.clothes[1].world[:, 1].min()
        self.frames[:, 1, 3] -= sole
        for name, (parent, rest) in mesh.bones.items():
            mesh.bones[name] = (parent, rest - [0, sole, 0])
        for asset in self.clothes:
            asset.world[:, 1] -= sole
        garment = self.clothes[0]
        self.top, lower = self.panels(garment)
        pants = self.clothes[2] if role == 'qiao' else garment
        if pants is not garment:
            _, lower = self.panels(pants)
            pants.faces = lower
            pants.hidden.clear()  # Its unused long sleeves must not hide the jersey wearer's arms.
        split = role in ('qiao', 'xu')
        if split:
            garment.faces = self.top
        garment.uniform_panels = (self.top, [] if split else lower)
        if pants is not garment:
            pants.uniform_panels = ([], lower)
        if role != 'xu':
            self.fit_trousers(pants, lower)
            pants.layout = pattern_coordinates(pants.world, mesh.bones)
        self.fit_shirt(garment)
        if role == 'qiao':
            # Keep the top of the separate warm-up trousers inside the untucked jersey.
            torso = np.unique([v for poly in self.top for v, _ in poly])
            hem = garment.world[torso[np.abs(garment.points[torso, 0]) < 2.1], 1].min()
            tuck = np.clip((pants.world[:, 1]-hem+.045)/.055, 0, 1)
            pants.world[:, 0] *= 1 - .23*tuck
            pants.world[:, 2] *= 1 - .25*tuck
        if role == 'xu':
            arm_bones = [mesh.names.index(bone+side) for side in ('L', 'R') for bone in ('Arm', 'Elbow', 'Hand')]
            garment.sleeves = (np.isin(garment.joints, arm_bones)*garment.blend).sum(axis=1)
        garment.layout = pattern_coordinates(garment.world, mesh.bones)
        self.skin_world, self.skin_joints, self.skin_weights = self.bind(self.body, self.influences)
        shoe = self.clothes[1]
        # The source shoes have a separate pair of tall socks. Keep the sock inside the trouser cuff.
        visible = []
        for part in polygon_islands(shoe.faces, len(shoe.points), 0):
            ids = np.unique([v for poly in part for v, _ in poly])
            if shoe.world[ids, 1].max() > .19:
                if role == 'xu':
                    continue  # The tights extend down into the shoes.
                side = 'L' if shoe.world[ids, 0].mean() > 0 else 'R'
                centre = self.mesh.bones['Foot' + side][1]
                for axis in (0, 2):
                    shoe.world[ids, axis] = centre[axis] + .74*(shoe.world[ids, axis] - centre[axis])
            visible.extend(part)
        shoe.faces = visible
        school_collar(mesh, role, self.clothes[0], self.top)
        eye = self.head_points(np.array([self.joint('l-eye')]))[0]
        add_gear(mesh, role, garment.world, garment.layout, self.top, eye, self.skin_world, sources.base.groups['body'])
        skin_indices = np.unique([v for face in sources.base.groups['body'] for v,_ in face])
        guides = Path(self.sculpt_workspace.name)/'groom.blend' if editable else None
        self.groom = Groom(self.skin_world[skin_indices], eye, role, guide_path=guides,
                           scalp_source=(skin_indices,sources.base.groups['body']))
        self.eyes = Proxy(sources, 'eyes', 'high-poly', self.body)
        self.eyes.faces = opaque_eyes(sources, self.eyes)
        self.eyes_world = self.head_points(self.eyes.points)
        self.apertures = eye_apertures(self.skin_world, sources.base.groups['body'], self.eyes_world,
                                       self.eyes.faces, eye, role)
        if role.startswith('class_'):
            frayed_cuffs(mesh, garment.world, garment.layout, role)

    def fit_trousers(self, pants, lower):
        ids = np.unique([v for poly in lower for v, _ in poly])
        for sign, side in ((1, 'L'), (-1, 'R')):
            leg = ids[sign*pants.world[ids, 0] > 0]
            levels = np.array([self.mesh.bones[k+side][1] for k in ('Foot', 'Knee', 'Thigh')])
            y = pants.world[leg, 1]
            ease = 1.11 - .06*np.clip((y-levels[1, 1])/(levels[2, 1]-levels[1, 1]), 0, 1)
            angle = np.arctan2(pants.world[leg,0]-np.interp(y, levels[:,1], levels[:,0]),
                               pants.world[leg,2]-np.interp(y, levels[:,1], levels[:,2]))
            shin = np.exp(-((y-levels[0,1]-.064)/.071)**2)
            knee = np.exp(-((y-levels[1,1])/.071)**2)
            ease += .085*shin*np.cos((y-levels[0,1])*91+.9*np.sin(angle))
            ease += .058*knee*np.cos((y-levels[1,1])*67+2.1*np.sin(angle))
            for axis in (0, 2):
                centre = np.interp(y, levels[:, 1], levels[:, axis])
                pants.world[leg, axis] = centre + (pants.world[leg, axis]-centre)*ease

    def fit_shirt(self, garment):
        # In the source A-pose the torso hem is separated from the cuffs, including vertices
        # that inherit a little thigh weight from the body. Keep sleeves out of waist tailoring.
        ids = np.unique([v for poly in self.top for v, _ in poly])
        trunk = np.clip((2.95 - np.abs(garment.points[ids, 0]))/.65, 0, 1)
        fabric = garment.world[ids].copy()
        hip = self.mesh.bones['Hips'][1]
        hem = fabric[trunk > .95, 1].min()
        near = np.clip((hem+.21-fabric[:, 1])/.21, 0, 1) * trunk
        if self.role == 'xu':
            waist_y = hip[1] + (SKIRT_WAIST[0]-.905)*self.cloth_scale[1]
            fabric[:, 1] += max(0., waist_y-.022-hem) * near
            pin = np.clip((waist_y+.067-fabric[:, 1])/.067, 0, 1)*trunk
            radii = np.array(SKIRT_WAIST[1:]) * self.cloth_scale[[0, 2]] - .006
            relative = fabric[:, [0, 2]] - hip[[0, 2]]
            length = np.linalg.norm(relative / radii, axis=1)
            relative *= (1 - pin*(1 - 1/np.maximum(1, length)))[:, None]
            fabric[:, [0, 2]] = relative + hip[[0, 2]]
            # Fabric inside the waistband moves with the pelvis when the legs fold.
            influence = np.zeros((len(ids), len(self.mesh.names)))
            np.add.at(influence, (np.arange(len(ids))[:, None], garment.joints[ids]),
                      garment.blend[ids]*(1-pin[:, None]))
            influence[:, self.mesh.names.index('Hips')] += pin
            joints = np.argsort(-influence, axis=1, kind='stable')[:, :4]
            weights = np.take_along_axis(influence, joints, axis=1)
            garment.joints[ids] = joints
            garment.blend[ids] = weights / weights.sum(axis=1, keepdims=True)
        else:
            if self.role == 'qiao':
                fabric[:, 1] += (hip[1]-.014-hem) * near
                ease = np.exp(-((fabric[:, 1]-hip[1]-.21)/.16)**2) * trunk
                fabric[:, 0] *= 1 + .095*ease + .035*near
                fabric[:, 2] *= 1 + .052*ease + .04*near
            else:
                fabric[:, 1] += max(0., hip[1]-.008-hem) * near
                fabric[:, 0] *= 1-.045*near
                fabric[:, 2] *= 1-.045*near
        if self.role in ('lin','shen','class_boy','class_girl','xu'):
            # Ease each sleeve around its own bent centre line with gathered wrist cloth and
            # diagonal elbow folds. Fabric never moves through its skinned wrist or elbow.
            for side,sign in (('L',1),('R',-1)):
                limb = np.array([self.mesh.bones[name+side][1] for name in ('Hand','Elbow','Arm')])
                arm = (garment.points[ids,0]*(-sign)>2.22) & (fabric[:,1]<limb[2,1]+.008)
                if not np.any(arm):
                    continue
                y=fabric[arm,1]
                centre=np.column_stack([np.interp(y,limb[:,1],limb[:,k]) for k in (0,2)])
                radial=fabric[arm][:,[0,2]]-centre
                angle=np.arctan2(radial[:,0],radial[:,1])
                wrist=np.exp(-((y-limb[0,1]-.035)/.054)**2)
                elbow=np.exp(-((y-limb[1,1])/.066)**2)
                fullness=.13 if self.role!='xu' else .071
                folds=.088*wrist*np.cos(95*y+1.8*np.sin(angle))+.060*elbow*np.cos(72*y+1.3*np.sin(angle))
                move=radial*(fullness+folds)[:,None]
                fabric[arm,0]+=move[:,0]
                fabric[arm,2]+=move[:,1]
        garment.world[ids] = fabric

    def joint(self, name):
        return self.sources.base.joint(name, self.body)

    def bind(self, points, influence):
        joints = np.argsort(-influence, axis=1, kind='stable')[:, :4]
        weights = np.maximum(0, np.take_along_axis(influence, joints, axis=1))
        weights /= weights.sum(axis=1, keepdims=True)
        frames = np.einsum('vi,vijk->vjk', weights, self.frames[joints])
        return np.einsum('vij,vj->vi', frames[:, :, :3], points) + frames[:, :, 3], joints, weights

    def head_points(self, points):
        frame = self.frames[self.mesh.names.index('Head')]
        return points @ frame[:, :3].T + frame[:, 3]

    def panels(self, garment):
        # A separate connected mesh is used for each garment in the selected outfit OBJs.
        top, bottom = [], []
        knee_height = self.joint('l-knee')[1]
        for part in polygon_islands(garment.faces, len(garment.points), 0):
            ids = np.unique([v for poly in part for v, _ in poly])
            (top if garment.points[ids, 1].min() > knee_height else bottom).extend(part)
        return top, bottom

    def skin(self, glb):
        base = self.sources.base
        world, joints, weights = self.skin_world, self.skin_joints, self.skin_weights
        hidden = set.union(*(outfit.hidden for outfit in self.clothes))
        skin, tights = [], []
        hip_y = self.mesh.bones['Hips'][1][1]
        arm_bones = [self.mesh.names.index(bone+side)
                     for side in ('L', 'R') for bone in ('Arm', 'Elbow', 'Hand', 'Fingers')]
        arms = self.influences[:, arm_bones].sum(axis=1)
        for poly in base.groups['body']:
            ids = [v for v, _ in poly]
            legs = max(world[ids, 1]) < hip_y+.012 and arms[ids].max() < .1
            if legs:
                if self.role == 'xu' and min(world[ids, 1]) > .067:
                    tights.append(poly)
            elif not all(v in hidden for v in ids):
                skin.append(poly)
        shape = self.look.shape
        source = ('skins/middleage_asian_male/middleage_lightskinned_male_diffuse2.png' if self.role == 'teacher'
                  else f'skins/young_asian_{shape}/young_lightskinned_{shape}_diffuse3.png')
        img = self.sources.image(source, 2048 if self.role in ('lin','shen','qiao','xu') else 1024)
        # Keep only the visible skin islands and a mipmap gutter in the distributed image.
        mask = uv_mask(base.uv, skin, 512).filter(ImageFilter.MaxFilter(7)).resize(img.size, Image.Resampling.BILINEAR)
        albedo = Image.composite(img, Image.new('RGB', img.size, (163, 116, 95)), mask)
        # A fine relief map uses the high-frequency skin detail only, removing baked illumination.
        detail = ImageOps.grayscale(albedo).resize((1024, 1024), Image.Resampling.LANCZOS)
        relief = np.asarray(detail, dtype=float) - np.asarray(detail.filter(ImageFilter.GaussianBlur(1.2)))
        dy, dx = np.gradient(relief)
        normal = np.stack((-.019*dx, .019*dy, np.ones_like(dx)), axis=-1)
        normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
        normal = Image.fromarray(np.rint((normal*.5+.5)*255).astype(np.uint8))
        # Soften the adult source's under-eye and nasolabial shading on the adolescent forms.
        # Preserve the eyelids, nostrils, mouth and high-frequency surface detail.
        midface = []
        for poly in skin:
            x, y, z = base.vertices[[v for v, _ in poly]].mean(axis=0)
            if .17 < abs(x) < .73 and 6.32 < y < 7.22 and z > .77:
                midface.append(poly)
        cheek = uv_mask(base.uv, midface, 512).resize(albedo.size, Image.Resampling.BILINEAR)
        softening = 0 if self.role=='teacher' else .09 if self.role.startswith('class_') else .26
        cheek = cheek.filter(ImageFilter.GaussianBlur(14)).point(lambda value: int(value*softening))
        local_tone = albedo.resize((512, 512), Image.Resampling.LANCZOS)
        local_tone = local_tone.filter(ImageFilter.MaxFilter(13)).filter(ImageFilter.GaussianBlur(3))
        lifted = ImageChops.lighter(albedo, local_tone.resize(albedo.size, Image.Resampling.BILINEAR))
        albedo.paste(lifted, (0, 0), cheek)
        eye = self.head_points(np.array([self.joint('l-eye')]))[0]
        albedo, roughness = complexion(albedo, skin, base.uv, world, eye, self.role, self.apertures, base.vertices)
        oral=[]
        if self.role=='class_girl':
            # The HM08 intraoral UV island begins at the inner vermilion and folds
            # back around the pharynx. This named anatomical corner lies on its rear
            # wall. No external cheek or jaw polygon is part of that connected island.
            islands=polygon_islands(skin,len(base.uv),1)
            cavity=next(group for group in islands if any((7431,8018) in face for face in group))
            oral=[face for face in cavity if max(base.vertices[v,2] for v,_ in face)<1.33]
            oral_ids={id(face) for face in oral}
            skin=[face for face in skin if id(face) not in oral_ids]
        skin_id = image_material(glb, 'Skin', albedo, 1., self.look.complexion)
        orm = embed_image(glb,'SkinORM',roughness,True)
        glb.doc['materials'][skin_id]['pbrMetallicRoughness']['metallicRoughnessTexture'] = {'index':orm}
        glb.doc['materials'][skin_id]['occlusionTexture'] = {'index':orm,'strength':.43}
        glb.doc['materials'][skin_id]['normalTexture'] = {'index': embed_image(glb, 'SkinRelief', normal, True), 'scale': .52}
        from student_facial_surface import refine_skin_surface
        geometry=refine_skin_surface(world,base.uv,skin,joints,weights,eye,self.role)
        textured_primitive(glb,*geometry,skin_id)
        if oral:
            inner=len(glb.doc['materials'])
            glb.doc['materials'].append({'name':'OralLining','pbrMetallicRoughness':{
                'baseColorFactor':[.0080,.0036,.0047,1.0],'metallicFactor':0.,'roughnessFactor':.88}})
            textured_primitive(glb,world,base.uv,oral,joints,weights,inner)
        if tights:
            glb.doc['materials'].append({'name': 'OpaqueKnit', 'pbrMetallicRoughness':
                {'baseColorFactor': [.051, .054, .070, 1], 'metallicFactor': 0, 'roughnessFactor': .95}})
            # The opaque skirt conceals the upper leg. Give the lining clearance when panels drape
            # independently of the hip during long strides and when the actor sits down.
            under = world.copy()
            confined = np.clip((under[:, 1]-.55)/.16, 0, 1)
            under[:, 0] *= 1 - .16*confined
            under[:, 2] *= 1 - .22*confined
            textured_primitive(glb, under, base.uv, tights, joints, weights, len(glb.doc['materials']) - 1)

    def face_layer(self, glb, directory, name, image, size, roughness, cutoff=None):
        if directory == 'eyes':
            asset, world = self.eyes, self.eyes_world
            uv, polygons, tex = iris_material(world, self.apertures, asset.faces, self.role)
        else:
            source=self.dental_basis if self.dental_basis is not None else self.body
            asset = Proxy(self.sources, directory, name, source)
            world = self.head_points(asset.points)
            lower_crowns=set()
            if self.role=='class_girl':
                # The maxillary crowns stay fixed as the lips retract. Binding the teeth
                # to the distorted vermilion drags them down into the sneering corner.
                lip=self.skin_world[[474,493]].mean(0)
                front=abs(world[:,0])<.014
                near=front&(world[:,2]<np.percentile(world[front,2],13)+.003)
                current=np.array([np.median(world[near,0]),np.median(world[near,1]),np.min(world[near,2])])
                world+=np.array([lip[0],lip[1]-.0018,lip[2]+.0078])-current
                # Open the mandibular arcade about the posterior hinge. Matching each
                # crown as a rigid island keeps its incisal edge and gumline continuous.
                neutral=Obj(self.sources.pack.read(asset.prefix+'.obj').decode()).vertices
                from student_facial_surface import lip_curve
                rim=lip_curve(self.skin_world,self.sources.base.vertices,[493,7242,7236,7230,7197,7204])
                for island in polygon_islands(asset.faces,len(neutral),0):
                    ids=np.unique([v for face in island for v,_ in face])
                    if len(ids)>100: continue  # continuous gingival envelope
                    _,height,depth=neutral[ids].mean(0)
                    lower=height<6.222+.27*(1.28-depth)
                    lever=np.clip((depth-.86)/.44,0,1)
                    world[ids,1]+=(-.0031 if lower else .0010)*lever
                    world[ids,2]+=.0014+(.0027 if lower else .0015)*(1-lever)+(.0024 if lower else 0.)
                    if lower:
                        lower_crowns.update(ids.tolist())
                        edge=np.interp(world[ids,0],rim[:,0],rim[:,1])
                        world[ids,1]-=max(0.,np.max(world[ids,1]-edge)+.0045)
                # Seat the full alveolar process inside her narrower buccal pouch. A
                # smooth taper encloses the back molars and gingiva behind both corners.
                dx=world[:,0]-lip[0];outer=np.maximum(abs(dx)-.0135,0.)
                width=np.minimum(abs(dx),.0135)+.0065*np.tanh(outer/.0065)
                world[:,0]=lip[0]+np.sign(dx)*width
                world[:,2]+=.0090*np.tanh(outer/.0080)**2
            uv, polygons = asset.uv, asset.faces
            tex = self.sources.image(image, size)
            rgb = np.array(tex.convert('RGB'),dtype=float)
            grey=rgb@[.299,.587,.114]
            gum=np.clip((rgb[:,:,0]-rgb[:,:,1]-15)/68,0,1)
            rgb=(grey[:,:,None]+.60*(rgb-grey[:,:,None]))*[.64,.615,.57]
            rgb-=gum[:,:,None]*[15,12,8]
            if self.role=='class_girl':
                rgb*=np.array([.69,.66,.63])
                rgb-=gum[:,:,None]*[17,13,10]
            # Keep the incisal edges behind the retracted lip on a closed dental arcade.
            world[:,1]-=.0010
            world[:,1]+=.0035*np.exp(-((world[:,2]-self.skin_world[474,2])/.036)**2)
            world[:,2]-=.00145
            if lower_crowns:
                # The lower arcade sits under the forward/rolled lip. Its enamel sees
                # much less diffuse light, while the upper row still has an unbroken edge.
                levels=np.vstack((uv,uv)); levels[:,0]*=.5; levels[len(uv):,0]+=.5
                polygons=[[(v,vt+(len(uv) if v in lower_crowns else 0)) for v,vt in poly] for poly in polygons]
                uv=levels
                rgb=np.concatenate((rgb,rgb*np.array([.43,.44,.45])),axis=1)
            tex = Image.fromarray(np.clip(rgb,0,255).astype(np.uint8))
        mat = image_material(glb, name, tex, roughness, cutoff=cutoff)
        if directory == 'eyes':
            extensions=glb.doc.setdefault('extensionsUsed',[])
            if 'KHR_materials_specular' not in extensions:
                extensions.append('KHR_materials_specular')
            glb.doc['materials'][mat]['extensions']={'KHR_materials_specular':{'specularFactor':.12}}
        joints = np.zeros((len(world), 4), dtype=int)
        weights = np.zeros((len(world), 4))
        joints[:, 0] = self.mesh.names.index('Head')
        weights[:, 0] = 1
        textured_primitive(glb, world, uv, polygons, joints, weights, mat)

    def wardrobe(self, glb):
        garment = self.clothes[0]
        for asset in self.clothes:
            textile = asset.prefix
            if self.role == 'qiao' and asset is garment:
                # These two garments share the UV cut; use the long jersey hem with the running-kit fabric.
                textile = 'clothes/female_sportsuit01/female_sportsuit01'
            is_uniform = asset is not self.clothes[1]
            if is_uniform:
                top, bottom = asset.uniform_panels
                occlusion = (self.sources.image(textile + '_ao.png', 1024) if textile + '_ao.png' in self.sources.pack.namelist()
                             else Image.new('L', (1024, 1024), 244))
                tex = paint_uniform(self.role, asset, top, bottom, occlusion)
            else:
                tex = self.sources.image(textile + '_diffuse.png', 1024).convert('RGB')
                if self.role in ('lin', 'xu'):
                    grey = ImageOps.grayscale(tex)
                    shades = ('#202020', '#967f6b', '#554238') if self.role == 'xu' else ('#202327', '#a7a6a0', '#424448')
                    tex = ImageOps.colorize(grey, *shades, midpoint=134)
            mat = image_material(glb, asset.name, tex, .90 if is_uniform else .76)
            normal_path = textile + '_normal.png'
            if normal_path in self.sources.pack.namelist():
                normal = self.sources.image(normal_path, 1024 if is_uniform else 512).convert('RGB')
                glb.doc['materials'][mat]['normalTexture'] = {
                    'index': embed_image(glb, asset.name + '_normal', normal, True), 'scale': .70}
            textured_primitive(glb, asset.world, asset.uv, asset.faces, asset.joints, asset.blend, mat)

    def skirt(self, glb, cloth):
        # Keep the existing animated cloth controls. Split the back UV seam without splitting the normals.
        pattern = np.asarray(cloth.vertices)
        points = fit_skirt(pattern, self.mesh.bones, self.cloth_scale)
        angle = np.arctan2(pattern[:, 0], -pattern[:, 2]) / (2*np.pi)
        u = angle % 1
        v = np.clip((.967 - pattern[:, 1]) / .425, 0, 1)
        uv = np.column_stack((np.r_[u, u+1], np.tile(v, 2)))
        polys = []
        for tri in cloth.tris:
            seam = np.ptp(u[list(tri)]) > .5
            polys.append([(i, i + len(u) if seam and u[i] < .5 else i) for i in tri])
        y, x = np.mgrid[0:512, 0:512]
        weave = 1.8*np.sin((x+2*y)*np.pi/3) + 1.1*np.cos(y*np.pi*.5)
        threads = np.random.default_rng(83).normal(0, 1, weave.shape)
        base = np.array([49, 54, 67])
        rgb = base + (weave + threads)[:, :, None]
        rgb[y < 19] -= 8  # Ribbed edge of the charcoal waistband.
        material = image_material(glb, 'PleatedTwill', Image.fromarray(rgb.astype(np.uint8)), .94)
        textured_primitive(glb, points, uv, polys, np.array(cloth.joints), np.array(cloth.weights), material)

    def apply(self, glb, skirt=None):
        from student_glasses import add_lens_surface
        add_lens_surface(glb, self.mesh)
        self.skin(glb)
        self.wardrobe(glb)
        if skirt is not None:
            self.skirt(glb, skirt)
        self.face_layer(glb, 'eyes', 'high-poly', 'eyes/materials/brown_eye.png', 384, .54)
        if self.role.startswith('class_'):
            self.face_layer(glb, 'teeth', 'teeth_base', 'teeth/teeth_base/teeth.png', 512, .59)
        hair = self.groom
        mat = image_material(glb, 'CombedHair', hair.texture(), .84, cutoff=.30)
        if hasattr(hair, 'configure_material'):
            hair.configure_material(glb, mat, embed_image)
        joints = np.zeros((len(hair.vertices),4),dtype=np.uint8)
        joints[:,0] = self.mesh.names.index('Head')
        blend = np.zeros(joints.shape)
        blend[:,0] = 1
        points,uv=np.asarray(hair.vertices),np.asarray(hair.uv)
        opaque=getattr(hair,'opaque_face_count',len(hair.faces))
        textured_primitive(glb,points,uv,hair.faces[:opaque],joints,blend,mat)
        if getattr(hair,'root_material',None) is not None and opaque<len(hair.faces):
            textured_primitive(glb,points,uv,hair.faces[opaque:],joints,blend,hair.root_material)


def polygon_islands(polygons, count, component):
    parent = np.arange(count)
    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for polygon in polygons:
        first = root(polygon[0][component])
        for corner in polygon[1:]:
            parent[root(corner[component])] = first
    islands = {}
    for polygon in polygons:
        islands.setdefault(root(polygon[0][component]), []).append(polygon)
    return islands.values()


def uv_mask(uv, polys, size):
    mask = Image.new('L', (size, size))
    draw = ImageDraw.Draw(mask)
    for polygon in polys:
        draw.polygon([tuple(p) for p in uv[[vt for _, vt in polygon]] * size], fill=255)
    return mask
