"""Articulated otherworld cast. Dimensions are in metres; -Z is the face direction."""

from math import sin, cos, pi
import numpy as np
from PIL import Image, ImageOps
from scipy.spatial import cKDTree

from student_cast import Mesh, color, skeleton
from student_model import Proxy, StudentModel, rig_bone, textured_primitive, image_material
from student_rig import fit_student_rig
from otherworld_materials import skin, garment, wool, gauze

HEIGHT = {
    "patroller": 1.83,
    "roam": 1.80,
    "corridor": 1.77,
    "teacher": 1.76,
    "person": 1.68,
    "sit": 1.68,
    "perimeter": 1.78,
    "mouthless": 1.68,
    "wide": 1.68,
    "offset": 1.68,
}
HEADS = ("mouthless", "wide", "offset")
SCHOOL = ("person", "sit")
RNG_SEED = dict(
    patroller=42,
    roam=19,
    corridor=31,
    teacher=17,
    person=13,
    sit=13,
    perimeter=16,
    mouthless=37,
    wide=37,
    offset=37,
)


def primitive(glb, destination, points, uv, polygons, joints, weights, material):
    textured_primitive(glb, points, uv, polygons, joints, weights, material)
    if destination is not None:
        obj = glb.doc["meshes"][0]["primitives"].pop()
        destination.append(obj)


