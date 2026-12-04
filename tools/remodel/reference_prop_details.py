"""Machined, stamped and flexible profiles for the Blender school-object workshop, in metres."""

from math import cos, sin, pi, tau, exp
import numpy as np

from reference_props import Object, WHITE, items
from reference_vehicle import vehicle_models


def skin(obj, finish, rows, tint=WHITE, close=False, flip=False):
    """Smooth a formed sheet across its drawn cross-sections; keep the mapping seam continuous."""
    n = len(rows[0])
    rows = np.asarray(rows)
    normals = np.empty_like(rows)
    for i, row in enumerate(rows):
        along = rows[min(i + 1, len(rows) - 1)] - rows[max(i - 1, 0)]
        around = np.roll(row, -1, axis=0) - np.roll(row, 1, axis=0)
        ns = np.cross(around, along)
        normals[i] = ns / np.maximum(1e-12, np.linalg.norm(ns, axis=1))[:, None] * (-1 if flip else 1)
    for i in range(len(rows) - 1):
        for j in range(n):
            k = (j + 1) % n
            corners = [(i, j), (i, k), (i + 1, k), (i + 1, j)]
            uv = [
                (j / n, i / (len(rows) - 1)),
                ((j + 1) / n, i / (len(rows) - 1)),
                ((j + 1) / n, (i + 1) / (len(rows) - 1)),
                (j / n, (i + 1) / (len(rows) - 1)),
            ]
            if flip:
                corners.reverse()
                uv.reverse()
            obj.part(finish).face([rows[a, b] for a, b in corners], tint, [normals[a, b] for a, b in corners], uv)
    if close:
        obj.part(finish).face(rows[0] if flip else rows[0][::-1], tint)
        obj.part(finish).face(rows[-1][::-1] if flip else rows[-1], tint)


def revolve(obj, key, profile, axis="y", center=(0, 0, 0), n=32, tint=WHITE, deflect=None, close=True):
    """Use angular rings, including non-circular deformed rings, about a local Y or Z spindle."""
    rows = []
    for r, h in profile:
        ring = []
        for i in range(n):
            a = tau * i / n
            rr, hh = (r, h) if deflect is None else deflect(a, r, h)
            xp = rr * cos(a)
            yp = rr * sin(a)
            coord = (xp, hh, -yp) if axis == "y" else (xp, yp, hh)
            ring.append(tuple(x + y for x, y in zip(center, coord)))
        rows.append(ring)
    skin(obj, key, rows, tint, close)


