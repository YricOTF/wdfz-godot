"""Parametric school objects in metres. Finish IDs refer to the approved material study."""

from collections import defaultdict
from math import cos, sin, tau
from pathlib import Path
import json
import subprocess
import numpy as np

from campus_mesh import Part

OUT = Path(__file__).resolve().parents[2] / "assets/campus/props"
WHITE = "ffffff"
DARK = "343a39"


class Finish(Part):
    def __init__(self):
        super().__init__()
        self.polygons = []

    def face(self, points, tint=WHITE, normals=None, uv=None):
        p = np.array(points, float)
        if uv is None:
            normal = np.cross(p[1] - p[0], p[2] - p[0])
            axes = ((2, 1), (0, 2), (0, 1))[abs(normal).argmax()]
            uv = p[:, axes] * self.scale + 0.5
        self.polygons.append((len(self.vertices), len(p)))
        super().face(p, tint, normals, uv)


class Object:
    def __init__(self, scale=7):
        self.parts = defaultdict(Finish)
        self.scale = scale

    def part(self, key):
        value = self.parts[key]
        value.scale = self.scale
        return value

    def box(self, key, center, size, tint=WHITE):
        self.part(key).block(center, size, tint)

    def rod(self, key, a, b, r, r2=None, tint=WHITE, n=14):
        self.part(key).tube(a, b, r, r if r2 is None else r2, tint, n)

    def path(self, key, points, radius, tint=WHITE, n=7):
        points = np.asarray(points, dtype=float)
        closed = np.linalg.norm(points[0] - points[-1]) < 1e-8
        if closed:
            points = points[:-1]
        directions = np.roll(points, -1, axis=0) - np.roll(points, 1, axis=0)
        if not closed:
            directions[0] = points[1] - points[0]
            directions[-1] = points[-1] - points[-2]
        directions /= np.maximum(np.linalg.norm(directions, axis=1), 1e-12)[:, None]
        u = np.eye(3)[np.argmin(abs(directions[0]))]
        vertices, normals = [], []
        for point, tangent in zip(points, directions):
            u = u - tangent * np.dot(tangent, u)
            if np.linalg.norm(u) < 1e-9:
                u = np.cross(tangent, np.eye(3)[np.argmin(abs(tangent))])
            u /= np.linalg.norm(u)
            v = np.cross(tangent, u)
            ns = [u * cos(tau * k / n) + v * sin(tau * k / n) for k in range(n)]
            normals.append(ns)
            vertices.append([point + radius * radial for radial in ns])
        for i in range(len(points) if closed else len(points) - 1):
            j = (i + 1) % len(points)
            for k in range(n):
                kk = (k + 1) % n
                faces = [(i, k), (i, kk), (j, kk), (j, k)]
                self.part(key).face([vertices[a][b] for a, b in faces], tint, [normals[a][b] for a, b in faces])
        if not closed:
            self.part(key).face(vertices[0][::-1], tint)
            self.part(key).face(vertices[-1], tint)

    def ring(self, key, x, y, z, rx, rz, thickness, tint=WHITE, n=24):
        pts = [(x + rx * cos(tau * i / n), y, z + rz * sin(tau * i / n)) for i in range(n + 1)]
        self.path(key, pts, thickness, tint)

    def loft(self, key, rings, tint=WHITE):
        """Closed skin of successive cross sections, retaining hand-placed creases."""
        part = self.part(key)
        first = np.asarray(rings[0])
        normal = np.sum(np.cross(first, np.roll(first, -1, axis=0)), axis=0)
        direction = np.mean(rings[-1], axis=0) - np.mean(first, axis=0)
        if np.dot(normal, direction) < 0:
            rings = [ring[::-1] for ring in rings]
        for prev, nxt in zip(rings, rings[1:]):
            for i in range(len(prev)):
                j = (i + 1) % len(prev)
                part.face([prev[i], prev[j], nxt[j], nxt[i]], tint)
        part.face(rings[0][::-1], tint)
        part.face(rings[-1], tint)

    def slab(self, key, outline, y, thickness, tint=WHITE):
        part = self.part(key)
        # Counter-clockwise x/z is down in y.
        pts = [(x, y, z) for x, z in outline]
        top = [(x, y + thickness, z) for x, z in outline]
        part.face(pts, tint)
        part.face(top[::-1], tint)
        for i in range(len(pts)):
            j = (i + 1) % len(pts)
            part.face([pts[j], pts[i], top[i], top[j]], tint)

    def round_box(self, key, x, y, z, w, h, d, rad, tint=WHITE):
        outline = []
        for i, (cx, cz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for k in range(4):
                a = (i + k / 3) * tau / 4
                outline.append((x + cx * (w * 0.5 - rad) + rad * cos(a), z + cz * (d * 0.5 - rad) + rad * sin(a)))
        self.slab(key, outline, y, h, tint)


def documents():
    result = {}
    for name in (
        "notebook",
        "hw",
        "atlas",
        "map",
        "memo",
        "leave",
        "seal",
        "card",
        "notice_fake",
        "notice1",
        "notice2",
        "notice3",
        "notice4",
        "paper",
        "envelope",
    ):
        m = Object()
        result[name] = m
        if name == "paper":
            for side in (-1, 1):
                m.part("J01").face(
                    [(0, 0.044, -0.144), (side * 0.096, 0.021, 0.126), (side * 0.026, 0.014, 0.082)], "eeeada"
                )
                m.part("J01").face(
                    [(0, 0.044, -0.144), (side * 0.026, 0.014, 0.082), (0, 0.068, 0.111)], "cdd4cc"
                )
            continue
        if name == "card":
            m.round_box("J07", 0, 0.002, 0, 0.094, 0.002, 0.064, 0.006)
            m.box("N02", (-0.025, 0.0046, 0), (0.022, 0.0007, 0.03), "697d78")
            for i in range(4):
                m.box("P05", (0.016, 0.0046, -0.015 + i * 0.009), (0.043 - i * 0.004, 0.0007, 0.0015))
            continue
        if name == "envelope":
            m.round_box("J03", 0, 0.002, 0, 0.215, 0.008, 0.125, 0.003)
            m.part("J03").face([(-0.106, 0.012, -0.062), (0, 0.018, 0.013), (0.106, 0.012, -0.062)], "d7bea4")
            continue
        if name in ("map", "atlas"):
            layout = json.loads((OUT.parent / "layout/out.json").read_text())
            buildings = [o for o in layout["objects"] if o["k"] == "roof"]
            for i in range(4):
                x = -0.16 + i * 0.08
                y = 0.023 if i % 2 else 0.002
                other = 0.002 if i % 2 else 0.023

                def map_pos(u, v, lift=0.00018):
                    # The transverse crease, with a slight curled free edge, crosses all four leaves.
                    px = x + u * 0.08
                    pz = (v - 0.5) * 0.230
                    ridge = 0.0021 * max(0, 1 - abs(v - 0.55) * 9)
                    ripple = 0.0017 * sin(v * tau + i * 0.22 + 0.22 * u)
                    curl = 0.0026 * (abs(2 * v - 1) ** 5) * (0.52 + 0.48 * cos(px * 42))
                    return (px, y + (other - y) * u + ridge + ripple + curl + lift, pz)

                v_lines = (0, 0.09, 0.22, 0.4, 0.48, 0.55, 0.62, 0.77, 0.92, 1)
                for u0, u1 in zip((0, 0.2, 0.45, 0.7), (0.2, 0.45, 0.7, 1.0)):
                    for v0, v1 in zip(v_lines, v_lines[1:]):
                        m.part("J08").face(
                            [map_pos(u0, v0, 0), map_pos(u0, v1, 0), map_pos(u1, v1, 0), map_pos(u1, v0, 0)],
                            "d0d4c5",
                        )
                # Printed paths and fine outlines use the real campus footprints.
                for j in range(3):
                    v = 0.24 + j * 0.21
                    m.path(
                        "J08",
                        [map_pos(k * 0.24 + 0.026, v + sin(i + k * 0.7) * 0.024) for k in range(5)],
                        0.00027,
                        "737f70",
                        4,
                    )
                for o in buildings:
                    bound = layout["bound"]
                    metric = layout["SC"] / 9
                    u0 = (o["x"] * metric - bound["x0"]) / (bound["x1"] - bound["x0"]) * 4 - i
                    u1 = u0 + o["w"] * metric / (bound["x1"] - bound["x0"]) * 4
                    v0 = (o["y"] * metric - bound["z0"]) / (bound["z1"] - bound["z0"])
                    v1 = v0 + o["h"] * metric / (bound["z1"] - bound["z0"])
                    a = max(0.035, u0)
                    b = min(0.96, u1)
                    if b <= a:
                        continue
                    v0 = 0.06 + v0 * 0.87
                    v1 = 0.06 + v1 * 0.87
                    corners = [map_pos(a, v0), map_pos(a, v1), map_pos(b, v1), map_pos(b, v0)]
                    m.path("J08", corners + [corners[0]], 0.00043, "65736a", 4)
            continue
        book = name in ("notebook", "hw")
        w, d = (0.148, 0.210) if book else ((0.08, 0.16) if name == "seal" else (0.143, 0.202))
        ID = "J02" if book else "J01"
        thickness = 0.012 if book else 0.0015
        if book:
            m.round_box("J03", 0, 0.001, 0, w + 0.005, 0.004, d + 0.005, 0.003)
        m.box(ID, (0, 0.004 + thickness * 0.5, 0), (w, thickness, d), "eee8d7" if book else WHITE)
        face_y = thickness + 0.0043
        # A slightly lifted dog-ear, a printed heading, marginal rule and broken lines of script.
        m.part(ID).face(
            [
                (w * 0.5 - 0.031, face_y + 0.0002, -d * 0.5),
                (w * 0.5, face_y + 0.015, -d * 0.5 + 0.005),
                (w * 0.5, face_y + 0.0002, -d * 0.5 + 0.032),
            ]
        )
        ink = "M09" if name in ("notice_fake", "seal") else "P05"
        for i in range(5 if book else 9):
            length = w * (0.30 + ((i * 19 + len(name) * 11) % 53) * 0.009)
            m.box(
                ink,
                (-w * 0.38 + length / 2, face_y + 0.0002, -d * 0.32 + i * d * 0.075),
                (length, 0.0004, 0.002 if i == 0 else 0.0009),
                "dce0d1",
            )
        if book:
            m.box("J03", (-w * 0.48, face_y, 0), (0.006, 0.002, d), "9d8c72")
    m = Object(32)
    result["campus_print"] = m
    m.round_box("P07", 0, 0.0001, 0, 0.035, 0.0007, 0.046, 0.001)
    m.box("P07", (0, 0.00094, -0.001), (0.030, 0.0003, 0.039), "b1b7ac")
    # The faded silver print depicts the school's tower, roof and rows of lit panes.
    m.box("P05", (0, 0.00119, 0.002), (0.025, 0.0002, 0.012), "6c746e")
    m.box("P05", (-0.007, 0.00119, -0.0075), (0.006, 0.0002, 0.019), "747f76")
    m.part("P05").face(
        [(-0.012, 0.00132, -0.014), (-0.002, 0.00132, -0.014), (-0.007, 0.00132, -0.020)], "717c73"
    )
    for i in range(5):
        for j in range(2):
            m.box("P07", (-0.010 + i * 0.0045, 0.0014, -0.001 + j * 0.004), (0.002, 0.0002, 0.0018), "ddd5bf")
    return result


def key(name):
    m = Object(17)
    if name != "key":
        m.ring("K06", -0.061, 0.005, 0, 0.013, 0.013, 0.0015)
        m.round_box(
            "J07",
            -0.079,
            0.002,
            0,
            0.025,
            0.003,
            0.018,
            0.002,
            {"archivekey": "9c7552", "broadcastkey": "617a73", "roomkey": "638698"}[name],
        )
    return m


def items():
    result = documents()
    for name in ("key", "broadcastkey", "archivekey", "roomkey"):
        result[name] = key(name)

    def make(name):
        result[name] = Object()
        return result[name]

    m = make("phone")
    m.round_box("K01", 0, 0.001, 0, 0.076, 0.010, 0.15, 0.007)
    m.round_box("K04", 0, 0.012, 0, 0.070, 0.0018, 0.144, 0.006)
    m.box("N02", (0, 0.014, -0.062), (0.016, 0.0006, 0.0018))
    m.rod("K02", (-0.021, 0.014, -0.061), (-0.021, 0.015, -0.061), 0.002)
    m = make("brolly")
    m.rod("K06", (0, 0.03, -0.284), (0, 0.03, 0.213), 0.004)
    for i in range(8):
        a = tau * i / 8

        def point(z, r, angle):
            return (r * cos(angle), 0.037 + r * sin(angle), z)

        p = m.part("K09")
        for z0, z1, r0, r1 in [
            (-0.25, -0.205, 0.004, 0.021),
            (-0.205, 0.089, 0.021, 0.035),
            (0.089, 0.136, 0.035, 0.023),
        ]:
            p.face(
                [
                    point(z0, r0, a),
                    point(z1, r1, a + 0.44),
                    point(z1, r1 * 0.61, a + 0.65),
                    point(z0, r0 * 0.61, a + 0.40),
                ],
                "e7eaec",
            )
            p.face(
                [
                    point(z0, r0 * 0.61, a + 0.40),
                    point(z1, r1 * 0.61, a + 0.65),
                    point(z1, r1, a + tau / 8 + 0.44),
                    point(z0, r0, a + tau / 8),
                ],
                "a8b1ad",
            )
    m.rod("K09", (0, 0.037, 0.025), (0, 0.037, 0.04), 0.0295, tint="70817b")
    m.path(
        "N04",
        [
            (0, 0.03, 0.14),
            (0, 0.03, 0.221),
            (0.005, 0.03, 0.24),
            (0.019, 0.03, 0.248),
            (0.037, 0.03, 0.241),
            (0.043, 0.03, 0.218),
        ],
        0.008,
    )
    m = make("battery")
    for z0, z1, r, mat, tint in [
        (-0.027, -0.024, 0.013, "K06", WHITE),
        (-0.024, 0.024, 0.012, "K03", WHITE),
        (0.024, 0.026, 0.013, "K06", WHITE),
        (0.026, 0.029, 0.005, "K06", WHITE),
    ]:
        m.rod(mat, (0, 0.013, z0), (0, 0.013, z1), r, tint=tint)
    for name, mat in (("chalk", "O05"), ("pen", "K04"), ("broadcastfuse", "K02")):
        m = make(name)
        r = 0.005 if name != "broadcastfuse" else 0.007
        l = 0.067 if name == "pen" else 0.034
        m.rod(mat, (0, r, -l), (0, r, l), r, r * 0.95, tint="e8e2d5" if name == "chalk" else WHITE)
        if name == "pen":
            m.rod("K06", (0, r, l), (0, r, l + 0.012), r, 0.0004)
            m.box("K06", (0.004, 0.009, -0.039), (0.002, 0.002, 0.032))
        if name == "broadcastfuse":
            for side in (-1, 1):
                m.rod("K06", (0, r, side * l), (0, r, side * (l - 0.011)), r * 1.06)
    for name in ("pill", "elixir"):
        m = make(name)
        m.round_box("J07", 0, 0.001, 0, 0.06, 0.002, 0.038, 0.002, "a6aba9")
        for i in range(6):
            x = (i % 3 - 1) * 0.017
            z = (i // 3 - 0.5) * 0.019
            m.rod("J01" if name == "pill" else "M09", (x, 0.003, z), (x, 0.009, z), 0.007, 0.0055)
    for name in ("coin", "compass", "watch", "lens", "top"):
        m = make(name)
        if name == "watch":
            m.round_box("I08", 0, 0.002, 0, 0.024, 0.005, 0.16, 0.006, "645241")
        r = {"coin": 0.014, "compass": 0.033, "watch": 0.021, "lens": 0.040, "top": 0.029}[name]
        if name == "top":
            m.rod("M04", (0, 0, 0), (0, 0.025, 0), 0.001, r)
            m.rod("M04", (0, 0.025, 0), (0, 0.034, 0), r, 0.014)
            m.rod("K05", (0, 0.034, 0), (0, 0.049, 0), 0.005)
        else:
            m.rod("K05" if name in ("compass", "coin") else "K06", (0, 0.003, 0), (0, 0.009, 0), r, n=24)
            m.rod(
                "K02" if name in ("lens", "watch") else "J01" if name == "compass" else "K05",
                (0, 0.009, 0),
                (0, 0.011, 0),
                r * 0.86,
                n=24,
            )
            if name in ("compass", "watch"):
                for i in range(12):
                    a = i * tau / 12
                    m.rod(
                        "P05",
                        (r * 0.70 * sin(a), 0.0118, r * 0.70 * cos(a)),
                        (r * 0.79 * sin(a), 0.0118, r * 0.79 * cos(a)),
                        0.0006,
                    )
                m.path("M09", [(-0.004, 0.012, 0.007), (0, 0.012, 0), (0.009, 0.012, -0.011)], 0.0014)
    m = make("goggles")
    for side in (-1, 1):
        m.ring("N04", side * 0.034, 0.009, 0, 0.031, 0.023, 0.004)
        m.round_box("K02", side * 0.034, 0.008, 0, 0.054, 0.003, 0.035, 0.010)
    m.path("N04", [(-0.061, 0.011, 0), (-0.071, 0.017, 0.069), (0.071, 0.017, 0.066), (0.061, 0.011, 0)], 0.003)
    m.box("N04", (0, 0.01, 0), (0.017, 0.007, 0.008))
    m = make("usb")
    m.round_box("K04", -0.012, 0.001, 0, 0.045, 0.012, 0.021, 0.004)
    m.box("K06", (0.016, 0.006, 0), (0.017, 0.006, 0.014))
    m = make("coil")
    for i in range(9):
        m.ring("K05", 0, 0.002 + i * 0.0028, 0, 0.026, 0.026, 0.0018, "cf916b", 20)
    m.path("K05", [(0.026, 0.002, 0), (0.038, 0.002, 0.006), (0.049, 0.002, -0.009)], 0.0014, "cf916b")
    m = make("snack")
    m.round_box("J03", 0, 0.002, 0, 0.115, 0.021, 0.038, 0.006, "a48669")
    for x in (-0.063, 0.063):
        m.box("K06", (x, 0.006, 0), (0.012, 0.005, 0.039), "948e81")
        for i in range(7):
            m.box("K06", (x, 0.009, -0.016 + 0.005 * i), (0.012, 0.002, 0.001), "cbc8ba")
    m = make("medkit")

    def pouch(width, depth, y, sag):
        outline = []
        for i in range(32):
            a = i * tau / 32
            x = np.sign(cos(a)) * abs(cos(a)) ** 0.48
            z = np.sign(sin(a)) * abs(sin(a)) ** 0.48
            outline.append((x * width, y + sag * (0.5 + 0.5 * sin(a * 3.0 + 0.6)), z * depth))
        return outline

    m.loft(
        "I08",
        [
            pouch(0.072, 0.045, 0.001, 0.001),
            pouch(0.083, 0.053, 0.008, 0.002),
            pouch(0.085, 0.055, 0.023, 0.004),
            pouch(0.080, 0.050, 0.039, 0.005),
            pouch(0.061, 0.035, 0.046, 0.003),
        ],
        "4a5250",
    )
    seam = pouch(0.085, 0.055, 0.027, 0.003)
    m.path("I04", seam + [seam[0]], 0.0017, "6b7472", 5)
    for i in range(1, 19):
        a = tau * i / 34
        x = 0.085 * np.sign(cos(a)) * abs(cos(a)) ** 0.48
        z = 0.055 * np.sign(sin(a)) * abs(sin(a)) ** 0.48
        m.rod("K06", (x, 0.028, z), (x, 0.030, z), 0.0009, tint="8f9390", n=4)
    for x in (0.048, 0.064):
        m.box("K06", (x, 0.031, 0.052), (0.008, 0.004, 0.008), "a7aba7")
        m.ring("K06", x - 0.002, 0.029, 0.059, 0.0024, 0.006, 0.0009, "a7aba7", n=12)
    m.path(
        "I04",
        [(-0.082, 0.013, -0.024), (-0.099, 0.019, -0.021), (-0.099, 0.022, 0.009), (-0.082, 0.014, 0.015)],
        0.0032,
        "7a8380",
        5,
    )
    m.box("I08", (-0.025, 0.051, 0.004), (0.028, 0.001, 0.006), "bab4a8")
    m.box("I08", (-0.025, 0.051, 0.004), (0.006, 0.001, 0.028), "bab4a8")
    m = make("metronome")
    m.loft(
        "M04",
        [
            [(-0.037, 0.001, -0.03), (-0.037, 0.001, 0.03), (0.037, 0.001, 0.03), (0.037, 0.001, -0.03)],
            [(-0.012, 0.108, -0.010), (-0.012, 0.108, 0.010), (0.012, 0.108, 0.010), (0.012, 0.108, -0.010)],
        ],
    )
    m.path("K06", [(0, 0.016, 0.028), (0.010, 0.093, 0.018)], 0.0015)
    m.box("K06", (0.006, 0.065, 0.023), (0.012, 0.005, 0.004))
    m = make("coat")
    m.round_box("I02", 0, 0.001, 0, 0.19, 0.025, 0.22, 0.025, "c0c8c5")
    for side in (-1, 1):
        m.part("I02").beam((side * 0.094, 0.028, -0.081), (side * 0.035, 0.034, 0.072), 0.054, 0.016, "8d9da4")
    m = make("small_knife")
    m.round_box("M04", -0.028, 0.001, 0, 0.064, 0.013, 0.023, 0.006)
    m.slab("K06", [(0, -0.008), (0.060, -0.007), (0.074, -0.003), (0.041, 0.007), (0, 0.008)], 0.005, 0.002)
    m = make("cabinet_latch")
    m.box("K06", (0, 0, 0), (0.052, 0.069, 0.003), "c6c9bd")
    for dx in [-0.018, 0.018]:
        for dy in [-0.025, 0.025]:
            m.rod("K06", (dx, dy, 0.0015), (dx, dy, 0.0045), 0.003, 0.0025, n=8)
    m.path(
        "K06",
        [(-0.011, -0.008, 0.004), (-0.011, -0.008, 0.014), (0.011, -0.008, 0.014), (0.011, -0.008, 0.004)],
        0.0024,
    )
    m.box("K06", (0, 0.007, 0.011), (0.013, 0.036, 0.003), "cdd0c4")
    m.rod("K06", (-0.014, 0.019, 0.008), (0.014, 0.019, 0.008), 0.004, n=12)
    return result


def blender_build(group):
    script = Path(__file__).with_name("blender_reference_props.py")
    subprocess.run(
        ["blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", str(script), "--", group],
        check=True,
    )


if __name__ == "__main__":
    blender_build("objects")
