#!/usr/bin/env python3
"""Build the playable campus students, opening teacher and seated classmates."""
import argparse
import json
import struct
from math import cos, pi, sin, tanh
from pathlib import Path
from tempfile import NamedTemporaryFile

import numpy as np

from student_motion import CLIPS, ONE_SHOTS, pose
from student_rig import SKIRT_WAIST

ROOT = Path(__file__).resolve().parents[2]
SOURCE = "https://raw.githubusercontent.com/makehumancommunity/makehuman/a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data/3dobjs/base.obj"
SHA256 = "8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c"
# jacket, sleeves, trim, trousers, leather, hair, complexion, shoulder, jaw
CAST = {
    "lin": ("294b69", "304f69", "c9ab77", "414850", "6b4a3b", "302728", "d9a78c", 1.03, 1.00),
    "qiao": ("ac3a43", "efe2cb", "f4cb80", "283950", "f2e8d6", "282326", "c28d73", 0.94, 0.93),
    "shen": ("536955", "cbc2a8", "d5bc82", "444950", "604b3a", "252326", "dbad91", 1.10, 1.08),
    "xu": ("ae7848", "c98e5d", "eee3bb", "444652", "473b35", "493134", "e0af98", 0.91, 0.91),
    "teacher": ("47515a", "47515a", "8c8577", "343b45", "3d322e", "514b49", "c99e84", 1.10, 1.12),
}
SKIRT_PANELS = 12
SKIRT_RINGS = (("Lap",.824,.199,.150),("Rim",.621,.241,.171),("Hem",.548,.252,.178))
TAU = 2 * pi


def color(hex_value):
    a = np.array(list(bytes.fromhex(hex_value))) / 255.0
    return np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055)**2.4)


def unit(v):
    v = np.asarray(v, float)
    return v / max(1e-9, np.linalg.norm(v))


def quaternion(euler):
    x, y, z = np.radians(euler) / 2
    sx, sy, sz = sin(x), sin(y), sin(z)
    cx, cy, cz = cos(x), cos(y), cos(z)
    return [sx*cy*cz-cx*sy*sz, cx*sy*cz+sx*cy*sz, cx*cy*sz-sx*sy*cz, cx*cy*cz+sx*sy*sz]


def skeleton(shoulder, skirt=False):
    bones = {}

    def add(name, parent, x, y, z=0):
        bones[name] = (parent, np.array([x, y, z]))

    add("Hips", None, 0, .905)
    add("Spine", "Hips", 0, 1.045)
    add("Chest", "Spine", 0, 1.25)
    add("Neck", "Chest", 0, 1.462)
    add("Head", "Neck", 0, 1.514)
    for side, s in (("L", 1), ("R", -1)):
        def limb(name, parent, x, y, z=0):
            add(name + side, parent, s*x, y, z)
        limb("Clavicle", "Chest", .068, 1.40)
        limb("Arm", "Clavicle"+side, .185 * shoulder, 1.393)
        limb("Elbow", "Arm"+side, .25 * shoulder, 1.126, .004)
        limb("Hand", "Elbow"+side, .264 * shoulder, .891, -.025)
        limb("Fingers", "Hand"+side, .269 * shoulder, .814, -.035)
        limb("Thigh", "Hips", .097, .890)
        limb("Knee", "Thigh"+side, .103, .488, -.014)
        limb("Foot", "Knee"+side, .110, .107, .004)
        limb("Toe", "Foot"+side, .111, .050, -.12)
    if skirt:
        for i in range(SKIRT_PANELS):
            a = TAU * i / SKIRT_PANELS
            for label, y, rx, rz in SKIRT_RINGS:
                add(f"{label}{i:02}", "Hips", rx*sin(a), y, -rz*cos(a))
    return bones