def torch():
    obj = Object(9)
    base = (0, 0.04, 0)
    revolve(
        obj,
        "K01",
        [
            (0.023, 0.097),
            (0.026, 0.094),
            (0.027, 0.09),
            (0.027, 0.082),
            (0.024, 0.078),
            (0.023, -0.052),
            (0.025, -0.059),
            (0.033, -0.067),
            (0.037, -0.074),
            (0.039, -0.083),
            (0.040, -0.107),
            (0.0395, -0.116),
            (0.040, -0.120),
            (0.039, -0.124),
            (0.0365, -0.125),
            (0.0354, -0.122),
            (0.0354, -0.118),
        ][::-1],
        "z",
        base,
        36,
        close=False,
    )
    for h in [-0.108, -0.102, -0.096, -0.09, -0.084, 0.077, 0.082, 0.087]:
        r = 0.0395 if h < 0 else 0.0262
        revolve(
            obj,
            "K01",
            [
                (r - 0.0012, h - 0.0014),
                (r + 0.0005, h - 0.0005),
                (r + 0.0005, h + 0.0006),
                (r - 0.0012, h + 0.0013),
            ],
            "z",
            base,
            32,
            "879195",
            close=False,
        )

    # Diamond-knurl the grip. Each ridge's four faces meet at a raised crown.
    def knurl(a, z, r):
        return (r * cos(a), 0.04 + r * sin(a), z)

    for j in range(11):
        for i in range(26):
            a = tau * (i + 0.5 * (j % 2)) / 26
            step = tau / 26
            z = -0.048 + 0.011 * j
            ring = [
                knurl(a - step / 2, z, 0.0236),
                knurl(a, z - 0.0056, 0.0236),
                knurl(a + step / 2, z, 0.0236),
                knurl(a, z + 0.0056, 0.0236),
            ]
            tip = knurl(a, z, 0.02465)
            for k in range(4):
                obj.part("K01").face([ring[k], ring[(k + 1) % 4], tip], "ccd2d0")
    # One continuous, concave, fluted reflector. The lens and diode have their own live slots.
    revolve(
        obj,
        "K06",
        [
            (0.0348, -0.122),
            (0.0328, -0.12),
            (0.028, -0.1175),
            (0.020, -0.1134),
            (0.010, -0.1095),
            (0.005, -0.109),
        ][::-1],
        "z",
        base,
        36,
        "c5c8b9",
        lambda a, r, h: (r + 0.00030 * cos(18 * a), h),
        False,
    )
    # The visible reflected rings are ridges cut into the metal, placed behind the clear lens.
    focus = [
        (0.005, -0.109),
        (0.010, -0.1095),
        (0.020, -0.1134),
        (0.028, -0.1175),
        (0.0328, -0.12),
        (0.0348, -0.122),
    ]
    rr, zz = zip(*focus)
    for ratio in (0.27, 0.39, 0.51, 0.64, 0.76, 0.86, 0.94):
        r = 0.0341 * ratio
        z = float(np.interp(r, rr, zz))
        revolve(
            obj,
            "K06",
            [(r - 0.00038, z + 0.00012), (r, z - 0.00055), (r + 0.00037, z - 0.00010)],
            "z",
            base,
            32,
            "cfd5cb" if ratio < 0.80 else "f3f0db",
            close=False,
        )
    for k in range(20):
        a = tau * k / 20
        b = a + tau / 52
        p0 = (0.008 * cos(a), 0.04 + 0.008 * sin(a), -0.1097)
        p1 = (0.0318 * cos(a), 0.04 + 0.0318 * sin(a), -0.1203)
        p2 = (0.0318 * cos(b), 0.04 + 0.0318 * sin(b), -0.1203)
        obj.part("K06").face([p2, p1, p0], "f1efe0" if k % 3 else "969f9b")
    revolve(obj, "L02", [(0.0047, -0.109), (0.0044, -0.1105), (0.0027, -0.1114)][::-1], "z", base, 16, "efe1a1")
    revolve(
        obj,
        "K02",
        [(0.0343, -0.1222), (0.034, -0.123), (0.026, -0.1247), (0.014, -0.1253), (0.001, -0.1255)][::-1],
        "z",
        base,
        36,
        "dce2dd",
        close=False,
    )
    revolve(obj, "K01", [(0.024, 0.094), (0.024, 0.0965), (0.020, 0.0975)], "z", base, 26, "656f70")
    obj.round_box("N04", 0, 0.063, -0.048, 0.014, 0.003, 0.019, 0.004, "656a68")
    for z in [-0.052, -0.049, -0.046, -0.043]:
        obj.box("N04", (0, 0.0663, z), (0.009, 0.0008, 0.0008), "a3aba5")
    return obj


