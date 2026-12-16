"""Rebuild Lin Che's head, using the fitted tracksuit GLB as a rig and body.

The face and hair are constructed from curves in reference-image coordinates.
No vertex or texture from the input head is sampled. See docs/plan/审定原图逐项重建模.md
for reference provenance, the supported body layout and verification commands.
"""

import argparse
import hashlib
import json
import struct
from pathlib import Path

import cv2
import numpy as np
from glbio import Glb
from numpy import abs, clip, cos, exp, pi, sin, sqrt
from scipy.interpolate import CubicSpline, PchipInterpolator, RBFInterpolator
from scipy.ndimage import gaussian_filter as blur

ROOT = Path(__file__).resolve().parents[3]
REFERENCE_SHA = "f78d85d62497b4f2171dc0e2ce1b624ef3abad1261de8c2ac0a86032b316b954"
SCALE = 2.04
# Match the 1739.84 mm bind height, including the raised crown and the new shoe sole.
ORIGIN_Y = 1815.9315
ORIGIN_Z = 503
HEAD = 4
SKIN = np.array([207, 157, 134])


def interp(x, points):
    a = np.array(points, float)
    return np.interp(x, a[:, 0], a[:, 1])


def curve(x, points):
    a = np.array(points, float)
    return np.moveaxis(PchipInterpolator(a[:, 0], a[:, 1:])(clip(x, *a[[0, -1], 0])), -1, 0)


def unit(v):
    return v / np.maximum(1e-12, np.linalg.norm(v, axis=-1, keepdims=True))


def bell(x, c, w):
    return exp(-(((x - c) / w) ** 2))


def smooth(x, a=0, b=1):
    t = clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def xyz(*v):
    return np.stack(np.broadcast_arrays(*v), -1)


def mix(a, b, t):
    return a + (np.asarray(b) - a) * np.asarray(t)[..., None]


def uv(n, m):
    return np.linspace(0, 1, n)[None, :], np.linspace(0, 1, m)[:, None]


def shade(rgb, f):
    return np.asarray(rgb) * np.asarray(f)[..., None]


def gridcols(rgb, n, m):
    return np.broadcast_to(rgb, (m, n, 3))


def bones(k):
    return np.eye(23)[k]


def blend(i, j, t):
    return mix(bones(i), bones(j), t)