class Entity:
    joint = StudentModel.joint
    head_points = StudentModel.head_points
    bind = StudentModel.bind

    def __init__(self, sources, role):
        self.role = role
        self.sources = sources
        self.mesh = Mesh(skeleton(1.0))
        self.rng = np.random.default_rng(RNG_SEED[role])
        self.female = role in SCHOOL + HEADS
        sex = "female" if self.female else "male"
        young = sources.shapes[sex + "-young"]
        child = sources.shapes[sex + "-child"]
        self.body = (
            young.copy()
            if not self.female
            else child + (young - child) * (0.46 if role in SCHOOL else 0.60)
        )
        # Distinct cheek, brow and jaw forms cut into the neutral anatomical surface.
        base = sources.base
        x, y, z = base.vertices.T
        front = np.clip((z - 0.70) / 0.55, 0, 1)
        orbit = np.exp(-(((abs(x) - 0.30) / 0.24) ** 2) - ((y - 7.23) / 0.18) ** 2) * front
        cheeks = np.exp(-(((abs(x) - 0.54) / 0.21) ** 2) - ((y - 6.73) / 0.32) ** 2) * front
        brow = np.exp(-(((abs(x) - 0.26) / 0.23) ** 2) - ((y - 7.43) / 0.12) ** 2) * front
        lip = np.exp(-((x / 0.37) ** 4) - ((y - 6.56) / 0.19) ** 2) * front
        self.body[:, 2] -= (0.032 if self.female else 0.072) * orbit + 0.108 * cheeks
        self.body[:, 1] -= (
            brow * (0.085 if role != "corridor" else 0.024) * (1.08 - np.clip(abs(x), 0, 0.6))
        )
        self.body[:, 1] += 0.05 * lip * np.clip(x / 0.25, -1, 1)
        self.body[:, 0] *= 1 - 0.043 * cheeks
        if role == "offset":
            self.body[:, 1] += 0.047 * orbit * (x > 0)
        self.frames, _ = fit_student_rig(self.mesh, base, self.body, "qiao" if self.female else "lin", 1.0)
        self.influences = np.zeros((len(self.body), len(self.mesh.names)))
        for name, rows in sources.weights.items():
            e = np.asarray(rows)
            self.influences[e[:, 0].astype(int), self.mesh.names.index(rig_bone(name))] += e[:, 1]
        hair = (
            "ponytail01"
            if self.female
            else (
                "short02"
                if role == "teacher"
                else "short02" if role in ("patroller", "perimeter") else "short04"
            )
        )
        self.hair = Proxy(sources, "hair", hair, self.body)
        self.shoe = Proxy(
            sources, "clothes", "shoes05" if self.female or role == "perimeter" else "shoes04", self.body
        )
        top = (
            "male_elegantsuit01"
            if role in HEADS
            else (
                "male_casualsuit02"
                if self.female or role == "perimeter"
                else (
                    "male_elegantsuit01"
                    if role in ("roam", "patroller")
                    else "male_casualsuit05" if role == "teacher" else "male_casualsuit01"
                )
            )
        )
        self.clothes = Proxy(sources, "clothes", top, self.body)
        sole = self.bound(self.shoe)[0][:, 1].min()
        crown = self.head_points(self.hair.points)[:, 1].max()
        self.factor = HEIGHT[role] / (crown - sole)
        for frame in self.frames:
            frame[1, 3] -= sole
            frame *= self.factor
        for name, (parent, position) in self.mesh.bones.items():
            self.mesh.bones[name] = (parent, (position - [0, sole, 0]) * self.factor)
        self.pivot = self.mesh.bones["Head"][1]
        self.world, self.joints, self.blend = self.bind(self.body, self.influences)
        self.headworld = self.head_points(self.body)
        self.eye = self.head_points(np.array([self.joint("l-eye"), self.joint("r-eye")])).mean(0)
        self.eye_x = abs(self.head_points(np.array([self.joint("l-eye")]))[0, 0])
        body_ids = np.unique([p[0] for face in base.groups["body"] for p in face])
        head_ids = body_ids[(y[body_ids] > 5.65) & (z[body_ids] > 0.75) & (abs(x[body_ids]) < 1.08)]
        self.face_tree = cKDTree(self.headworld[head_ids, :2])
        self.front_points = self.headworld[head_ids]
        mouth_idx = body_ids[np.argmin(((base.vertices[body_ids] - [0, 6.58, 1.55]) ** 2).sum(axis=1))]
        self.mouth = self.headworld[mouth_idx].copy()
        self.mouth[0] = 0
        self.head_mesh = Mesh({"Head": (None, np.zeros(3))})
        self.teeth = Mesh(self.head_mesh.bones)
        self.mouth_surfaces = []
        self.face_surfaces = []
        self.eyes = []
        self.eye_trim = [Mesh(self.head_mesh.bones), Mesh(self.head_mesh.bones)]
        self.groom_mesh = Mesh(self.head_mesh.bones)
        self.wrap = []

    def depth(self, x, y):
        dist, ids = self.face_tree.query([x, y], k=6)
        return np.average(self.front_points[ids, 2], weights=1 / (dist + 0.0005) ** 2)

    def bound(self, asset):
        influence = np.einsum("vi,vij->vj", asset.weights, self.influences[asset.refs])
        return self.bind(asset.points, influence)

    def articulated(self, glb, target, world, uv, polys, mat):
        pos = world - self.pivot
        joints = np.zeros((len(pos), 4), int)
        weights = np.zeros((len(pos), 4))
        weights[:, 0] = 1
        if self.role in HEADS:
            # The lower lip follows the mandible, with a soft falloff into the cheeks. Teeth have
            # independent fixed/lower strips below. Eyes and hair are always rigid to the skull.
            jaw = np.clip((self.mouth[1] + 0.002 - world[:, 1]) / 0.027, 0, 1) * np.clip(
                (-0.013 - world[:, 2]) / 0.06, 0, 1
            )
            if target is self.mouth_surfaces:
                joints[:, 1] = 1
                weights[:, 1] = jaw
                weights[:, 0] = 1 - jaw
        primitive(glb, self.face_surfaces, pos, uv, polys, joints, weights, mat)

    def flesh(self, glb):
        base = self.sources.base
        head = []
        extremities = []
        for poly in base.groups["body"]:
            ids = [i for i, _ in poly]
            p = base.vertices[ids].mean(0)
            if self.role in HEADS and p[1] > 4.38 and abs(p[0]) < (0.87 if p[1] < 5.69 else 1.10):
                head.append(poly)
            elif self.role not in HEADS and p[1] > 5.67 and abs(p[0]) < 1.10:
                head.append(poly)
            elif self.role not in HEADS and (p[1] > 4.46 and abs(p[0]) < 0.96 or abs(p[0]) > 4.36):
                extremities.append(poly)
        mat = skin(
            glb,
            self.sources,
            self.role,
            self.female,
            self.headworld,
            head + extremities,
            self.eye,
            self.mouth,
        )
        points = self.headworld.copy()
        # Replace the relief of the concealed features with a broken, continuous shell.
        if self.role in ("corridor", "mouthless"):
            ey = self.eye[1]
            xx, yy, zz = points.T.copy()
            dx = xx / 0.075
            full = self.role == "corridor"
            inside = (
                np.clip((1 - dx**2) * 6, 0, 1)
                * np.clip((yy - (ey - 0.126 if full else self.mouth[1] - 0.038)) / 0.018, 0, 1)
                * np.clip(((ey + 0.048 if full else self.mouth[1] + 0.027) - yy) / 0.017, 0, 1)
                * np.clip((-zz - 0.066) / 0.023, 0, 1)
            )
            if not full:
                inside = (
                    np.clip((1 - (xx / 0.066) ** 2) * 5, 0, 1)
                    * np.clip((yy - (ey - 0.130)) / 0.016, 0, 1)
                    * np.clip(((ey - 0.024) - yy) / 0.014, 0, 1)
                    * np.clip((-zz - 0.061) / 0.020, 0, 1)
                )
            outer = self.depth(0, ey + 0.026) if full else self.depth(0, ey - 0.068) - 0.004
            surf = outer + 0.047 * dx**2 + 0.019 * ((yy - ey + 0.022) / 0.14) ** 2
            points[:, 2] = zz * (1 - inside) + surf * inside
        if self.role == "wide":
            # The native mouth is closed. Make an actual opening below the lip edges so opening
            # the mandible reveals the oral cavity instead of the underside of the closed lip.
            keep = []
            for polygon in head:
                x, y, z = points[[v for v, _ in polygon]].mean(0)
                u = x / (0.042 * self.factor)
                seam = self.mouth[1] + (0.016 * u * u - 0.006 * u) * self.factor
                if (
                    abs(u) > 1
                    or abs(y - seam) > 0.010 * self.factor * np.sqrt(max(0, 1 - u * u))
                    or z > self.eye[2] + 0.011
                ):
                    keep.append(polygon)
            head = keep
        self.articulated(glb, self.mouth_surfaces, points, base.uv, head, mat)
        if extremities:
            primitive(glb, None, self.world, base.uv, extremities, self.joints, self.blend, mat)

    def hair_and_eyes(self, glb):
        hair = self.hair
        r = self.role
        im = self.sources.image(hair.prefix + "_diffuse.png", 512).convert("RGBA")
        ramp = ImageOps.colorize(ImageOps.grayscale(im), "#0e1013", "#817c73", "#302f2e", midpoint=117)
        ramp.putalpha(im.getchannel("A"))
        # Loose fibre highlights follow the source strand atlas. Preserve the alpha mask in the fringe.
        grey = ImageOps.grayscale(im)
        med = int(np.clip(np.median(np.array(grey)[np.array(im.getchannel("A")) > 170]), 18, 220))
        ramp = ImageOps.colorize(grey, "#101316", "#716b62", "#303132", midpoint=med)
        ramp.putalpha(im.getchannel("A"))
        mat = image_material(glb, "Damp hair strands", ramp, 0.83, cutoff=0.38)
        self.articulated(glb, None, self.head_points(hair.points), hair.uv, hair.faces, mat)
        self.hair_surface = self.face_surfaces[-1]
        if r == "corridor":
            return
        eye = Proxy(self.sources, "eyes", "high-poly", self.body)
        img = self.sources.image("eyes/materials/brown_eye.png", 256).convert("RGBA")
        alpha = np.asarray(img.getchannel("A"))
        polys = []
        for poly in eye.faces:
            u, v = np.clip(
                (eye.uv[[vt for _, vt in poly]].mean(0) * (img.width - 1)).astype(int), 0, img.width - 1
            )
            if alpha[v, u] > 127:
                polys.append(poly)
        src = np.array(img.convert("L"), float) / 255
        cloudy = r in ("person", "sit", "perimeter", "mouthless", "wide", "offset")
        eyes = self.head_points(eye.points)
        for pos in (False, True):
            side = [p for p in polys if (eyes[p[0][0], 0] > 0) == pos]
            saturation = 0.63 if cloudy and (r != "perimeter" or pos) else 0.12
            grey = src * (1 - saturation) + (0.43 + src * 0.24) * saturation
            if r == "roam":
                grey *= 0.69
            matte = Image.fromarray(np.uint8(np.clip(grey[:, :, None] * [193, 192, 178], 0, 255)))
            eid = image_material(
                glb, "Opaque cloudy cornea" if saturation > 0.5 else "Sunken iris", matte, 0.22
            )
            pts = eyes.copy()
            if r == "offset" and pos:
                ids = np.unique([v for poly in side for v, _ in poly])
                centre = pts[ids].mean(0)
                rot = 0.36
                v = pts[ids] - centre
                pts[ids, 0] = centre[0] + v[:, 0] * cos(rot) + v[:, 2] * sin(rot)
                pts[ids, 2] = centre[2] - v[:, 0] * sin(rot) + v[:, 2] * cos(rot)
            self.articulated(glb, None, pts, eye.uv, side, eid)
            self.eyes.append(self.face_surfaces[-1])
            ids = np.unique([v for poly in side for v, _ in poly])
            front = pts[ids[np.argmin(pts[ids, 2])]].copy()
            if r in SCHOOL:
                front[0] += 0.0025 * self.factor
            elif r == "offset" and pos:
                front[0] += 0.0053 * self.factor
            # The iris sits on the cornea; its raised limbus disappears naturally behind either lid.
            radius = (0.0047 if r == "roam" else 0.0051) * self.factor
            p = front - self.pivot + np.array([0, 0, -0.0005]) * self.factor
            self.eye_trim[int(pos)].oval(
                p,
                (radius, radius, 0.00115 * self.factor),
                "9d9e91" if saturation > 0.5 else "48483f",
                "Head",
                20,
                6,
            )
            self.eye_trim[int(pos)].oval(
                p + [0.0005 if r == "offset" else 0, 0.0001, -0.0011 * self.factor],
                (radius * 0.40, radius * 0.47, 0.00030 * self.factor),
                "6a695f" if saturation > 0.5 else "272926",
                "Head",
                14,
                4,
            )
            self.eye_trim[int(pos)].oval(
                p + [0.001, 0.0014, -0.0014], (0.00065, 0.00055, 0.00024), "c3c5b6", "Head", 8, 4
            )

    def bodice(self, glb):
        g = self.clothes
        w, j, b = self.bound(g)
        idx = garment(glb, self.sources, g, "teacher", w / self.factor)
        keep = [p for p in g.faces if w[[v for v, _ in p], 1].mean() > self.pivot[1] - 0.33]
        parts = []
        primitive(glb, parts, w - self.pivot, g.uv, keep, j, b, idx)
        for s in parts:
            a = s["attributes"]
            a.pop("JOINTS_0", None)
            a.pop("WEIGHTS_0", None)
        return parts

    def wardrobe(self, glb):
        r = self.role
        g = self.clothes
        w, j, b = self.bound(g)
        if hasattr(self, "overcoat"):
            a, z, tri, uv = self.overcoat
            m = self.mesh
            idx = wool(glb, r)
            polys = [[(int(i), int(i)) for i in face] for face in tri]
            primitive(
                glb,
                None,
                np.array(m.vertices[a:z]),
                uv,
                polys,
                np.array(m.joints[a:z]),
                np.array(m.weights[a:z]),
                idx,
            )
        mat = garment(glb, self.sources, g, r, w / self.factor)
        primitive(glb, None, w, g.uv, g.faces, j, b, mat)
        shoe = self.shoe
        w, j, b = self.bound(shoe)
        img = self.sources.image(shoe.prefix + "_diffuse.png", 256).convert("L")
        tone = ("#37393a", "#a7a59a") if self.female or r == "perimeter" else ("#191a1c", "#585854")
        shoe_mat = image_material(glb, "Scuffed soles and uppers", ImageOps.colorize(img, *tone), 0.74)
        primitive(glb, None, w, shoe.uv, shoe.faces, j, b, shoe_mat)

    def tailoring(self):
        r = self.role
        m = self.mesh
        k = self.factor
        b = "Chest"
        # Sample the actual front of the jacket instead of floating badges or piping in front of it.
        g = self.clothes
        w, _, _ = self.bound(g)
        f = w[(w[:, 2] < -0.01) & (np.abs(w[:, 0]) < 0.21 * k)] / k
        ftree = cKDTree(f[:, :2])

        def front(x, y):
            dist, ids = ftree.query([x, y], k=6)
            return np.average(f[ids, 2], weights=1 / (dist + 0.001) ** 2) - 0.0023

        def line(points, width, tone, bone=b):
            m.tube(
                [np.array([x, y, front(x, y) - add]) * k for x, y, add in points], width * k, tone, bone, 6
            )

        def panel(points, tone, bone=b):
            m.patch([np.array([x, y, front(x, y) - add]) * k for x, y, add in points], tone, bone)

        # One connected outer silhouette, a centre opening, side seams, shaped lapels and a rear vent.
        if r in ("roam", "patroller"):
            hem = 0.27 if r == "patroller" else 0.57
            tones = ["343438", "414140", "353536", "3b3c3b"]
            N = 72
            heights = [hem, hem + 0.026, hem + 0.10, 0.79, 0.93, 1.07, 1.20, 1.31, 1.385, 1.416]
            widths = [0.241, 0.241, 0.238, 0.225, 0.216, 0.196, 0.201, 0.212, 0.210, 0.108]
            depths = [0.178, 0.178, 0.181, 0.181, 0.181, 0.179, 0.176, 0.156, 0.131, 0.080]
            back = [0.010, 0.010, 0.009, 0.008, 0.006, 0.006, 0.007, 0.009, 0.004, -0.003]
            knots = np.linspace(0, 2 * pi, N + 1)
            rag = self.rng.normal(0, 0.004, len(knots))
            patrol = r == "patroller"
            layers = []
            coat_tris = []
            coat_uv = []
            offset = len(m.vertices)
            for n, (y, rx, rz, z0) in enumerate(zip(heights, widths, depths, back)):
                layer = []
                for j, ang in enumerate(knots):
                    opening = (0.072 if n < 4 else 0.025 if n < 7 else 0.09) + (0.2 if n >= 8 else 0)
                    a = opening + ang * (1 - opening / pi)
                    pleat = (0.004 + 0.004 * (n < 4)) * sin(11 * a + 2 * y) + 0.003 * sin(19 * a - 0.4)
                    xx = (rx + pleat) * np.sign(sin(a)) * abs(sin(a)) ** 0.79
                    zz = z0 - (rz + pleat) * np.sign(cos(a)) * abs(cos(a)) ** 0.79
                    coat_uv.append([j / N, 1 - (y - hem) / (1.416 - hem)])
                    yy = y + (rag[j] * (1 if n == 0 else 0.25 if n == 1 else 0))
                    if n == 0:
                        yy += 0.055 * max(0, 1 - abs(j - N / 2) / 2)
                    bone = "Chest" if n > 5 else "Spine" if n == 5 else "Hips"
                    shade = (
                        0.89 + 0.10 * sin(11 * a + 2 * y) + 0.06 * cos(17 * a) + self.rng.normal(0, 0.023)
                    )
                    base = color("393a3a" if patrol else "40413d")
                    layer.append(m.vertex(np.array([xx, yy, zz]) * k, base * shade, bone))
                layers.append(layer)
            for low, high in zip(layers, layers[1:]):
                for j in range(N):
                    coat_tris.extend(((low[j], high[j], low[j + 1]), (low[j + 1], high[j], high[j + 1])))
            self.overcoat = (offset, len(m.vertices), np.array(coat_tris) - offset, np.asarray(coat_uv))
            old_front = front

            def front(x, y):
                radius = np.interp(y, heights, widths)
                z0 = np.interp(y, heights, back)
                rz = np.interp(y, heights, depths)
                shell = z0 - rz * max(0, 1 - (abs(x) / radius) ** 2.52) ** (1 / 2.52) - 0.005
                return min(shell, old_front(x, y))

            for side in (-1, 1):
                points = [
                    (side * 0.056, 1.44, 0.003),
                    (side * 0.152, 1.398, 0.007),
                    (side * 0.102, 1.35, 0.009),
                    (side * 0.123, 1.337, 0.009),
                    (side * 0.038, 1.177, 0.008),
                    (side * 0.049, 1.337, 0.009),
                ]
                panel(points, "4a4948" if patrol else "4a4a45")
                line([points[1], points[2], points[3], points[4]], 0.0014, "706f67")
                line([(side * 0.112, 1.055, 0.009), (side * 0.172, 1.079, 0.007)], 0.004, "27292a", "Spine")
            for sign in (-1, 1):
                x = sign * (0.166 if sign < 0 else 0.122)
                y = 1.388 if sign < 0 else 1.057
                edge = []
                for a in np.linspace(0, 2 * pi, 12, endpoint=False):
                    rad = self.rng.uniform(0.64, 1.15)
                    edge.append((x + 0.014 * rad * cos(a), y + 0.012 * rad * sin(a), 0.011))
                panel(edge, "79746b")
                panel(
                    [(x + (ax - x) * 0.70, y + (ay - y) * 0.74, zz + 0.001) for ax, ay, zz in edge],
                    "4c4a44",
                )
                for j in range(9):
                    x1, y1, z1 = edge[j]
                    line(
                        [
                            (x1, y1, z1 + 0.001),
                            (x1 + sign * 0.001, y1 - self.rng.uniform(0.003, 0.010), z1 + 0.002),
                        ],
                        0.00069,
                        "98917f",
                    )
            for i in range(4):
                y = 1.23 - 0.069 * i
                x = 0.020
                m.oval(
                    np.array([x, y, front(x, y) - 0.016]) * k,
                    np.array([0.007, 0.007, 0.003]) * k,
                    "272828",
                    b,
                    10,
                    4,
                )
            # Damaged wool at the hem, cuffs and shoulder. Each dangling fibre has its own length and tilt.
            for z in range(86 if patrol else 51):
                j = self.rng.integers(0, N)
                from_p = np.asarray(m.vertices[layers[0][j]])
                length = self.rng.uniform(0.003, 0.021) * k
                m.tube(
                    [
                        from_p,
                        from_p + [self.rng.uniform(-0.003, 0.003), -length * 0.6, 0.001],
                        from_p + [0.002, -length, 0.002],
                    ],
                    [0.0010 * k, 0.00068 * k, 0.00024 * k],
                    tones[z % 4],
                    "Hips",
                    4,
                )
            if patrol:
                line(
                    [
                        (-0.056, 1.435, 0.015),
                        (-0.046, 1.333, 0.017),
                        (-0.014, 1.23, 0.021),
                        (0.017, 1.221, 0.021),
                        (0.059, 1.427, 0.014),
                    ],
                    0.0036,
                    "535857",
                )
                panel(
                    [
                        (-0.022, 1.225, 0.023),
                        (0.024, 1.227, 0.023),
                        (0.025, 1.154, 0.024),
                        (-0.021, 1.153, 0.024),
                    ],
                    "666b65",
                )
                panel(
                    [
                        (-0.019, 1.215, 0.025),
                        (0.021, 1.217, 0.025),
                        (0.021, 1.162, 0.025),
                        (-0.018, 1.16, 0.025),
                    ],
                    "9a9b8e",
                )
                panel(
                    [
                        (-0.013, 1.204, 0.028),
                        (0.003, 1.205, 0.028),
                        (0.003, 1.187, 0.028),
                        (-0.013, 1.186, 0.028),
                    ],
                    "525957",
                )
                for j in range(3):
                    line(
                        [(-0.011, 1.181 - j * 0.005, 0.028), (0.013, 1.182 - j * 0.005, 0.028)],
                        0.0008,
                        "56595a",
                    )
        elif r in SCHOOL + ("perimeter",):
            line(
                [(0, y, 0.003) for y in np.linspace(0.9, 1.421, 18)],
                0.0030,
                "acaaa0" if r != "perimeter" else "737973",
            )
            panel(
                [
                    (-0.012, 1.415, 0.006),
                    (0.008, 1.415, 0.006),
                    (0.008, 1.397, 0.006),
                    (-0.012, 1.397, 0.006),
                ],
                "737973",
            )
            for s in (-1, 1):
                line([(s * 0.102, 1.04, 0.002), (s * 0.143, 0.976, 0.001)], 0.003, "414951", "Spine")
                for j in range(3):
                    line(
                        [(s * 0.153, 0.918 + j * 0.005, 0.003), (s * 0.035, 0.914 + j * 0.005, 0.003)],
                        0.001,
                        "5a6161",
                        "Spine",
                    )
        elif r in ("teacher", "corridor"):
            for s in (-1, 1):
                panel(
                    [
                        (s * 0.073, 1.428, 0.003),
                        (s * 0.019, 1.419, 0.003),
                        (s * 0.008, 1.372, 0.005),
                        (s * 0.041, 1.384, 0.005),
                    ],
                    "a19d8f",
                )
                line(
                    [(s * 0.091, 1.407, 0.006), (s * 0.054, 1.324, 0.01), (0, 1.222, 0.013)],
                    0.005,
                    "454747",
                )
            if r == "teacher":
                panel(
                    [
                        (-0.01, 1.393, 0.012),
                        (0.011, 1.393, 0.012),
                        (0.016, 1.292, 0.014),
                        (0.002, 1.261, 0.015),
                        (-0.012, 1.285, 0.014),
                    ],
                    "393b38",
                )
            for j in range(4):
                y = 1.217 - j * 0.072
                m.oval(
                    np.array([0.004, y, front(0.004, y) - 0.006]) * k,
                    np.array([0.004, 0.004, 0.002]) * k,
                    "686861",
                    b,
                    9,
                    4,
                )
        # Every full-body file keeps one indexed, skinned details surface, even on the simplest pose.

    def facial_details(self):
        r = self.role
        m = self.head_mesh
        k = self.factor
        bone = "Head"
        eye = self.eye
        left = self.eye_x
        mouth = self.mouth

        def point(x, y, bias=0):
            return np.array([x, y, self.depth(x, y) - bias]) - self.pivot

        def stroke(coords, width, tone, to=m):
            to.tube(coords, width, tone, bone, 6)

        # Footprint of the anatomical mouth, following the convex cheek plane at every sample.
        self.lip_shape = None
        if r not in ("corridor", "mouthless"):
            width, arch, cant = {
                "roam": (0.044, 0.013, -0.012),
                "wide": (0.043, 0.010, -0.008),
                "teacher": (0.025, -0.004, 0.006),
                "perimeter": (0.029, -0.001, -0.006),
                "patroller": (0.021, -0.002, 0.000),
                "offset": (0.029, -0.001, 0.002),
            }.get(r, (0.031, 0.001, -0.004))
            self.lip_shape = [width, arch, cant]
            width *= k

            def lip(x):
                u = x / width
                return mouth[1] + k * (arch * u * u + cant * u)

            if r == "wide":
                cavity = []
                for x in np.linspace(-width * 0.94, width * 0.94, 29):
                    arc = max(0.04, 1 - (x / width) ** 2) ** 0.55
                    cavity.append(
                        [
                            m.vertex(
                                point(x, lip(x) + y * arc * k, -(0.004 + 0.003 * arc) * k), "35292b", bone
                            )
                            for y in (-0.014, -0.004, 0.004, 0.014)
                        ]
                    )
                for a, b in zip(cavity, cavity[1:]):
                    for j in range(3):
                        m.tris.extend(((a[j], a[j + 1], b[j]), (a[j + 1], b[j + 1], b[j])))
            xs = np.linspace(-width, width, 30)
            slots = []
            for x in xs:
                dy = (
                    (0.008 if r in ("wide", "roam") else 0.0059 if r in SCHOOL or r == "offset" else 0.0039)
                    * k
                    * max(0.05, 1 - (x / width) ** 2)
                )
                p = point(x, lip(x), 0.0023 * k)
                slots.append(
                    (m.vertex(p + [0, -dy, 0], "362e2d", bone), m.vertex(p + [0, dy, 0], "372d2c", bone))
                )
            for a, b in zip(slots, slots[1:]):
                m.tris.extend(((a[0], a[1], b[0]), (a[1], b[1], b[0])))
            stroke(
                [point(x, lip(x) + 0.0040 * k * (1 - (x / width) ** 2), 0.0030 * k) for x in xs],
                0.00115 * k,
                "655653" if r != "roam" else "48403a",
            )
            for i, x in enumerate(np.linspace(-width * 0.76, width * 0.76, 10)):
                h = ((0.0047 if r in SCHOOL + ("wide", "roam") else 0.0032) + 0.00075 * cos(i * 2)) * k
                w = width * 0.080
                p = point(x, lip(x) + h * 0.72, 0.0036 * k)
                shade = "b2a681" if r == "roam" else ["c1bdb1", "bbb5a4", "c7c4b8"][i % 3]
                profile = [
                    (-w * 0.9, h * 0.45),
                    (w, h * 0.47),
                    (w * 0.91, -h * 0.55),
                    (w * 0.56, -h),
                    (-w * 0.72, -h * 0.89),
                    (-w, -h * 0.31),
                ]
                self.teeth.patch(
                    [p + [xx, yy, -0.00038 * k * (1 - abs(xx) / w)] for xx, yy in profile], shade, bone
                )
            if r in ("wide", "roam"):
                for i in range(3):
                    x = (-0.016 + 0.012 * i) * k
                    p = point(x, lip(x) - 0.004 * k, 0.006 * k)
                    tail = self.rng.uniform(0.008, 0.017) * k
                    stroke(
                        [p, p + [0.0005, -tail * 0.6, 0.0005], p + [0.001, -tail, 0.002]],
                        [0.00055 * k, 0.00027 * k, 0.00036 * k],
                        "9c9685",
                    )
        if r == "teacher":
            for sign in (-1, 1):
                ring = []
                for a in np.linspace(0, 2 * pi, 38):
                    xx = sign * left + np.sign(cos(a)) * abs(cos(a)) ** 0.75 * 0.027 * k
                    yy = eye[1] - 0.002 * k + np.sign(sin(a)) * abs(sin(a)) ** 0.84 * 0.015 * k + xx * 0.095
                    ring.append(point(xx, yy, 0.010 * k))
                stroke(ring, 0.00155 * k, "827f72")
                out = sign * (left + 0.026 * k)
                stroke(
                    [
                        point(out, eye[1] + 0.004 * k + out * 0.095, 0.011 * k),
                        np.array([sign * 0.074 * k, eye[1] + 0.005 * k, self.eye[2] + 0.017 * k])
                        - self.pivot,
                        np.array([sign * 0.075 * k, eye[1] - 0.007 * k, self.eye[2] + 0.067 * k])
                        - self.pivot,
                    ],
                    0.0014 * k,
                    "7d796a",
                )
            stroke(
                [
                    point(-0.008 * k, eye[1] + 0.003 * k, 0.012 * k),
                    point(0, eye[1] + 0.006 * k, 0.007 * k),
                    point(0.008 * k, eye[1] + 0.004 * k, 0.012 * k),
                ],
                0.00145 * k,
                "a09d89",
            )
        if r == "patroller":
            # Gauze turns around the jaw, never over the brow. Its front follows the sculpted nose,
            # chin and cheek, while the opposite side continues across the nape under the hair.
            for j in range(10):
                N = 76
                rows = []
                uv = []
                quads = []
                offset = len(m.vertices)
                for row in (0, 1, 2):
                    ids = []
                    for idx, a in enumerate(np.linspace(-pi, pi, N + 1)):
                        width = (0.048 + 0.0036 * j) * k
                        xx = width * sin(a)
                        yy = (
                            mouth[1]
                            + (-0.044 + j * 0.0093 + row * 0.0078) * k
                            + (0.020 * sin(a + j * 0.76) + 0.005 * cos(a * 3 + j * 0.29)) * k
                        )
                        uv.append([idx / N, (j + row * 0.6) / 11.0])
                        # The narrow mouth tear shows teeth only in a small offset section.
                        gap = np.exp(-(((a + 0.18) / 0.39) ** 2))
                        yy += gap * (0.004 if j >= 5 else -0.004) * k
                        zz = self.eye[2] + 0.064 * k - 0.106 * k * cos(a)
                        if cos(a) > 0:
                            cover = np.clip(cos(a) * 4, 0, 1)
                            zz = min(
                                zz, self.depth(xx, yy) - (0.0070 + 0.00055 * j + row * 0.0007) * k
                            ) * cover + zz * (1 - cover)
                        grain = 0.72 + 0.19 * cos(16 * a + 0.6 * j) + self.rng.uniform(0.01, 0.19)
                        ids.append(
                            m.vertex(
                                np.array([xx, yy, zz]) - self.pivot,
                                color(["68675f", "737069", "545651"][j % 3]) * grain,
                                bone,
                            )
                        )
                    rows.append(ids)
                for lo, hi in zip(rows, rows[1:]):
                    for q in range(N):
                        corners = (lo[q], hi[q], hi[q + 1], lo[q + 1])
                        middle = np.mean([m.vertices[i] for i in corners], 0) + self.pivot
                        cut = ((middle[0] + 0.007 * k) / (0.024 * k)) ** 2 + (
                            (middle[1] - mouth[1]) / (0.0068 * k)
                        ) ** 2 < 1 and middle[2] < self.eye[2]
                        if not cut:
                            quads.append([(i - offset, i - offset) for i in corners])
                self.wrap.append((np.asarray(m.vertices[offset:]), np.asarray(uv), quads))
                for q in range(10 + j * 2):
                    idx = self.rng.integers(15, N - 14)
                    p = np.asarray(m.vertices[rows[0][idx]])
                    d = self.rng.uniform(0.002, 0.011) * k
                    stroke(
                        [p, p + [0.002, -d * 0.6, -0.001], p + [0.003, -d, 0.001]],
                        [0.00073, 0.00049, 0.00012],
                        ["8c8877", "625e53", "767569"][q % 3],
                    )
        if r == "corridor":
            for i in range(6):
                x = (-0.039 + 0.014 * i) * k
                y = eye[1] + (0.023 + 0.008 * sin(i * 1.7)) * k
                # A ribbon of lifted ash casts a tiny shadow across the smooth mask.
                p = point(x, y, 0.003 * k)
                q = point(x + 0.011 * k, y + 0.005 * k, 0.005 * k)
                z = point(x + 0.014 * k, y - 0.006 * k, 0.004 * k)
                m.patch(
                    [p, q, z, point(x + 0.006 * k, y - 0.011 * k, 0.003 * k)],
                    "565550" if i % 2 else "424743",
                    bone,
                )
        self.groom()
        if r != "corridor":
            for sign in (-1, 1):
                for i in range(92):
                    t = self.rng.random()
                    x = sign * (0.010 + 0.049 * t) * k
                    yy = eye[1] + (0.0125 + 0.008 * sin(t * pi * 0.8) + 0.0012 * self.rng.normal()) * k
                    p = point(x, yy, 0.0008 * k)
                    mid = point(x + sign * 0.004 * k, yy + 0.002 * k, 0.0010 * k)
                    tip = point(x + sign * 0.007 * k, yy + 0.0021 * k, 0.0008 * k)
                    stroke(
                        [p, mid, tip],
                        [0.00048 * k, 0.00035 * k, 0.00013 * k],
                        ["41423d", "3d3c39", "53534c"][i % 3],
                    )

    def groom(self):
        # Every damp lock is a tapered, ridged strip fitted to the model's own three-dimensional scalp.
        # The nape and ponytail are modelled on the back as well as the bangs visible head-on.
        hair = self.head_points(self.hair.points)
        k = self.factor
        m = self.groom_mesh
        r = self.role
        crown = hair[:, 1].max()
        centre = self.eye + np.array([0, 0.030, 0.064]) * k
        dims = np.array([0.086, (crown - centre[1]) / k, 0.107]) * k
        scalp = hair[hair[:, 1] > self.eye[1] - 0.054 * k]
        d = (scalp - centre) / dims
        scalelen = np.linalg.norm(d, axis=1)
        directions = d / scalelen[:, None]
        tree = cKDTree(directions)

        def shell(ang, t, lift):
            direct = np.array([sin(ang) * sin(t), cos(t), -cos(ang) * sin(t)])
            dist, idx = tree.query(direct, k=9)
            radius = np.average(scalelen[idx], weights=1 / (dist + 0.028) ** 2)
            pt = centre + direct * dims * (radius + lift)
            pt[1] = min(crown, pt[1])
            return pt - self.pivot

        top_y = crown - self.pivot[1]
        count = 360 if r in ("corridor", "roam") else 285
        for i in range(count):
            a = self.rng.uniform(-pi, pi)
            front = max(0, cos(a))
            side = abs(sin(a))
            mess = 0.11 if r in ("roam", "corridor", "perimeter", "wide") else 0.065
            start = self.rng.uniform(0.08, 1.12)
            bend = self.rng.uniform(-mess, mess)
            # Centre-parted pupils have a raised centre and long pieces skimming the temples.
            finish = 1.86 + 0.24 * side - 0.23 * front + self.rng.uniform(-0.12, 0.19)
            if self.female:
                finish += 0.18 * side - 0.22 * front**9
            if r == "corridor":
                finish += 0.22 * front
            if front > 0.30:
                parting = 1.0 - min(1.0, abs(a) / 0.95)
                high = (
                    0.055
                    if r in ("teacher", "perimeter")
                    else 0.043 if r == "patroller" else 0.021 if r == "corridor" else 0.035
                )
                end_y = self.eye[1] + k * (
                    high + 0.018 * parting - 0.045 * side + self.rng.uniform(-0.015, 0.014)
                )
                if r == "roam":
                    end_y += k * (0.032 * sin(a) - 0.004)
                if r == "perimeter":
                    end_y += k * (0.018 * sin(a) - 0.004)
                if self.female:
                    end_y += k * (0.031 * parting - 0.027 * side)
                if i % 8 == 0:
                    end_y -= 0.023 * k
                lo = 0.5
                hi = finish
                for _ in range(7):
                    trial = (lo + hi) * 0.5
                    if (shell(a, trial, 0.02) + self.pivot)[1] > end_y:
                        lo = trial
                    else:
                        hi = trial
                finish = hi
                start = min(start, finish * 0.78)
            w = self.rng.uniform(0.00085, 0.00285) * k
            wave = self.rng.uniform(0, 2 * pi)
            row = []
            strand_color = color(["4d4d48", "383a3b", "282a2b", "56554d", "3e403e", "313436"][i % 6])
            for n, t in enumerate(np.linspace(0, 1, 9)):
                sweep = (
                    0.35 if r == "teacher" else 0.25 if r in ("roam", "corridor") else np.sign(a) * 0.26
                ) * front
                angle = a - sweep * (1 - t) + bend * 1.65 * sin(pi * t) + 0.082 * sin(4.2 * t + wave)
                radial = 0.019 + 0.023 * sin(t * pi) + 0.011 * sin(5 * t + wave)
                p = shell(angle, start + (finish - start) * t, radial)
                if t > 0.72 and front > 0.31:
                    tail = (t - 0.72) / 0.28
                    p[1] -= tail * (0.006 if r in ("roam", "corridor") else 0.003) * k
                    p[2] -= 0.002 * k * tail
                    p[0] += bend * 0.06 * k * tail
                across = np.array([cos(angle), 0, sin(angle)])
                normal = np.array([sin(angle), 0.25, -cos(angle)])
                breadth = w * max(0.022, sin(0.37 + t * (pi - 0.37))) ** 0.82
                row.append(
                    [
                        m.vertex(p - across * breadth, strand_color * 0.74, "Head"),
                        m.vertex(p + normal * 0.0013 * k, strand_color * 1.19, "Head"),
                        m.vertex(p + across * breadth, strand_color * 0.83, "Head"),
                    ]
                )
            for lo, hi in zip(row, row[1:]):
                for j in (0, 1):
                    m.tris.extend(((lo[j], hi[j], lo[j + 1]), (lo[j + 1], hi[j], hi[j + 1])))
        for i in range(104 if not self.female else 73):
            ang = self.rng.uniform(-pi, pi)
            theta = self.rng.uniform(0.48, 1.32)
            length = self.rng.uniform(0.23, 0.64)
            shift = self.rng.uniform(-0.52, 0.52)
            arc = self.rng.uniform(0.07, 0.16) if not self.female else self.rng.uniform(0.03, 0.10)
            pts = [
                shell(ang + shift * t, theta + length * t, 0.012 + arc * sin(pi * t))
                for t in np.linspace(0, 1, 6)
            ]
            m.tube(
                pts,
                [0.00070 * k, 0.00070 * k, 0.00061 * k, 0.00046 * k, 0.00035 * k, 0.00014 * k],
                ["63625b", "4c4d4b", "444743"][i % 3],
                "Head",
                4,
            )
        for p in m.vertices:
            p[1] = min(p[1], top_y)