def container(name):
    m = Object(9)
    if name == "can":

        def dents(a, r, h):
            # The crushed waist changes sides at the shoulder; the rolled metal rim remains round.
            squeeze = 0.0135 * exp(-(((h - 0.057) / 0.030) ** 2)) * max(0, cos(a - 0.18)) ** 3
            squeeze += 0.007 * exp(-(((h - 0.080) / 0.012) ** 2)) * max(0, cos(a + 1.73)) ** 2
            buckle = 0.0016 * sin(5 * a + 1.4) * exp(-(((h - 0.043 - 0.011 * sin(a)) / 0.013) ** 2))
            return r - squeeze + buckle, h + 0.0019 * sin(a - 0.7) * min(1, h / 0.115)

        profile = [
            (0.022, 0),
            (0.028, 0.0015),
            (0.030, 0.004),
            (0.030, 0.007),
            (0.032, 0.013),
            (0.032, 0.025),
            (0.032, 0.039),
            (0.032, 0.053),
            (0.032, 0.064),
            (0.032, 0.08),
            (0.032, 0.095),
            (0.031, 0.103),
            (0.029, 0.108),
            (0.027, 0.111),
            (0.027, 0.114),
        ]
        revolve(m, "K07", profile, n=32, tint="ff9fa9", deflect=dents, close=False)
        # Rolled rims and concave pressed lid; the tab is an open annulus pressed from aluminium.
        revolve(
            m,
            "K06",
            [
                (0.026, 0.112),
                (0.028, 0.1126),
                (0.0285, 0.115),
                (0.0274, 0.1165),
                (0.0257, 0.1162),
                (0.0249, 0.114),
                (0.023, 0.113),
            ],
            n=32,
            deflect=dents,
            close=False,
        )
        revolve(m, "K06", [(0.022, 0), (0.027, 0.0009), (0.028, 0.0022), (0.027, 0.0031)], n=28, close=False)
        lid = []
        for rx, rz, offset, h in [
            (0.023, 0.023, 0, 0.113),
            (0.017, 0.018, -0.002, 0.1132),
            (0.0075, 0.009, -0.009, 0.1134),
            (0.0068, 0.0086, -0.009, 0.1127),
            (0.0066, 0.0084, -0.009, 0.1095),
        ]:
            row = []
            for i in range(32):
                a = tau * i / 32
                _, height = dents(a, rx, h)
                row.append((rx * cos(a), height, offset - rz * sin(a)))
            lid.append(row)
        skin(m, "K06", lid, "e3e1d1")
        m.rod("N02", (0, 0.101, -0.007), (0, 0.102, -0.007), 0.015, tint="555e56", n=18)
        m.rod("K06", (0, 0, 0), (0, 0.0005, 0), 0.022, tint="acae9c", n=24)
        m.ring("K06", 0.001, 0.116, 0.003, 0.0066, 0.0105, 0.00145, "c6c7b7", 20)
        m.rod("K06", (0, 0.1137, -0.004), (0, 0.116, -0.004), 0.0022, n=16)
    elif name == "bottle":

        def foot(a, r, h):
            f = max(0, 1 - h / 0.028)
            hill = 0.5 + 0.5 * cos(5 * a + 0.28)
            d = 0.002 * sin(3 * a + 0.4) * exp(-(((h - 0.095) / 0.023) ** 2))
            return r - f * 0.0061 * hill + d, h + f * 0.0085 * hill

        profile = [
            (0.009, 0.004),
            (0.022, 0.0004),
            (0.030, 0.0003),
            (0.033, 0.006),
            (0.034, 0.014),
            (0.032, 0.021),
            (0.0326, 0.026),
        ]
        for j in range(5):
            h = 0.030 + 0.0154 * j
            profile.extend(
                [(0.0336, h), (0.034, h + 0.003), (0.0321, h + 0.0051), (0.033, h + 0.0072), (0.034, h + 0.0093)]
            )
        profile.extend(
            [
                (0.034, 0.111),
                (0.033, 0.122),
                (0.030, 0.133),
                (0.024, 0.144),
                (0.017, 0.151),
                (0.013, 0.156),
                (0.012, 0.168),
                (0.013, 0.174),
            ]
        )
        revolve(m, "K08", profile, n=35, deflect=foot)
        revolve(m, "K08", [(0.012, 0.159), (0.015, 0.160), (0.015, 0.1616), (0.012, 0.1623)], n=30, close=False)
        revolve(
            m,
            "N02",
            [
                (0.0133, 0.167),
                (0.0155, 0.1677),
                (0.0155, 0.1693),
                (0.0143, 0.17),
                (0.0156, 0.1715),
                (0.0156, 0.1818),
                (0.0147, 0.184),
                (0.012, 0.185),
            ],
            n=40,
            tint="9cae9f",
            deflect=lambda a, r, h: (r + (0.00055 * cos(20 * a) if 0.171 < h < 0.183 else 0), h),
        )
    else:
        revolve(
            m,
            "O06",
            [
                (0.0095, 0.001),
                (0.013, 0.002),
                (0.014, 0.004),
                (0.014, 0.055),
                (0.0138, 0.06),
                (0.012, 0.065),
                (0.008, 0.068),
                (0.006, 0.071),
                (0.006, 0.081),
            ],
            n=26,
        )
        revolve(
            m,
            "N02",
            [(0.006, 0.078), (0.007, 0.0785), (0.0073, 0.081), (0.0073, 0.087), (0.0065, 0.089)],
            n=24,
            tint="899488",
        )
    return m