class Mesh:
    def __init__(self, bones):
        self.bones = bones
        self.names = list(bones)
        self.vertices, self.colors, self.joints, self.weights, self.tris = [], [], [], [], []

    def vertex(self, p, c, bone):
        if isinstance(c, str):
            c = color(c)
        if isinstance(bone, str):
            bone = [(bone, 1)]
        joints = [self.names.index(name) for name, w in bone]
        weights = [w for name, w in bone]
        idx = len(self.vertices)
        self.vertices.append(p)
        self.colors.append(c)
        self.joints.append((joints+[0]*4)[:4])
        self.weights.append((weights+[0]*4)[:4])
        return idx

    def rings(self, rows, c, bone, sides=24, paint=None):
        """Rows ascend in y. Each carries centre, x/z radii and an optional binding."""
        rings = []
        for i, row in enumerate(rows):
            x, y, z, rx, rz = row[:5]
            ring = []
            for j in range(sides):
                angle = TAU*j/sides
                tint = paint(i, angle) if paint else c
                ring.append(self.vertex((x+rx*sin(angle), y, z-rz*cos(angle)), tint,
                                        row[5] if len(row)>5 else bone))
            rings.append(ring)
        for lower, upper in zip(rings, rings[1:]):
            for j in range(sides):
                k = (j+1) % sides
                self.tris.extend(((lower[j], upper[j], lower[k]), (lower[k], upper[j], upper[k])))
        for ring, upper in ((rings[0], False), (rings[-1], True)):
            for j in range(1, sides-1):
                self.tris.append((ring[0], ring[j+1], ring[j]) if upper else (ring[0], ring[j], ring[j+1]))

    def oval(self, center, radii, c, bone, sides=16, levels=8):
        x, y, z = center
        rx, ry, rz = radii
        rows = []
        for i in range(levels+1):
            a = -pi/2 + pi*i/levels
            rows.append((x, y+ry*sin(a), z, rx*max(.002,cos(a)), rz*max(.002,cos(a))))
        self.rings(rows,c,bone,sides)

    def tube(self, points, radius, c, bone, sides=7):
        rings = []
        for i, point in enumerate(points):
            tangent = unit(np.array(points[min(i+1,len(points)-1)]) - points[max(0,i-1)])
            base = unit(np.cross(tangent, (0,0,1) if abs(tangent[2]) < .9 else (1,0,0)))
            other = unit(np.cross(tangent,base))
            r = radius[i] if isinstance(radius,list) else radius
            rings.append([self.vertex(point+r*(cos(TAU*j/sides)*base+sin(TAU*j/sides)*other),c,bone)
                          for j in range(sides)])
        for a,b in zip(rings,rings[1:]):
            for j in range(sides):
                k=(j+1)%sides
                self.tris.extend(((a[j],a[k],b[j]),(a[k],b[k],b[j])))

    def patch(self, points, c, bone):
        # Front-facing cloth and hardware; emit the polygon in either winding.
        verts = [self.vertex(p,c,bone) for p in points]
        reverse = np.cross(np.subtract(points[1],points[0]),np.subtract(points[2],points[0]))[2] > 0
        for i in range(1,len(verts)-1):
            self.tris.append((verts[0],verts[i+1],verts[i]) if reverse else (verts[0],verts[i],verts[i+1]))


def posed_bones(bones, shift, angles):
    matrices = {}
    for bone,(parent,rest) in bones.items():
        local = np.eye(4)
        local[:3,:3] = rotation(angles.get(bone,(0,0,0)))
        local[:3,3] = rest-bones[parent][1] if parent else rest+shift
        matrices[bone] = matrices[parent]@local if parent else local
    return matrices