class Head:
    """Each patch has its own UV rectangle and shares a material atlas."""

    def __init__(self, ref):
        self.parts = {}
        self.ref = ref
        self.noise = np.random.default_rng(71)

    def sample(self, x, y):
        x, y = np.broadcast_arrays(x, y)
        return cv2.remap(self.ref, x.astype("f"), y.astype("f"), cv2.INTER_CUBIC).astype(float)

    def surface(self, mat, v, w, col, flip=False, wrap=True, texsize=None, grain=0):
        """Position in mm, joint weights, texture and triangle winding for one grid."""
        m, n = v.shape[:2]
        if np.isscalar(w):
            w = bones(w)
        w = np.broadcast_to(w, (m, n, 23)).reshape(-1, 23)
        j = np.argpartition(-w, 3, axis=1)[:, :4]
        q = np.take_along_axis(w, j, axis=1)
        q = clip(q, 0, 1)
        q /= q.sum(1, keepdims=True)
        j[q == 0] = 0
        i = np.arange(m * n).reshape(m, n)[:-1, :-1].ravel()
        tri = np.vstack((xyz(i, i + n, i + 1), xyz(i + 1, i + n, i + n + 1)))
        if flip:
            tri = tri[:, ::-1]
        dv = np.gradient(v, axis=0)
        du = np.gradient(v, axis=1)
        if wrap:
            du[:, 0] = du[:, -1] = (v[:, 1] - v[:, -2]) * 0.5
        norm = unit(np.cross(dv, du)) * (-1 if flip else 1)
        norm[np.linalg.norm(norm, axis=-1) < 0.9] = [0, 1, 0]
        tw, th = texsize or (max(n, 12), max(m, 10))
        col = np.array(col, dtype="f")
        if col.ndim < 3 or min(col.shape[:2]) == 1:
            col = gridcols(col, n, m)
        img = cv2.resize(col, (tw, th), interpolation=cv2.INTER_CUBIC)
        if grain:
            img += self.noise.normal(0, grain, (th, tw, 1))
        img = cv2.copyMakeBorder(np.uint8(clip(img, 0, 255)), 5, 5, 5, 5, cv2.BORDER_REPLICATE)
        u, r = uv(n, m)
        self.parts.setdefault(mat, []).append(
            [
                v.reshape(-1, 3) * 0.001,
                norm.reshape(-1, 3),
                xyz(5.5 + u * (tw - 1), 5.5 + r * (th - 1)).reshape(-1, 2),
                j,
                q,
                tri,
                img,
            ]
        )

    def tube(self, mat, path, r, w, col, n=9, guide=(0, 0, 1), wide=None, **kw):
        path = np.array(path)
        d = unit(np.gradient(path, axis=0))
        a = unit(np.cross(d, guide))
        b = np.cross(a, d)
        t = np.linspace(0, 2 * pi, n + 1)[None, :]
        v = (
            path[:, None]
            + shade(a[:, None], cos(t) * np.asarray(r).reshape(-1, 1))
            + shade(b[:, None], sin(t) * np.asarray(wide if wide is not None else r).reshape(-1, 1))
        )
        if np.ndim(w) == 2:
            w = w[:, None]
        self.surface(mat, v, w, col, **kw)

    def pack(self, mat):
        chunks = self.parts[mat]
        width = 1024
        x = y = dy = 0
        imgs = []
        for data in sorted(chunks, key=lambda p: -p[-1].shape[0]):
            im = data[-1]
            h, b = im.shape[:2]
            if x + b > width:
                x = 0
                y += dy
                dy = 0
            assert b <= width
            imgs.append((x, y, im))
            data[2] += np.array([x, y])
            x += b
            dy = max(dy, h)
        a = np.zeros((((y + dy + 7) // 8) * 8, width, 3), np.uint8)
        for x, y, im in imgs:
            a[y : y + len(im), x : x + im.shape[1]] = im
        idx = 0
        for d in chunks:
            d[2] /= [width, len(a)]
            d[5] += idx
            idx += len(d[0])
        p = {
            k: np.concatenate(s)
            for k, s in zip(
                ["POSITION", "NORMAL", "TEXCOORD_0", "JOINTS_0", "WEIGHTS_0", "indices"], zip(*chunks)
            )
        }
        if mat in ["Skin", "CombedLocks"]:
            return p, cv2.imencode(
                ".jpg",
                a[:, :, ::-1],
                [
                    cv2.IMWRITE_JPEG_QUALITY,
                    97,
                    cv2.IMWRITE_JPEG_SAMPLING_FACTOR,
                    cv2.IMWRITE_JPEG_SAMPLING_FACTOR_444,
                    cv2.IMWRITE_JPEG_OPTIMIZE,
                    1,
                ],
            )[1].tobytes()
        return p, cv2.imencode(".png", a[:, :, ::-1], [cv2.IMWRITE_PNG_COMPRESSION, 4])[1].tobytes()

    def face_texture(self, prof, longitude, eye, ex, chin, cx):
        # Project the frontal illustration in its own pixel coordinates, fading at hair and jaw.
        U, V = uv(726, 564)
        Y = prof[0][0] + (prof[-1][0] - prof[0][0]) * (1 - (1 - V) ** 1.38)
        T = longitude(U)
        X = curve(Y, prof)[0] * sin(T)
        col = self.sample(cx - X, Y)
        fade = smooth(cos(T), 0.38, 0.69) * smooth(Y, chin + 0.4, chin - 3)
        lo = interp(X, [(-43, 117), (-34, 94), (-29, 88), (-10, 86), (14, 83), (30, 86), (39, 109)])
        fade *= smooth(Y, lo, lo + 4) * smooth(col[:, :, 0], 83, 146)
        detail = (
            smooth(abs(X), 31, 24)
            * smooth(Y, eye - 14, eye - 6)
            * smooth(Y, chin, chin - 6)
            * smooth(cos(T), 0.4, 0.72)
        )
        fade = np.maximum(fade, detail)
        col = mix(shade(SKIN, 0.975 - 0.13 * bell(Y, chin, 5) - 0.04 * sin(T)), col * 0.905 + 10, fade)
        # Three-quarter portrait landmarks, keyed to horizontal rows in the frontal sheet.
        marks = np.array(
            [
                [0, 89, 1116, 140],
                [-22, 90, 1062, 143],
                [22, 90, 1182, 137],
                [-29, 101, 1050, 176],
                [-19, 100, 1068, 170],
                [-7, 103, 1095, 175],
                [6, 102, 1125, 173],
                [18, 100, 1154, 165],
                [29, 101, 1192, 174],
                [-25.5, 109, 1057, 193],
                [-17.5, 109, 1073, 191],
                [-9.5, 109, 1090, 194],
                [0, 109, 1107, 191],
                [9.5, 109, 1138, 192],
                [17.5, 109, 1155, 185],
                [25.5, 109, 1179, 186],
                [-17, 115, 1074, 207],
                [17, 115, 1157, 201],
                [0, 124, 1103, 228],
                [-8, 127, 1086, 237],
                [8, 127, 1133, 237],
                [-4, 127, 1095, 238],
                [4, 127, 1120, 238],
                [0, 130, 1106, 243],
                [-21, 126, 1060, 237],
                [21, 126, 1162, 233],
                [-28, 125, 1047, 233],
                [29, 125, 1198, 230],
                [0, 136, 1108, 260],
                [-10, 141, 1086, 278],
                [0, 141, 1108, 274],
                [11, 141, 1140, 277],
                [0, 145, 1110, 289],
                [0, 156, 1118, 317],
                [-14, 148, 1080, 299],
                [16, 148, 1162, 294],
                [22, 139, 1175, 269],
                [-19, 139, 1063, 270],
            ]
        )
        m = RBFInterpolator(marks[:, :2], marks[:, 2:], smoothing=0.6)
        U0, V0 = np.broadcast_arrays(-X, Y)
        aperture = smooth(cos(T), 0.5, 0.78) * smooth(Y, 89, 97) * smooth(Y, 156, 148) * smooth(X, 29, 19)
        a = aperture > 0.001
        xy = m(np.column_stack([U0[a], V0[a]]))
        crop = np.concatenate([self.sample(q[:, 0:1], q[:, 1:2])[:, 0] for q in np.array_split(xy, 10)])
        col[a] = mix(col[a], crop * 0.98 + 3, 0.86 * aperture[a])
        # Remove baked outline lighting on the cheeks outside the central features.
        fac = smooth(cos(T), 0.38, 0.73)
        ocular = bell(abs(X), ex, 13) * bell(Y, 105, 9)
        mid = bell(X, 0, 9) * bell(Y, 124, 10)
        lips = bell(X, 0, 13) * bell(Y, 141, 6)
        mask = clip(1.48 * ocular + 1.55 * mid + 1.52 * lips, 0, 1) * fac
        sides = shade(SKIN, 0.971 - 0.104 * bell(Y, 159, 9) - 0.014 * sin(T))
        sides += shade([6.0, -1.0, -2.0], bell(abs(X), 22, 11) * bell(Y, 125, 10) * fac)
        neutral = mix(
            sides, blur(col, (3.6, 3.6, 0)), 0.395 * fac * smooth(Y, 85, 100) * smooth(Y, 157, 138)
        )
        clean = blur(col, (0.68, 0.7, 0))
        col = mix(neutral, clean, mask * 0.944)
        col += shade(col - blur(col, (2.3, 2.3, 0)), 0.16 * mask)
        # Temple and under-lid contact tones, with soft falloff.
        col = shade(
            col, 1 - 0.102 * bell(Y, lo - 1, 8) * fac - 0.084 * bell(abs(T), 1.02, 0.28) * bell(Y, 102, 16)
        )
        eyex = abs(X) - ex
        outer = bell(eyex, 1, 9.5) * fac
        upper = eye - 3.87 + 0.026 * eyex**2 - 0.052 * eyex
        lower = eye + 4.05 - 0.028 * eyex**2 - 0.052 * eyex
        col = shade(
            col,
            1
            - 0.102 * bell(Y, upper, 0.51) * outer
            - 0.06 * bell(Y, lower, 1.44) * outer
            - 0.076 * bell(Y, eye + 5, 4.8) * outer,
        )
        cheek = bell(eyex, 3, 9) * bell(Y, 121, 8.5) * fac
        col += shade([3.0, -3.0, -3.0], cheek)
        col += shade([3.0, 1.0, 0.4], bell(X, 0, 7) * bell(Y, 143, 1.35) * fac)
        # Fade the bright outline where the original cheek meets the studio background.
        col = mix(col, blur(col, (1.8, 2.8, 0)), 0.78 * fac * bell(X, 5, 2.6) * bell(Y, 123, 4.2))
        # Break up the brow edges with hairs that follow the supraorbital arch.
        arch = 99.7 - 0.114 * eyex + 0.016 * eyex**2 + 0.32 * sin(0.27 * X)
        k = smooth(eyex, -12, -8) * smooth(eyex, 13.5, 5.5) * smooth(cos(T), 0.28, 0.7)
        arch_width = 1.2 - 0.039 * eyex
        hairs = 0.68 + 0.17 * sin(10 * X + (Y - arch) * (0.29 * X)) + 0.12 * sin(14.4 * X - 2.4 * Y)
        col = mix(col, [37.0, 28.0, 25.0], clip(0.6 * hairs * bell(Y, arch, arch_width) * k, 0, 1))
        # Very subtle warm skin variation on the nose and cheek planes.
        dots = np.random.default_rng(834)
        freckles = blur(np.maximum(0, dots.standard_normal(col.shape[:2]) - 2.13), (0.7, 0.73))
        grain = blur(dots.standard_normal(col.shape[:2]), (1.1, 1.1))
        spot = clip(
            bell(Y, 121, 11) * fac + 0.28 * bell(Y, 100, 17) * fac + 0.35 * bell(Y, 135, 16) * fac, 0, 1
        )
        col += shade([4.0, 4.9, 4.3], (grain - 3.4 * freckles) * spot)
        col = shade(col, 1 - 0.063 * bell(X, -4.6, 2.3) * bell(Y, 126, 3) * fac)
        return col

    def build(self):
        """Build face, eyes and ears before skinning the neck into the collar."""
        eye, ex, chin, cx = 109, 17.5, 161, 206.5
        # Each landmark row stores height, frontal half-width, profile and occiput.
        prof = [
            (45, 1, 498, 501),
            (52, 19, 478, 521),
            (69, 34, 454, 539),
            (88, 41, 445, 545),
            (101, 42, 444, 545),
            (110, 42, 446, 544),
            (122, 41, 445, 541),
            (134, 37.9, 444.5, 534),
            (141, 34.7, 444, 525),
            (147, 31, 445.7, 511),
            (154, 24.5, 447, 492),
            (158.2, 16.6, 450, 479),
            (160, 10.2, 453, 472),
            (161.1, 1, 461, 463),
        ]

        def to3(x, y, z):
            return xyz(x * SCALE, ORIGIN_Y - y * SCALE, (z - ORIGIN_Z) * SCALE)

        def depth(x, y, f):
            ax = abs(x)
            a = ax - ex
            q = bell(y, eye, 5)
            lower = eye + 18
            lip = 141
            z = f + 1.76 * bell(a, 0, 11) * q - 1.44 * bell(a, 0, 7) * bell(y, eye, 3.0)
            z -= 1.42 * bell(a, 1, 12) * bell(y, eye - 7, 3.95) + 1.48 * bell(a, 3, 12) * bell(
                y, eye + 11, 9
            )
            z -= 0.85 * bell(a, -3, 13) * bell(y, eye + 4.9, 2.6)
            z += 0.36 * bell(a, 0, 9) * bell(y, eye - 4.35, 1.12)
            z -= 0.54 * bell(ax, 9, 8) * bell(y, 135, 8) + 0.46 * bell(ax, 0, 10) * bell(y, 153, 5)
            z -= 4.6 * bell(x, 0, 4.4) * bell(y, eye + 10, 14) + 4.23 * bell(x, 0, 5.55) * bell(
                y, lower - 2, 4.1
            )
            z -= 2.51 * bell(ax, 6, 3.28) * bell(y, lower, 2.7) - 1.12 * bell(ax, 4, 2.2) * bell(
                y, lower + 2, 1.51
            )
            z -= bell(x, 0, 12) * (
                1.15 * bell(y, lip, 7)
                + 1.28 * bell(y, lip - 1.45, 1.4)
                + 1.42 * bell(y, lip + 2, 1.6)
                - 0.7 * bell(y, lip + 6, 2)
            )
            z += 0.6 * bell(x, 0, 1.4) * bell(y, lip - 5, 3)
            return z

        def front(x, y):
            width, f, b = curve(y, prof)
            sn = clip(x / width, -1, 1)
            c = sqrt(clip(1 - sn * sn, 0, 1))
            z = f + (b - f) * 0.5 * (1 - c * (1 + 0.21 * (1 - c)))
            return z + (depth(x, y, f) - f) * smooth(c, 0.2, 0.65)

        nx, ny = 161, 136
        u, v = uv(nx, ny)
        y = prof[0][0] + (prof[-1][0] - prof[0][0]) * (1 - (1 - v) ** 1.38)

        # Allocate additional loops to the face, with the same parameterization in UV space.
        def longitude(u):
            a = (u - 0.5) * 2 * pi
            return a - 0.47 * sin(a)

        t = longitude(u)
        width, f, b = curve(y, prof)
        x = width * sin(t)
        c = cos(t)
        z = np.where(c > 0, front(x, y), (f + b) * 0.5 - (b - f) * 0.5 * c)
        face = to3(x, y, z)
        # Fair broad planes more than the eyelids, septum and lip seam.
        protect = np.maximum.reduce(
            [
                bell(abs(x), ex, 11) * bell(y, eye, 6),
                bell(x, 0, 8) * bell(y, 123, 11),
                bell(x, 0, 13) * bell(y, 141, 5),
            ]
        ) * smooth(c, 0.3, 0.7)

        def fair(a, sy, sx):
            z = blur(a[:, :-1], (sy, sx, 0), mode=("nearest", "wrap", "nearest"))
            return np.concatenate([z, z[:, :1]], axis=1)

        face = mix(fair(face, 2.65, 1.95), fair(face, 0.65, 0.55), clip(1.5 * protect, 0, 1))
        col = self.face_texture(prof, longitude, eye, ex, chin, cx)
        self.surface("Skin", face, HEAD, col, True, texsize=(726, 564), grain=0.98)
        normals = self.parts["Skin"][-1][1].reshape(face.shape)
        normals[:] = unit(
            mix(fair(normals, 3.55, 2.84), fair(normals, 0.8, 0.67), clip(1.5 * protect, 0, 1))
        )
        # Soften the terminator around the mandible while keeping its outline.
        chin_plane = smooth(y, 127, 155) * smooth(-normals[:, :, 1], 0.07, 0.78) * smooth(c, -0.65, 0.6)
        jaw = unit(xyz(normals[:, :, 0] * 0.74, normals[:, :, 1] * 0.37, normals[:, :, 2] - 0.49))
        normals[:] = unit(mix(normals, jaw, chin_plane * 0.66))
        # Sample the fair surface more densely near the facial features.
        rows = np.where(
            (v[:, 0] > 0.34) & (v[:, 0] < 0.93) | (np.arange(len(v)) % 2 == 1) | (v[:, 0] == 0)
        )[0]
        cols = np.where((abs(t[0]) < 0.88) | (np.arange(t.size) % 2 == 0))[0]
        part = self.parts["Skin"][-1]
        for k in range(5):
            part[k] = part[k].reshape(ny, nx, -1)[np.ix_(rows, cols)].reshape(len(rows) * len(cols), -1)
        n = len(cols)
        i = np.arange(len(rows) * n).reshape(-1, n)[:-1, :-1].ravel()
        part[5] = np.vstack((xyz(i, i + n, i + 1), xyz(i + 1, i + n, i + n + 1)))[:, ::-1]
        self.eyes_and_ears(to3, front, eye, ex)
        self.neck(chin)
        self.short_hair(to3)

    def eyes_and_ears(self, to3, front, eye, ex):
        """Almond-shaped convex eyes, lids, outer ears and their return to the jaw."""
        for side in (-1, 1):

            def lens(u, v, side=side):
                a = (u - 0.5) * 2
                x = side * (ex + a * 7.39)
                y = eye - 0.73 * a + ((v - 0.5) * 5.2 - 0.26) * clip(1 - a * a, 0.01, 1) ** 0.71
                return x, y

            u, v = uv(33, 11)
            x, y = lens(u, v)
            z = front(x, y) - 0.34 - 0.53 * sin(u * pi) * sin(v * pi)
            U, V = uv(180, 84)
            X, Y = lens(U, V)
            dx = X - side * ex
            dy = Y - eye + 0.35
            r = np.hypot(dx, dy * 1.06)
            iris = shade(
                [83, 51, 35],
                0.95
                + 0.33 * dy / 4
                + 0.065 * sin(28 * np.arctan2(dx, dy))
                + 0.077 * cos(41 * np.arctan2(dy, dx) + r)
                - 0.43 * smooth(r, 2.6, 3.9),
            )
            iris = mix(iris, [25, 16, 14], smooth(r, 2.3, 1.8))
            cols = mix(shade([181, 166, 155], 0.81 + 0.22 * sin(U * pi)), iris, smooth(r, 4.12, 3.72))
            cols = shade(cols, 0.38 + 0.58 * smooth(V, 0.02, 0.68)) + shade(
                [166, 162, 162], bell(dx, 1.44, 0.67) * bell(dy, -1.18, 0.68)
            )
            self.surface("high-poly", to3(x, y, z), HEAD, cols, side == 1, False, (180, 84))
            for k in [0, -1]:
                self.tube(
                    "Skin",
                    to3(x[0], y[k], z[k] - 0.12),
                    0.083 + (0.625 if k == 0 else 0.34) * sin(pi * u[0]) ** 0.58,
                    HEAD,
                    [56, 30, 24] if k == 0 else SKIN * 0.82,
                    n=8,
                )
            # Helix, antihelix, concha and tragus. The rim turns behind the lobe.
            u, v = uv(39, 19)
            a = u * 2 * pi
            r = 0.003 + 0.997 * v
            L = r * sin(a)
            H = r * cos(a)
            groove = bell(L, 0.05, 0.4) * bell(H, 0.07, 0.43)
            crest = bell(r, 0.56, 0.15) * smooth(L, -0.55, 0.38)
            tragus = bell(L, -0.49, 0.18) * bell(H, -0.13, 0.25)
            helix = bell(r, 0.81, 0.13)
            x = side * (
                43.41
                + L * 2.69
                + 1.05 * H
                - 5.1 * smooth(-H, 0.6, 1)
                - 2.5 * smooth(-L, 0.57, 1)
                + 1.94 * helix
                + 1.43 * crest
                + 1.57 * tragus
                - 1.07 * groove
                - 5.7 * smooth(r, 0.88, 1)
            )
            y = eye + 8.4 - 14.2 * H - 0.87 * L
            z = 496 + 8.04 * L * (1 + 0.15 * H) + 2.37 * H
            e, d = uv(152, 95)
            ear = self.sample(1270 + d * sin(2 * pi * e) * 17, 222 - 32 * d * cos(e * 2 * pi))
            ear = blur(ear, (1.55, 1.2, 0))
            tone = shade(
                SKIN, 0.934 - 0.28 * groove + 0.05 * helix + 0.034 * crest - 0.12 * smooth(r, 0.81, 1)
            )
            tone = mix(tone, cv2.resize(ear.astype("f"), (u.size, v.size)), 0.70)
            self.surface("Skin", to3(x, y, z), HEAD, tone, side == -1, texsize=(152, 95))
            q = to3(x, y, z)[-1:]
            _, v = uv(39, 7)
            back = mix(q, q * [0.84, 0.994, 0.84] + [0, 11.5, 2.8], v)
            back[..., 2] += sin(pi * v) * (1.7 + 1.45 * sin(a))
            self.surface("Skin", back, HEAD, shade(SKIN, 0.86 - 0.16 * v + 0.02 * cos(a)), side == -1)

    def neck(self, chin):
        # Transition from neck to lower jaw
        u, v = uv(53, 23)
        t = (u - 0.5) * 2 * pi
        Y = 1390 + v * 183
        rx = interp(Y, [(1370, 68), (1410, 52), (1460, 47), (1520, 51), (1573, 58)]) * 1.1
        z = -7 - v * 9 - cos(t) * rx * 1.07
        w = mix(blend(2, 3, smooth(Y, 1378, 1430)), bones(HEAD), smooth(Y, 1470, 1534))
        self.surface(
            "Skin",
            xyz(rx * sin(t), Y, z),
            w,
            shade(
                SKIN,
                0.969
                - 0.374
                * bell(Y, ORIGIN_Y - chin * SCALE + 16 + 24 * sin(t) ** 2, 49)
                * (0.78 + 0.22 * cos(t) ** 2),
            ),
            texsize=(180, 100),
            grain=1.6,
        )

    def short_hair(self, to3):
        # Short, gently wavy crop, in the reference sheet's frame.
        rng = np.random.default_rng(624)
        mat = "CombedLocks"
        A = np.array(
            [
                [-pi, 148],
                [-2.65, 147],
                [-2.24, 143],
                [-1.95, 131],
                [-1.78, 113],
                [-1.64, 104],
                [-1.5, 103],
                [-1.34, 105],
                [-1.22, 111],
                [-1.14, 114],
                [-1.05, 102],
                [-0.9, 94],
                [-0.8, 88],
                [-0.58, 86],
                [-0.42, 85],
                [-0.315, 83.6],
                [-0.18, 85.2],
                [-0.03, 84],
                [0.19, 81.5],
                [0.38, 80.5],
                [0.52, 82],
                [0.68, 85],
                [0.8, 87],
                [0.93, 95],
                [1.04, 104],
                [1.13, 114],
                [1.2, 111],
                [1.37, 105],
                [1.52, 103],
                [1.64, 104],
                [1.76, 111],
                [1.93, 131],
                [2.23, 143],
                [2.65, 147],
                [pi, 148],
            ]
        )
        boundary = CubicSpline(A[:, 0], A[:, 1], bc_type="periodic")

        def edge(t):
            return boundary(t) + 0.48 * sin(23 * t + 0.4) + 0.49 * sin(18 * t) + 0.18 * sin(48 * t)

        def coord(t, y, offset=0):
            # Ellipsoidal cap with a shaped forehead, temples and tapered nape.
            d = clip((y - 39) / 61, 0.000000001, 1.97)
            r = sqrt(d * (2 - d))
            s = sin(t)
            c = cos(t)
            crown = smooth(y, 39, 76)
            f = smooth(c, 0, 0.65)
            h = (
                1.60 * sin(8 * t + 0.14 * y) + 0.94 * sin(14 * t - 0.13 * y) + 0.59 * sin(21 * t + 0.22 * y)
            ) * r
            h += 0.62 * cos(0.37 * y + sin(9 * t)) * f * r
            dx = (48.8 + 1.7 * bell(y, 60, 17) - 3.1 * bell(y, 111, 16)) * r
            dz = (60 - 2.4 * f) * r
            dx += 2.65 * bell(y, 77, 12) + 1.24 * bell(y, 54, 12) - 2.4 * bell(y, 142, 12)
            front = 2.5 * bell(y, 66, 15) + 4.36 * bell(y, 77, 10) - 11.7 * smooth(y, 84, 113)
            x = (dx + h) * s + 3.0 * (1 - crown)
            z = 495.8 - (dz + front * f + h) * c
            z += 5.9 * bell(y, 108, 16) * bell(abs(t), 1.16, 0.25)
            z -= 4.8 * smooth(y, 128, 150) * smooth(-c, 0.1, 0.85)
            # Soft ridges around the crown.
            Y = (
                y
                - 1.66 * bell(y, 39, 9)
                - 1.91 * bell(t, 0.38, 0.67) * bell(y, 47, 12) * smooth(r, 0.0, 0.46)
                - 0.88 * sin(t * 5 + 0.15 * y) * bell(y, 53, 16) * r
                - 1.23 * h * bell(y, 54, 15)
                - 1.15 * sin(t * 9 + y * 0.29) * r * bell(y, 50, 16)
            )
            normal = unit(xyz(s * r, 1 - d, -c * r))
            return to3(x, Y, z) + shade(normal, offset * SCALE), normal

        def hair_color(t, y):
            p, _ = coord(t, y)
            x = p[..., 0] / SCALE
            z = p[..., 2] / SCALE + ORIGIN_Z
            # Sample large three-quarter view, background and exposed skin excluded.
            u = 1162 + 2.91 * (-x * cos(0.46) + (z - 495) * sin(0.46))
            v = 14 + (y - 39) * 2.57
            high = self.sample(u, v)
            back = self.sample(762 + x, y)
            profile = self.sample(z, y)
            base = np.array([40.0, 33.0, 31.0])

            def clean(c):
                return mix(base, c, smooth(c[..., 0], 90, 57) * smooth(c[..., 0], 10, 24))

            col = mix(clean(back), clean(profile), smooth(abs(sin(t)), 0.45, 0.98))
            col = mix(col, clean(high), smooth(cos(t + 0.46), 0.18, 0.79) * smooth(y, 112, 88))
            col = mix(base, col, 0.84)
            return col * 1.02

        # Build the scalp from evenly spaced arclengths on each meridian.
        def cap(t, v):
            return 39 + 61 * (1 - cos((0.00005 + 0.99995 * v) * np.arccos(1 - (edge(t) - 39) / 61)))

        u, v = uv(151, 47)
        t = (u - 0.5) * 2 * pi
        y = cap(t, v)
        pos, N = coord(t, y)
        U, V = uv(1008, 708)
        T = (U - 0.5) * 2 * pi
        Y = cap(T, V)
        rgb = hair_color(T, Y)
        # The outer fibres sweep diagonally from the crown and curl near the fringe.
        f = smooth(cos(T), 0.05, 0.78)
        flow = (
            T
            + f
            * (
                0.0109 * (Y - 80)
                + 0.080 * sin(0.19 * Y + 0.58 * sin(5 * T))
                + 0.013 * sin(0.285 * Y - 3 * T)
            )
            + 0.076 * sin(Y * 0.16 + T * 4)
        )

        def strand(t, y, k, s):
            samples = rng.standard_normal((s, k)).astype("f")
            return cv2.remap(
                samples,
                ((t / (2 * pi) + 0.5) * k).astype("f"),
                (y * s / 170).astype("f"),
                cv2.INTER_CUBIC,
                borderMode=cv2.BORDER_WRAP,
            )

        field = (
            1
            + 0.085 * strand(flow, Y, 67, 9)
            + 0.061 * strand(flow, Y, 194, 10)
            + 0.16 * strand(flow, Y, 635, 18)
        )
        field *= 1 - 0.15 * smooth(V, 0.93, 1)
        self.surface(mat, pos, HEAD, shade(rgb, field), True, True, (1008, 708), 0.95)

        def soften(N, factor):
            v = self.parts[mat][-1][1].reshape(N.shape)
            v[:] = unit(mix(v, N, factor))

        soften(N, 0.31)
        # Rounded underturn and short soft roots near the temples.
        u, v = uv(151, 7)
        t = (u - 0.5) * 2 * pi
        P, N = coord(t, edge(t))
        q = P.copy()
        q[..., 0] *= 0.76
        q[..., 2] = q[..., 2] * 0.68 - 13
        q[..., 1] += 25
        roll = mix(P, q, 1 - cos(v * pi / 2))
        roll[..., 1] -= sin(v * pi) * 3.5
        self.surface(
            mat, roll, HEAD, shade(hair_color(t, edge(t)), 0.89 - 0.42 * v), True, True, (670, 20), 1
        )

        # The root and tip of every lock are governed by the same underlying scalp.
        def lock(center, finish, length, width, sweep, lift, tone, phase, kind):
            n, m = [(5, 14), (4, 11), (2, 9)][kind]
            u, v = uv(n, m)
            end = finish
            y = end - length * (1 - v)
            f = smooth(cos(center), 0.0, 0.77)
            curl = (0.048 + 0.064 * f) * sin(pi * v) * sin(3.6 * v + 0.6 * phase)
            t = center + sweep * (1 - v) + curl
            taper = 0.025 + sin(pi * v**0.78) ** 0.67
            a = t + (u - 0.5) * width * taper
            Y = y + 0.7 * (u - 0.5) * taper
            # Keep waves attached where the temple hairline turns sharply.
            Y = np.minimum(Y, edge(a) + np.maximum(0, end - edge(center)) * v**7)
            h = (
                lift * (0.28 + 0.72 * sin(u * pi)) * sin(v * pi) ** 0.74
                - 0.52 * (1 - smooth(v, 0.0, 0.24))
                - 0.38 * (1 - sin(pi * u))
                + 0.045 * v
            )
            p, N = coord(a, Y, h)
            p[..., 0] -= (v**5) * f * (0.86 + kind * 0.6)
            p[..., 2] += v**4 * f * 0.95
            tu, tv = uv([37, 17, 7][kind], [82, 52, 35][kind])
            s = tu + 0.04 * sin(phase + tv * 5)
            base = hair_color(a, Y)
            roots = cv2.resize(
                blur(base, (1, 1, 0)).astype("f"), (tu.size, tv.size), interpolation=cv2.INTER_CUBIC
            )
            roots = mix(roots, [42.0, 36.0, 33.0], 0.23)
            roots = shade(roots, 0.947 + 0.116 * sin(pi * tv) - 0.13 * smooth(tv, 0.88, 1))
            streaks = rng.normal(0, 0.129, (1, tu.size)).astype("f")
            streaks = cv2.remap(
                streaks,
                ((s + tv * 0) * tu.size).astype("f"),
                np.zeros((tv.size, tu.size), "f"),
                cv2.INTER_CUBIC,
                borderMode=cv2.BORDER_WRAP,
            )
            color = shade(
                roots, tone * (0.978 + 0.085 * sin(tu * pi) + streaks + 0.045 * sin(phase + tv * 11))
            )
            self.surface(mat, p, HEAD, color, True, False, (tu.size, tv.size), 0.92)
            soften(N, [0.48, 0.67, 0.82][kind])

        for k, count in enumerate([58, 108, 114]):
            for j in range(count):
                t = (j + rng.random()) * 2 * pi / count - pi
                f = smooth(cos(t), 0.02, 0.79)
                if k == 2 and j % 2 == 0:
                    t = rng.uniform(-0.83, 0.83)
                    f = 1.0
                yend = edge(t)
                if k == 0:
                    end = yend - rng.uniform(0.1, 7)
                    length = rng.uniform(22, 42)
                    width = rng.uniform(0.097, 0.21)
                elif k == 1:
                    end = yend + rng.uniform(-0.5, 2.57) if j % 3 else rng.uniform(60, min(yend, 104))
                    length = rng.uniform(13, 32)
                    width = rng.uniform(0.032, 0.097)
                else:
                    end = yend + rng.uniform(0.08, 1.8) if j % 3 else rng.uniform(58, yend)
                    length = rng.uniform(7, 25)
                    width = rng.uniform(0.004, 0.018)
                sweep = f * rng.uniform(0.12, 0.48) + rng.uniform(-0.095, 0.095)
                lock(
                    t,
                    end,
                    min(length, end - 42),
                    width,
                    sweep,
                    rng.uniform(0.8, 1.66),
                    rng.uniform(0.92, 1.09),
                    rng.uniform(0, 2 * pi),
                    k,
                )

        # Widen the sweeps across the crown in silhouette.
        for j in range(47):
            angle = 2 * pi * (j + rng.random()) / 47 - pi
            end = rng.uniform(51, 72)
            lock(
                angle,
                end,
                end - rng.uniform(39.6, 42),
                rng.uniform(0.112, 0.31),
                rng.uniform(0.26, 0.83),
                rng.uniform(1.0, 2.75),
                rng.uniform(0.94, 1.18),
                rng.uniform(0, 2 * pi),
                j % 2,
            )


def encode_mesh(p):
    """Keep UVs and weights at 16-bit precision, with an exact weight sum."""
    if not all(np.isfinite(a).all() for a in p.values()):
        raise ValueError("Non-finite attribute in head geometry")
    weights = p["WEIGHTS_0"]
    weights = np.rint(weights / weights.sum(1, keepdims=True) * 65535)
    weights[np.arange(len(weights)), weights.argmax(1)] += 65535 - weights.sum(1)
    indices = p["indices"]
    return {
        "POSITION": p["POSITION"].astype("<f4"),
        "NORMAL": p["NORMAL"].astype("<f4"),
        "TEXCOORD_0": np.rint(p["TEXCOORD_0"] * 65535).astype("<u2"),
        "WEIGHTS_0": weights.astype("<u2"),
        "JOINTS_0": np.where(weights == 0, 0, p["JOINTS_0"]).astype("u1"),
        "indices": indices.reshape(-1).astype("<u2" if indices.max() < 65536 else "<u4"),
    }


def write_glb(rig, head, output):
    """Replace only the dedicated head data. Preserve the body and animation bytes."""
    doc = rig.doc
    joints = doc["skins"][0]["joints"]
    if len(joints) != 23 or [doc["nodes"][i]["name"] for i in joints[2:5]] != ["Chest", "Neck", "Head"]:
        raise ValueError("Expected Lin's 23-joint rig")
    if len(doc["meshes"]) != 1 or [m["name"] for m in doc["materials"]] != [
        "Skin",
        "high-poly",
        "CombedLocks",
        "Hands",
        "R01_casualsuit",
        "R01Camera",
        "R01Strap",
    ]:
        raise ValueError("Expected the fitted Lin GLB with separate hands")
    primitives = doc["meshes"][0]["primitives"]
    if sorted(p["material"] for p in primitives) != list(range(len(doc["materials"]))):
        raise ValueError("Expected a separate primitive for each material")
    data = {}
    for prim in primitives:
        material = doc["materials"][prim["material"]]
        name = material["name"]
        if name not in head.parts:
            continue
        mesh, image = head.pack(name)
        tex = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
        im = doc["images"][doc["textures"][tex]["source"]]
        data[im["bufferView"]] = image
        for key, a in encode_mesh(mesh).items():
            idx = prim["indices"] if key == "indices" else prim["attributes"][key]
            acc = doc["accessors"][idx]
            view = doc["bufferViews"][acc["bufferView"]]
            if acc.get("byteOffset", 0) or "byteStride" in view or acc["bufferView"] in data:
                raise ValueError("Expected separate contiguous head buffers")
            acc["count"] = len(a)
            acc["componentType"] = {"<f4": 5126, "<u4": 5125, "<u2": 5123, "|u1": 5121}[a.dtype.str]
            if key == "POSITION":
                acc.update(min=a.min(0).tolist(), max=a.max(0).tolist())
            data[acc["bufferView"]] = a.tobytes()

    blob = bytearray()
    for idx, view in enumerate(doc["bufferViews"]):
        start = view.get("byteOffset", 0)
        b = data[idx] if idx in data else rig.bin[start : start + view["byteLength"]]
        view.update(byteOffset=len(blob), byteLength=len(b))
        blob.extend(b)
        blob.extend(bytes(-len(blob) % 4))
    doc["buffers"][0]["byteLength"] = len(blob)
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    with output.open("wb") as out:
        out.write(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(blob), len(header), b"JSON"))
        out.write(header)
        out.write(struct.pack("<I4s", len(blob), b"BIN\0"))
        out.write(blob)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference", type=Path, default=ROOT / "review/evidence/lin-che/reference.png")
    parser.add_argument("--body", type=Path, default=ROOT / "assets/characters/approved/lin.glb")
    parser.add_argument("--output", type=Path, default=ROOT / "build/lin/lin.glb")
    args = parser.parse_args()
    if args.output.resolve() in (args.body.resolve(), args.reference.resolve()):
        parser.error("Use a separate output file")
    image = args.reference.read_bytes()
    if hashlib.sha256(image).hexdigest() != REFERENCE_SHA:
        parser.error("This set of landmarks needs the original R01 reference sheet")
    cv2.setNumThreads(1)
    ref = cv2.imdecode(np.frombuffer(image, np.uint8), cv2.IMREAD_COLOR)
    head = Head(ref[:, :, ::-1].copy())
    head.build()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    write_glb(Glb(args.body), head, args.output)
    print(args.output, hashlib.sha256(args.output.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