def refine_key(obj, name):
    # Stamped flat bow with a through hole, a rolled shoulder, and continuous cut teeth.
    rows = []
    for ax, az, x, y in [
        (0.006, 0.005, -0.037, 0.0071),
        (0.0066, 0.0057, -0.037, 0.0082),
        (0.0177, 0.0143, -0.032, 0.0082),
        (0.019, 0.015, -0.032, 0.0071),
        (0.019, 0.015, -0.032, 0.0036),
        (0.0175, 0.014, -0.032, 0.0026),
        (0.0066, 0.0057, -0.037, 0.0026),
        (0.006, 0.005, -0.037, 0.0036),
        (0.006, 0.005, -0.037, 0.0071),
    ]:
        rows.append([(x + ax * cos(tau * i / 24), y, az * sin(tau * i / 24)) for i in range(24)])
    skin(obj, "K05", rows, flip=False)
    # Trace full profile avoiding a fan across the tooth notches.
    upper = [
        (-0.020, -0.004),
        (-0.012, -0.006),
        (-0.009, -0.0065),
        (-0.006, -0.0045),
        (0.036, -0.0045),
        (0.043, -0.002),
        (0.038, 0.002),
        (0.034, 0.002),
        (0.031, 0.006),
        (0.028, 0.006),
        (0.026, 0.002),
        (0.023, 0.002),
        (0.019, 0.008),
        (0.017, 0.008),
        (0.014, 0.004),
        (0.011, 0.004),
        (0.008, 0.009),
        (0.005, 0.009),
        (0.002, 0.005),
        (-0.006, 0.005),
        (-0.006, 0.008),
        (-0.012, 0.008),
        (-0.014, 0.005),
        (-0.020, 0.004),
    ]
    obj.slab("K05", upper, 0.0033, 0.0042, "c1b58b")
    obj.path(
        "K05",
        [(-0.011, 0.008, -0.0018), (0.003, 0.008, -0.0027), (0.031, 0.008, -0.0027), (0.038, 0.0078, -0.0017)],
        0.00055,
        "837c67",
        6,
    )


def paper_details(obj, name):
    if name in ("notebook", "hw"):
        for i in range(6):
            y = 0.0053 + 0.00165 * i
            x = 0.074
            obj.path(
                "J02", [(x, y, -0.101), (x + 0.0009 * sin(i), y + 0.0002, 0), (x, y, 0.101)], 0.00028, "b5a991", 4
            )
        # Book block has individually convex page edges and two corners curl away from the cover.
        for i in range(3):
            z = 0.105 + 0.0005 * i
            y = 0.006 + 0.003 * i
            obj.part("J02").face(
                [(-0.068, y, z), (0.068, y, z), (0.071, y + 0.0012, z - 0.0001), (-0.068, y + 0.0005, z)],
                "c8bda9",
            )
    elif name == "envelope":
        obj.path(
            "J03",
            [
                (-0.103, 0.0125, -0.06),
                (-0.032, 0.018, -0.007),
                (0, 0.0185, 0.014),
                (0.036, 0.017, -0.009),
                (0.106, 0.0125, -0.062),
            ],
            0.00078,
            "927d61",
            5,
        )
        for side in (-1, 1):
            obj.path(
                "J03",
                [(side * 0.103, 0.0103, 0.061), (side * 0.047, 0.01045, 0.019), (side * 0.030, 0.0109, 0.003)],
                0.00045,
                "b9a07c",
                4,
            )
    elif name in ("map", "atlas"):
        # The printed map has a slightly fibrous, deckled free edge.
        for j in range(4):
            y = 0.023 if j % 2 else 0.002
            other = 0.002 if j % 2 else 0.023
            for v in (0, 1):
                points = []
                for k in range(9):
                    u = k / 8
                    x = -0.16 + (j + u) * 0.08
                    h = (
                        y
                        + (other - y) * u
                        + 0.0017 * sin(v * tau + j * 0.22 + 0.22 * u)
                        + 0.0026 * (0.52 + 0.48 * cos(x * 42))
                    )
                    points.append((x, h - 0.00016, (v - 0.5) * 0.23 + 0.00049 * sin(x * 232)))
                obj.path("J08", points, 0.00032, "999e8d", 4)
    elif name == "paper":
        obj.path(
            "J01",
            [(0, 0.044, -0.144), (0.0009, 0.049, -0.045), (0, 0.063, 0.081), (0, 0.068, 0.111)],
            0.00045,
            "aaab98",
            4,
        )
    elif name not in ("card", "campus_print"):
        obj.part("J01").face(
            [(-0.069, 0.0065, 0.089), (-0.063, 0.0095, 0.100), (-0.050, 0.0064, 0.098)], "d6cdbc"
        )