def textbook(mesh):
    pose_now = posed_bones(mesh.bones,*pose("read",.25))
    left = pose_now["FingersL"][:3,3]
    right = pose_now["FingersR"][:3,3]
    middle = (left+right)*.5 + [0,.012,-.020]
    grip = np.linalg.inv(pose_now["HandL"])
    def point(x,y,z):
        p = middle + [x,y+.30*abs(x)-.40*z,z]
        return (grip@np.append(p,1))[:3]+mesh.bones["HandL"][1]
    for side in (-1,1):
        width = abs(left[0]-right[0])*.56
        for height,margin,tint in [(0,.004,"683e37"),(.006,0,"ded4ad")]:
            corners = [point(x,height,z) for x,z in
                       [(0,-.088-margin),(side*(width+margin),-.088-margin),
                        (side*(width+margin),.086+margin),(0,.086+margin)]]
            indices = [mesh.vertex(p,tint,"HandL") for p in corners]
            for a,b,c in [(0,1,2),(0,2,3)]:
                face = [indices[a],indices[b],indices[c]]
                mesh.tris.append(face)
                mesh.tris.append([mesh.vertex(mesh.vertices[i],tint,"HandL") for i in reversed(face)])
        for line in range(6):
            z = -.058+.019*line
            mesh.tube([point(side*.013,.007,z),point(side*(width-.012-.007*(line%2)),.007,z)],
                      .0017,"756d5f","HandL",4)


def pleated_skirt(mesh):
    # One continuous tube: the turned-under hem is joined to the outer cloth.
    # The waist is pinned; every lower vertex blends adjacent panels across the seam.
    rings = []
    sides = 96
    for y, rx, rz, fullness, tint in [
            (.894,.163,.128,.2,"343d50"), (.735,.217,.155,.78,"343d50"), (.621,.231,.163,1,"343d50"),
            (.557,.242,.170,.90,"343d50"), (.544,.253,.179,1,"434d65"),
            (.550,.252,.178,1,"a09785"), (.556,.252,.178,1,"535e76"),
            (.621,.241,.171,1,"566178"), (.735,.226,.163,.78,"535e76"),
            (.831,.195,.150,.59,"4d586d"), (.909,.177,.134,.23,"434e62"),
            (.950,.166,.123,.035,"353e50"), (*SKIRT_WAIST,0,"394256")]:
        ring = []
        for j in range(sides):
            a = TAU*j/sides
            fold = [1.,.994,.966,.87,.878,.976][j%6]
            depth = 1 - (1-fold)*fullness
            panel = j*SKIRT_PANELS/sides
            k = int(panel)
            u = panel-k
            if y>=SKIRT_RINGS[0][1]:
                follow = np.clip((.939-y)/(.939-SKIRT_RINGS[0][1]),0,1)
                weights = [("Hips",1-follow),(f"Lap{k:02}",follow*(1-u)),
                           (f"Lap{(k+1)%SKIRT_PANELS:02}",follow*u)]
            else:
                upper, lower = SKIRT_RINGS[:2] if y>=SKIRT_RINGS[1][1] else SKIRT_RINGS[1:]
                blend = np.clip((upper[1]-y)/(upper[1]-lower[1]),0,1)
                weights = [(f"{bone}{idx%SKIRT_PANELS:02}",w*t) for bone,w in ((upper[0],1-blend),(lower[0],blend))
                           for idx,t in ((k,1-u),(k+1,u))]
            ring.append(mesh.vertex((rx*depth*sin(a),y,-rz*depth*cos(a)),
                                    color(tint)*(.82+.18*(fold-.90)/.10), weights))
        rings.append(ring)
    for lower, upper in zip(rings, rings[1:]):
        for j in range(sides):
            k = (j+1)%sides
            mesh.tris.extend(((lower[j],upper[j],lower[k]),(lower[k],upper[j],upper[k])))


def rotation(euler):
    x,y,z,w = quaternion(euler)
    return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],
                     [2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],
                     [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])