def detailed_objects():
    models = items()
    models["torch"] = torch()
    for name in ("can", "bottle", "vial"):
        models[name] = container(name)
    for name in ("key", "broadcastkey", "archivekey", "roomkey"):
        refine_key(models[name], name)
    for name in (
        "notebook",
        "hw",
        "atlas",
        "map",
        "memo",
        "leave",
        "seal",
        "notice_fake",
        "notice1",
        "notice2",
        "notice3",
        "notice4",
        "paper",
        "envelope",
    ):
        paper_details(models[name], name)
    latch = models["cabinet_latch"]
    for x in [-0.018, 0.018]:
        for y in [-0.025, 0.025]:
            latch.part("N02").beam(
                (x - 0.0016, y - 0.0012, 0.00462), (x + 0.0016, y + 0.0012, 0.00462), 0.00062, 0.0003, "4f5854"
            )
    latch.path(
        "K06",
        [
            (-0.013, 0.014, 0.009),
            (-0.013, 0.022, 0.009),
            (-0.011, 0.026, 0.008),
            (0.011, 0.026, 0.008),
            (0.013, 0.022, 0.009),
            (0.013, 0.014, 0.009),
        ],
        0.0012,
        "c8c7b7",
        6,
    )
    # USB shell has two real openings on its face and a recessed insulating blade.
    usb = models["usb"]
    del usb.parts["K06"]
    for y in [0.003, 0.010]:
        usb.box("K06", (0.016, y, 0), (0.018, 0.0008, 0.014), "c4c8c3")
    for z in [-0.0068, 0.0068]:
        usb.box("K06", (0.016, 0.0065, z), (0.018, 0.0065, 0.00065), "9ea7a0")
    usb.box("K04", (0.015, 0.0052, 0), (0.016, 0.0029, 0.012), "555e59")
    for z in [-0.003, 0.003]:
        usb.box("N02", (0.019, 0.01043, z), (0.003, 0.0002, 0.0028), "545e58")
    battery = models["battery"]
    for z0, z1 in [(-0.024, -0.015), (0.013, 0.023)]:
        revolve(
            battery,
            "N02",
            [(0.0121, z0), (0.0122, z0 + 0.0004), (0.0122, z1 - 0.0004), (0.0121, z1)],
            "z",
            (0, 0.013, 0),
            18,
            "8d9893",
            close=False,
        )
    revolve(
        battery,
        "N04",
        [(0.009, 0.026), (0.0094, 0.0262), (0.009, 0.0267)],
        "z",
        (0, 0.013, 0),
        18,
        "83918a",
        close=False,
    )
    phone = models["phone"]
    phone.box("K01", (0.0382, 0.0054, -0.027), (0.0012, 0.003, 0.017), "9faaa5")
    phone.box("K01", (-0.0383, 0.0054, -0.021), (0.0012, 0.003, 0.023), "9faaa5")
    for i in range(5):
        phone.box("N02", (-0.019 + i * 0.0036, 0.0057, 0.075), (0.0016, 0.0015, 0.0006), "525b58")
    return models


def headlamp(obj, side, low):
    # A drawn section of the wraparound glass, with a sealed perimeter at the bumper,
    # convex fluted cover, two separate optical bowls and a stamped reflector behind it.
    controls = np.array(
        [
            (0.260, 1.901, 0.608, 0.616),
            (0.279, 1.902, 0.591, 0.638),
            (0.326, 1.902, 0.567, 0.652),
            (0.438, 1.901, 0.557, 0.678),
            (0.540, 1.887, 0.559, 0.702),
            (0.650, 1.861, 0.568, 0.716),
            (0.712, 1.817, 0.590, 0.733),
            (0.758, 1.769, 0.620, 0.741),
            (0.789, 1.716, 0.661, 0.739),
            (0.809, 1.659, 0.693, 0.720),
            (0.813, 1.64, 0.705, 0.710),
        ]
    )
    knots = (controls[:, 0] - controls[0, 0]) / (controls[-1, 0] - controls[0, 0])

    def pt(u, v, depth):
        u = float(np.clip(u, 0, 1))
        v = float(np.clip(v, 0, 1))
        z = controls[0, 0] + u * (controls[-1, 0] - controls[0, 0])
        x, base, top = (float(np.interp(u, knots, controls[:, c])) for c in (1, 2, 3))
        j = min(len(knots) - 2, max(0, np.searchsorted(knots, u, side="right") - 1))
        tangent = controls[j + 1, :2] - controls[j, :2]
        norm = np.array([tangent[0], -tangent[1]]) / np.linalg.norm(tangent)
        return (x + depth * norm[0], base + (top - base) * v, side * (z + depth * norm[1]))

    def face(code, points, tint):
        obj.part(code).face(points if side < 0 else points[::-1], tint)

    n = 15 if low else 27
    columns = np.linspace(0, 1, n + 1)
    for i, (a, b) in enumerate(zip(columns, columns[1:])):
        face("K06", [pt(a, 0, 0.004), pt(b, 0, 0.004), pt(b, 1, 0.004), pt(a, 1, 0.004)], "a5b0a4")
        for v in range(3):
            v0, v1 = v / 3, (v + 1) / 3

            def outer(u, h):
                return pt(u, h, 0.018 + 0.006 * sin(pi * h) * sin(pi * u))

            face("N09", [outer(a, v0), outer(b, v0), outer(b, v1), outer(a, v1)], "e1e4d8" if i % 3 else "c6d5cd")
        if not low and 0 < i < n - 1:
            obj.path(
                "K06",
                [pt(a + 0.002, 0.09, 0.009), pt(a, 0.33, 0.012), pt(a + 0.002, 0.53, 0.008)],
                0.0011,
                "d0d3c4",
                4,
            )
    border = [pt(u, 0.005, 0.018) for u in columns] + [pt(u, 0.995, 0.018) for u in reversed(columns)]
    obj.path("N02", border + [border[0]], 0.0033, "6f766d", 5)
    for center, ru, rv in [(0.36, 0.105, 0.38), (0.76, 0.076, 0.33)]:
        angular = 12 if low else 24

        def reflector(theta, r, depth):
            return pt(center + cos(theta) * ru * r, 0.50 + sin(theta) * rv * r, depth)

        pts = []
        for k in range(angular):
            a = tau * k / angular
            b = tau * (k + 1) / angular
            corners = [
                reflector(a, 0.14, 0.009),
                reflector(a, 0.97, 0.015),
                reflector(b, 0.97, 0.015),
                reflector(b, 0.14, 0.009),
            ]
            face("K06", corners, ["dfe1d1", "9ca99e", "e6e9d9", "b4c2b7"][k % 4])
            pts.append(reflector(a, 1, 0.0155))
        obj.path("K06", pts + [pts[0]], 0.0018, "d8dacc", 5)
        bulb = [reflector(tau * k / 12, 0.16, 0.017) for k in range(12)]
        face("L02", bulb, "d5ceb5")


def detailed_vehicle():
    models = vehicle_models()
    for name in ("sedan", "sedan_low"):
        obj = models[name]
        low = name.endswith("low")
        n = 14 if low else 30
        for side in (-1, 1):
            # Long shut lines sit directly on the crowned pressings. Rim beads have a concave lip around the spokes.
            obj.path(
                "N02",
                [
                    (0.961, 0.885, side * 0.63),
                    (1.128, 0.886, side * 0.61),
                    (1.354, 0.857, side * 0.57),
                    (1.57, 0.813, side * 0.50),
                    (1.727, 0.758, side * 0.43),
                    (1.805, 0.709, side * 0.40),
                ],
                0.0027,
                "636b67",
                4,
            )
            for x in [-1.2, 1.24]:
                z = side * 0.77
                profile = [
                    (0.163, side * 0.096),
                    (0.175, side * 0.098),
                    (0.179, side * 0.103),
                    (0.177, side * 0.106),
                    (0.170, side * 0.107),
                    (0.165, side * 0.104),
                ]
                if side < 0:
                    profile.reverse()
                revolve(obj, "K06", profile, "z", (x, 0.32, z), n, "b7bdb3", close=False)
                for i in range(5):
                    a = tau * i / 5
                    dx = 0.055 * cos(a)
                    dy = 0.055 * sin(a)
                    obj.rod(
                        "K06",
                        (x + dx, 0.32 + dy, z + side * 0.097),
                        (x + dx, 0.32 + dy, z + side * 0.106),
                        0.008,
                        0.0066,
                        "9b9e90",
                        6,
                    )
            headlamp(obj, side, low)
    dash = models["dashboard"]

    # Die-formed instrument hood: a curved upholstered brow casts shade over the two gauges.
    def brow(x, forward):
        t = abs(x / 0.166)
        return (x, -0.121 - 0.043 * t**2 - (0.006 if forward else 0), -0.608 if forward else -0.693)

    for i in range(16):
        x0 = -0.166 + i * 0.332 / 16
        x1 = x0 + 0.332 / 16
        dash.part("N02").face([brow(x0, False), brow(x0, True), brow(x1, True), brow(x1, False)], "777e75")
    dash.path("N02", [brow(-0.166 + i * 0.332 / 20, True) for i in range(21)], 0.0035, "858c81", 7)
    for x in [-0.057, 0.067]:
        revolve(
            dash,
            "K06",
            [
                (0.0475, -0.623),
                (0.0505, -0.621),
                (0.0518, -0.6185),
                (0.0512, -0.6157),
                (0.0503, -0.6148),
                (0.0483, -0.615),
                (0.0472, -0.616),
                (0.047, -0.618),
            ],
            "z",
            (x, -0.178, 0),
            32,
            "838a80",
            close=False,
        )
    w = models["driver_rim"]
    # Include recessed stitching along the inside of the leather; it follows the actual wheel rotation.
    for i in range(46):
        a = tau * i / 46
        b = a + 0.043
        r = 0.1545
        w.rod(
            "N03",
            (r * sin(a), r * cos(a), 0.0113),
            ((r - 0.0005) * sin(b), (r - 0.0005) * cos(b), 0.0121),
            0.00055,
            tint="adb0a1",
            n=4,
        )
    return models