def student_pose(bones, role, clip, phase):
    shift, angles = pose(clip, phase)
    if clip == "idle":
        rest = 1 if role in ("lin", "xu") else -1
        wave = sin(TAU * phase)
        shift[0] = rest*.007 + wave*.0015
        angles["Hips"] = (.4, rest*1.4, rest*.8)
        angles["Spine"] = (-1 + wave*.55, -rest*.7, -rest*.8)
        for side, sign in (("L", 1), ("R", -1)):
            free = sign == rest
            angles["Arm"+side] = (3.5 if free else .5, sign*1.5, sign*2)
            angles["Elbow"+side] = (11 if free else 6, 0, 0)
            angles["Thigh"+side] = (2 if free else -.8, 0, 0)
            angles["Knee"+side] = (-3.5 if free else -1.3, 0, 0)
    elif clip in {"sit", "sit_down", "stand_up", "ride", "drive", "type"}:
        if clip not in {"drive", "type"}:
            seat = angles["ThighL"][0]/86
            elbow_lift = {"shen": 15, "xu": 20}.get(role, 13)
            for side, sign in (("L", 1), ("R", -1)):
                a, e = angles["Arm"+side], angles["Elbow"+side]
                angles["Arm"+side] = (a[0]+(9 if role == "xu" else 4)*seat, a[1], a[2])
                angles["Elbow"+side] = (e[0]+elbow_lift*seat, e[1], e[2])
                angles["Hand"+side] = (3*seat, sign*60*seat, -sign*3*seat)
        # Keep the ankles on their standing plane while legs of different lengths fold into a seat.
        drops = []
        for side in ("L", "R"):
            hip, knee, ankle = (bones[k+side][1] for k in ("Thigh", "Knee", "Foot"))
            thigh = rotation(angles["Thigh"+side])
            shin = thigh @ rotation(angles["Knee"+side])
            seated_ankle = hip + thigh @ (knee-hip) + shin @ (ankle-knee)
            drops.append(ankle[1]-seated_ankle[1])
        shift[1] = sum(drops)*.5
    if role.startswith("class_") and clip in ("idle", "sit", "sit_down", "stand_up"):
        tilt = angles.get("Head", (0,0,0))
        if role=="class_girl":
            angles["Head"]=(tilt[0]-6.5,tilt[1]+.35,tilt[2]-1.8)
        else:
            angles["Head"]=(tilt[0]-4,tilt[1],tilt[2])
    return shift, angles


def drape(bones, angles, name):
    # Each control samples the two posed legs at its height. Joint translation
    # is baked into the clip so remote avatars need no runtime cloth solver.
    a = TAU*int(name[3:])/SKIRT_PANELS
    n = np.array([sin(a),0,-cos(a)])
    front = tanh(2.8*cos(a))/tanh(2.8)
    legs = [angles.get("Thigh"+s,(0,0,0)) for s in ("L","R")]
    flex = sum(v[0] for v in legs)/2
    rest = bones[name][1]
    thighs, shins = [], []
    for side,angles_at_hip in zip(("L","R"), legs):
        hip = bones["Thigh"+side][1]
        knee = bones["Knee"+side][1]
        ankle = bones["Foot"+side][1]
        leg = rotation(angles_at_hip)
        bent_knee = hip+leg@(knee-hip)
        bent_ankle = bent_knee+leg@rotation(angles.get("Knee"+side,(0,0,0)))@(ankle-knee)
        thighs.append((hip,bent_knee))
        shins.append((bent_knee,bent_ankle))
    # Intersect the actual posed legs with each horizontal cloth station. A
    # bind-length sample misses the forward knee when it rises above the hem.
    y = rest[1] + .83*(.89-rest[1])*(1-min(cos(v[0]*pi/180) for v in legs))
    centers = []
    support = []
    for thigh,shin in zip(thighs,shins):
        top,bottom = thigh if y>=thigh[1][1] else shin
        direction = bottom-top
        fraction = np.clip((y-top[1])/min(-.001,direction[1]),0,1)
        centers.append((top+direction*fraction)[[0,2]])
        slope = np.abs(direction[[0,2]])/max(.12,abs(direction[1]))
        support.append(.078*np.sqrt(1+np.minimum(1.8,slope)**2))
    half = (centers[0]-centers[1])*.5
    middle = (centers[0]+centers[1])*.5
    direction = n[[0,2]]
    spread = np.linalg.norm(half)
    softness = max(.055,spread*.92)
    side_weight = tanh(np.dot(direction,half)/softness)/max(.01,tanh(spread/softness))
    radius = (support[0]*(1+side_weight)+support[1]*(1-side_weight))*.5
    outline = middle + half*side_weight + (radius + [.048,.040])*direction
    swing = min(1,max(max(abs(v[0]),abs(v[2])) for v in legs)/32)
    target = (1-swing)*rest + swing*np.array([outline[0],y,outline[1]])
    lift = np.clip((flex-25)/55,0,1)
    lift = lift*lift*(3-2*lift)
    if name.startswith("Lap"):
        folded = np.array([.243*sin(a),.870+.148*front,-.120-.125*front])
    elif name.startswith("Rim"):
        folded = np.array([.255*sin(a),.864+.149*front,-.244-.226*front])
    else:
        folded = np.array([.251*sin(a),.775+.056*front,-.260-.253*front])
    target = target*(1-lift) + folded*lift
    return target-bones["Hips"][1]


class GLB:
    COMPONENT = {"f": 5126, "B": 5121, "H": 5123}

    def __init__(self):
        self.binary = bytearray()
        self.doc = {"asset": {"version": "2.0", "generator": "WDFZ student cast"},
                    "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [], "meshes": [], "skins": [],
                    "animations": [], "accessors": [], "bufferViews": [],
                    "materials": [{"name":"CampusCloth","pbrMetallicRoughness":{"metallicFactor":0,"roughnessFactor":.83}}]}

    def array(self, values, kind, dtype="f", bounds=False, normalized=False):
        data = np.ascontiguousarray(values, dtype={"f":"<f4","H":"<u2","B":"u1"}[dtype])
        offset = len(self.binary)
        self.binary.extend(data.tobytes())
        self.binary.extend(b"\0" * (-len(self.binary) % 4))
        views = self.doc["bufferViews"]
        acc = {"bufferView": len(views), "componentType": self.COMPONENT[dtype], "count": len(data), "type": kind}
        if bounds:
            acc.update(min=np.atleast_1d(data.min(axis=0)).tolist(),max=np.atleast_1d(data.max(axis=0)).tolist())
        if normalized: acc["normalized"] = True
        views.append({"buffer":0, "byteOffset":offset, "byteLength":data.nbytes})
        self.doc["accessors"].append(acc)
        return len(self.doc["accessors"])-1

    def coloured_surface(self, mesh):
        v=np.asarray(mesh.vertices)
        faces=np.array(mesh.tris)
        cross=np.cross(v[faces[:,1]]-v[faces[:,0]],v[faces[:,2]]-v[faces[:,0]])
        normals=np.zeros_like(v)
        for k in range(3): np.add.at(normals,faces[:,k],cross)
        normals/=np.maximum(1e-12,np.linalg.norm(normals,axis=1))[:,None]
        props={"POSITION":self.array(v,"VEC3",bounds=True),"NORMAL":self.array(normals,"VEC3"),
               "JOINTS_0":self.array(mesh.joints,"VEC4","B"),"WEIGHTS_0":self.array(mesh.weights,"VEC4")}
        rgba=np.column_stack((np.uint16(65535*np.clip(mesh.colors,0,1)),np.full(len(v),65535,dtype=np.uint16)))
        props["COLOR_0"]=self.array(rgba,"VEC4","H",normalized=True)
        return {"attributes":props,"indices":self.array(faces.flatten(),"SCALAR","H"),"material":0}

    def reading_book(self, bones):
        book = Mesh(bones)
        textbook(book)
        node = len(self.doc["nodes"])
        self.doc["nodes"][0]["children"].append(node)
        self.doc["nodes"].append({"name":"ReadingBook","mesh":len(self.doc["meshes"]),"skin":0})
        self.doc["meshes"].append({"name":"ReadingBook","primitives":[self.coloured_surface(book)]})

    def build(self, mesh, clips=CLIPS, student=None):
        names = mesh.names
        nodes = self.doc["nodes"]
        nodes.append({"name":"Student","children":[1,len(names)+1]})
        for name,(parent,position) in mesh.bones.items():
            node={"name":name,"translation":(position-(mesh.bones[parent][1] if parent else 0)).tolist()}
            children=[names.index(b)+1 for b,(p,_) in mesh.bones.items() if p==name]
            if children: node["children"]=children
            nodes.append(node)
        nodes.append({"name":"Uniform","mesh":0,"skin":0})
        binds=[]
        for _,pos in mesh.bones.values():
            matrix=np.eye(4); matrix[:3,3]=-pos
            binds.append(matrix.T.flatten())
        self.doc["skins"].append({"name":"StudentRig","skeleton":1,"joints":list(range(1,len(names)+1)),
                                  "inverseBindMatrices":self.array(binds,"MAT4")})
        self.doc["meshes"].append({"name":"CampusStudent","primitives":[self.coloured_surface(mesh)]})
        cloth_bones = mesh.bones
        cloth_scale = np.ones(3)
        if student is not None and "Lap00" in mesh.bones:
            cloth_scale = student.cloth_scale
            hip = mesh.bones["Hips"][1]
            cloth_bones = {name: (parent, (rest-hip)/cloth_scale + [0, .905, 0])
                           for name, (parent, rest) in mesh.bones.items()}
        for clip,length in clips.items():
            phase=np.linspace(0,1,17)
            times=self.array(phase*length,"SCALAR",bounds=True)
            hold_times=self.array([0,length],"SCALAR",bounds=True)
            samples = ([student_pose(mesh.bones, student.role, clip, t) for t in phase]
                       if student is not None else [pose(clip, t) for t in phase])
            if student is None and "Lap00" in mesh.bones and clip in ("sit","ride","sit_down","stand_up"):
                for shift,angles in samples:
                    seated = angles["ThighL"][0]/86
                    for side in ("L","R"):
                        arm = angles["Arm"+side]
                        elbow = angles["Elbow"+side]
                        angles["Arm"+side]=(arm[0]+9*seated,arm[1],arm[2])
                        angles["Elbow"+side]=(elbow[0]+4*seated,elbow[1],elbow[2])
            if "Lap00" in mesh.bones and clip in ("crouch","search","bandage"):
                for _,angles in samples:
                    for side,sign in (("L",1),("R",-1)):
                        arm = angles["Arm"+side]
                        elbow = angles["Elbow"+side]
                        angles["Arm"+side]=(arm[0]+7,arm[1],arm[2]+sign*13)
                        angles["Elbow"+side]=(elbow[0]+9,elbow[1],elbow[2])
            channels=[]; samplers=[]
            def channel(bone,path,values,kind):
                input_keys=times
                if np.allclose(values,values[0]):
                    input_keys=hold_times
                    values=[values[0],values[-1]]
                channels.append({"sampler":len(samplers),"target":{"node":names.index(bone)+1,"path":path}})
                samplers.append({"input":input_keys,"output":self.array(values,kind),"interpolation":"LINEAR"})
            channel("Hips","translation",[mesh.bones["Hips"][1]+shift for shift,_ in samples],"VEC3")
            for bone in names:
                if bone.startswith("Clavicle") or bone=="Neck": continue
                if bone.startswith(("Lap","Rim","Hem")):
                    cloth=[drape(cloth_bones,rot,bone)*cloth_scale for _,rot in samples]
                    channel(bone,"translation",cloth,"VEC3")
                    continue
                values=[]
                for _,rot in samples:
                    angles=rot.get(bone,(0,0,0))
                    if bone.startswith("Fingers"):
                        angles=(9 if clip in ("walk","idle","sit") else 25,0,0)
                    values.append(quaternion(angles))
                channel(bone,"rotation",values,"VEC4")
            suffix="" if clip in ONE_SHOTS else "_loop"
            self.doc["animations"].append({"name":clip+suffix,"samplers":samplers,"channels":channels})

    def save(self,path):
        self.doc["buffers"]=[{"byteLength":len(self.binary)}]
        raw=json.dumps(self.doc,separators=(",",":")).encode()
        raw+=b" "*(-len(raw)%4)
        size=28+len(raw)+len(self.binary)
        data = (struct.pack("<4sIII4s", b"glTF", 2, size, len(raw), b"JSON") + raw
                + struct.pack("<I4s", len(self.binary), b"BIN\0") + self.binary)
        if path.is_file() and path.read_bytes() == data:
            return
        with NamedTemporaryFile(dir=path.parent, delete=False) as output:
            temporary = Path(output.name)
        try:
            temporary.write_bytes(data)
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def main():
    from student_model import StudentSources, StudentModel, checked_source

    parser=argparse.ArgumentParser(description=__doc__)
    cache = ROOT / "build" / "student-art"
    parser.add_argument("--base", type=Path, default=cache / "hm08.obj")
    parser.add_argument("--asset-pack", type=Path, default=cache / "system-assets.zip")
    parser.add_argument("--out-dir", type=Path, default=ROOT / "assets" / "characters", help="Write the generated Godot GLBs to this directory")
    parser.add_argument("--blend-dir", type=Path, help="Keep editable, rigged Blender projects in this directory")
    parser.add_argument("--roles", nargs="+", choices=[*CAST, "class_boy", "class_girl"])
    args = parser.parse_args()
    checked_source(args.base, SOURCE, SHA256)
    sources = StudentSources(args.base, cache, args.asset_pack)
    out = args.out_dir
    out.mkdir(parents=True, exist_ok=True)
    classroom = GLB()
    roles = args.roles or [*CAST, "class_boy", "class_girl"]
    # The runtime alternates the two static pupils by mesh index for each seat.
    pupils = ("class_boy", "class_girl")
    roles = [role for role in roles if role not in pupils] + [role for role in pupils if role in roles]
    for role in roles:
        parent = {"class_boy": "lin", "class_girl": "qiao"}.get(role, role)
        mesh = Mesh(skeleton(CAST[parent][-2], skirt=role=="xu"))
        student = StudentModel(sources, role, mesh, cache, editable=args.blend_dir is not None)
        skirt = None
        if role == "xu":
            skirt = Mesh(mesh.bones)
            pleated_skirt(skirt)
        model = GLB()
        clips = {c:CLIPS[c] for c in ("read","speak")} if role=="teacher" else CLIPS
        model.build(mesh, clips, student=student)
        student.apply(model, skirt)
        if role == "teacher":
            model.reading_book(mesh.bones)
        if role.startswith("class_"):
            from student_extras import seated_mesh
            seated_mesh(classroom, model, mesh, role, student.groom)
        model.save(out/(role+".glb"))
        if args.blend_dir:
            from student_blender import save_actor_project
            save_actor_project(student,out/(role+".glb"),args.blend_dir)
        student.sculpt_workspace.cleanup()
        primitives = model.doc["meshes"][0]["primitives"]
        vertices = sum(model.doc["accessors"][p["attributes"]["POSITION"]]["count"] for p in primitives)
        triangles = sum(model.doc["accessors"][p["indices"]]["count"] // 3 for p in primitives)
        print(f"{role}: {vertices} vertices, {triangles} triangles, {len(mesh.bones)} bones, {len(clips)} clips")

    sources.pack.close()
    classroom.doc.pop("animations")
    classroom.doc.pop("skins")
    if {"class_boy", "class_girl"}.issubset(roles):
        classroom.save(out/"classmates.glb")


if __name__=="__main__":
    main()