def fixtures():
    models = {
        name: Object()
        for name in (
            "mirror_frame",
            "mirror_glass",
            "rain_ripple",
            "reagent_meniscus",
            "concrete_fracture",
            "anniversary_cloth",
            "clock_cover",
            "clock_face",
            "paper_sample",
            "paper_sample_notch",
        )
    }

    def rectangle(w, h, r, z):
        points = []
        for k, (cx, cy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
            for j in range(5):
                a = (k + j / 4) * pi / 2
                points.append(((w / 2 - r) * cx + r * cos(a), (h / 2 - r) * cy + r * sin(a), z))
        return points

    frame = models["mirror_frame"]
    glass = models["mirror_glass"]
    skin(
        frame,
        "K06",
        [
            rectangle(w, h, r, z)
            for w, h, r, z in [
                (0.618, 0.818, 0.007, 0.005),
                (0.623, 0.823, 0.009, 0.0093),
                (0.633, 0.833, 0.013, 0.0105),
                (0.643, 0.843, 0.014, 0.007),
                (0.673, 0.873, 0.016, 0.006),
                (0.680, 0.880, 0.019, 0.001),
                (0.679, 0.879, 0.019, -0.011),
                (0.617, 0.817, 0.006, -0.013),
            ]
        ],
        flip=True,
    )
    boundary = rectangle(0.62, 0.82, 0.006, 0.0)
    skin(glass, "L06", [rectangle(0.615, 0.815, 0.007, -0.005), boundary], close=False)
    glass.part("L06").face(
        boundary, WHITE, [(0, 0, 1)] * len(boundary), [(x / 0.62 + 0.5, 0.5 - y / 0.82) for x, y, z in boundary]
    )
    rain = models["rain_ripple"]
    rows = []
    for r, h in [(0.035, 0), (0.041, 0.0009), (0.047, 0.0048), (0.050, 0.0045), (0.055, 0.0012), (0.060, 0)]:
        rows.append(
            [
                (
                    (r + 0.0013 * sin(a * 3)) * cos(a),
                    h * (0.72 + 0.28 * cos(a * 7)),
                    (r + 0.0013 * sin(a * 3)) * sin(a),
                )
                for a in np.linspace(0, tau, 24, endpoint=False)
            ]
        )
    skin(rain, "L07", rows)
    meniscus = models["reagent_meniscus"]
    revolve(
        meniscus,
        "O06",
        [
            (0.023, -0.055),
            (0.0265, -0.054),
            (0.027, -0.051),
            (0.027, 0.052),
            (0.027, 0.056),
            (0.0264, 0.057),
            (0.0252, 0.0552),
            (0.022, 0.0538),
            (0.015, 0.0533),
            (0.0004, 0.0531),
        ],
        n=26,
    )
    crack = models["concrete_fracture"]
    for path, width in [
        (
            [
                (-0.49, -0.20),
                (-0.33, -0.10),
                (-0.22, -0.14),
                (-0.09, -0.04),
                (0.02, 0),
                (0.23, 0.14),
                (0.34, 0.12),
                (0.49, 0.24),
            ],
            0.006,
        ),
        ([(-0.22, -0.14), (-0.24, -0.21), (-0.193, -0.292), (-0.20, -0.34)], 0.0028),
        ([(0.23, 0.14), (0.26, 0.204), (0.359, 0.241), (0.382, 0.298)], 0.0031),
    ]:
        for i, (a, b) in enumerate(zip(path, path[1:])):
            a, b = np.array(a), np.array(b)
            diff = b - a
            orth = np.array([-diff[1], diff[0]]) / np.linalg.norm(diff) * width
            points = [a - orth, b - orth * 0.7, b + orth * 0.7, a + orth]
            crack.part("M05").face(
                [(x, 0.0002, z) for x, z in reversed(points)],
                "b2afa0",
                uv=[(x * 2 + 0.5, z * 2 + 0.5) for x, z in reversed(points)],
            )
            if i in (1, 3):
                middle = a + 0.53 * (b - a) + orth * 2
                crack.part("M05").face(
                    [(a[0], 0.00035, a[1]), (middle[0], 0.0014, middle[1]), (b[0], 0.00035, b[1])], "c3bdaa"
                )
    cloth = models["anniversary_cloth"]

    def fold(u, v):
        fall = sin(pi * u)
        return (
            (u - 0.5) * 13,
            (0.5 - v) * 1.1 - (0.095 + 0.015 * v) * fall,
            (0.032 * sin(u * tau * 5 + 0.14 * v) + 0.028 * v * sin(u * tau * 9 + v)) * fall,
        )

    for i in range(52):
        for j in range(5):
            corners = [(i / 52, j / 5), (i / 52, (j + 1) / 5), ((i + 1) / 52, (j + 1) / 5), ((i + 1) / 52, j / 5)]
            cloth.part("J09").face([fold(u, v) for u, v in corners], WHITE, uv=corners)
    cover = models["clock_cover"]
    revolve(
        cover,
        "P06",
        [
            (0.191, 0),
            (0.191, 0.001),
            (0.188, 0.0034),
            (0.161, 0.008),
            (0.121, 0.013),
            (0.068, 0.0152),
            (0.0004, 0.016),
        ],
        "z",
        n=40,
        close=False,
    )
    dial = models["clock_face"]
    # Pressed metal bezel, yellowed printed dial, individual minute ticks and the frozen 11:40 hands.
    revolve(
        dial,
        "O08",
        [
            (0.193, 0.014),
            (0.208, 0.016),
            (0.213, 0.022),
            (0.212, 0.038),
            (0.207, 0.054),
            (0.204, 0.067),
            (0.201, 0.076),
            (0.196, 0.077),
            (0.191, 0.070),
            (0.191, 0.059),
        ],
        "z",
        n=64,
        tint="999f8c",
        close=False,
    )
    circle = [(0.193 * cos(tau * i / 64), 0.193 * sin(tau * i / 64), 0.060) for i in range(64)]
    dial.part("P03").face(
        circle, "dfd2a8", [(0, 0, 1)] * 64, [(x / 0.386 + 0.5, 0.5 - y / 0.386) for x, y, _ in circle]
    )
    for i in range(60):
        a = tau * i / 60
        ray = np.array([sin(a), cos(a)])
        left = np.array([cos(a), -sin(a)])
        top = ray * 0.171
        lower = ray * (0.149 if i % 5 == 0 else 0.165)
        w = 0.0036 if i % 5 == 0 else 0.0010
        shape = [
            (point[0], point[1], 0.061)
            for point in [lower - left * w, lower + left * w, top + left * w, top - left * w]
        ]
        dial.part("P05").face(shape, "ada88d", [(0, 0, 1)] * 4)
    for a, length, width, z in [
        (8 / 12 * tau, 0.138, 0.0052, 0.068),
        ((11 + 2 / 3) / 12 * tau, 0.091, 0.0068, 0.073),
    ]:
        ray = np.array([sin(a), cos(a)])
        left = np.array([cos(a), -sin(a)])
        shape = [
            ray * (-0.018) - left * width * 0.6,
            ray * 0.010 - left * width,
            ray * length - left * width * 0.27,
            ray * (length + 0.004),
            ray * length + left * width * 0.27,
            ray * 0.010 + left * width,
            ray * (-0.018) + left * width * 0.6,
        ]
        dial.part("P05").face([(p[0], p[1], z) for p in reversed(shape)], "8c8e78", [(0, 0, 1)] * len(shape))
    revolve(
        dial,
        "K05",
        [(0.0062, 0.070), (0.0072, 0.0735), (0.0063, 0.077), (0.002, 0.078)],
        "z",
        n=20,
        tint="948d73",
    )
    for notched in (False, True):
        paper = models["paper_sample_notch" if notched else "paper_sample"]
        outline = [(-0.105, -0.130), (0.105, -0.130), (0.105, 0.130)]
        if notched:
            outline.extend([(0.040 * cos(pi * i / 20), 0.130 - 0.040 * sin(pi * i / 20)) for i in range(21)])
        outline.append((-0.105, 0.130))
        # Concave n-gon with a real die-cut notch; its outline feeds Blender's tessellator.
        front = [(x, y, 0.0007) for x, y in outline]
        back = [(x, y, 0) for x, y in outline]
        paper.part("J01").face(
            front, WHITE, [(0, 0, 1)] * len(front), [(x / 0.21 + 0.5, 0.5 - y / 0.26) for x, y, z in front]
        )
        paper.part("J01").face(back[::-1], "d8cfbb")
        for k in range(len(outline)):
            j = (k + 1) % len(outline)
            paper.part("J01").face([back[k], back[j], front[j], front[k]], "c4b9a5")
    return models
