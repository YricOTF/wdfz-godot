"""Garage saloon and the driver's eye-space instrument panel (metres)."""

from math import cos, sin, tau
import numpy as np
from reference_props import Object, WHITE, blender_build


def sedan(simple):
    m = Object(1.5)
    # Shape the paint skin over a continuous set of transverse sections. The sill
    # cuts up around each tyre, leaving real wheel wells rather than painted circles.
    shape = np.array(
        [
            (-1.894, 0.530, 0.662),
            (-1.875, 0.630, 0.705),
            (-1.81, 0.745, 0.760),
            (-1.68, 0.812, 0.795),
            (-1.48, 0.884, 0.837),
            (-1.10, 0.911, 0.875),
            (-0.66, 0.922, 0.892),
            (-0.12, 0.924, 0.904),
            (0.61, 0.919, 0.903),
            (0.91, 0.912, 0.888),
            (1.24, 0.901, 0.855),
            (1.49, 0.873, 0.812),
            (1.69, 0.822, 0.754),
            (1.79, 0.767, 0.715),
            (1.866, 0.653, 0.674),
            (1.893, 0.495, 0.636),
        ]
    )

    def paint_section(x):
        width = float(np.interp(x, shape[:, 0], shape[:, 1]))
        top = float(np.interp(x, shape[:, 0], shape[:, 2]))
        dist = min(abs(x + 1.20), abs(x - 1.24))
        bottom = 0.304 if dist >= 0.353 else 0.319 + max(0, 0.353**2 - dist**2) ** 0.5
        # A rolled shoulder and a slight bonnet crown catch a fluorescent strip.
        half = [
            (0.0, 0.296),
            (0.65, 0.30),
            (0.90, bottom),
            (0.981, bottom + 0.016),
            (0.995, max(0.475, bottom + 0.047)),
            (1.0, max(top - 0.108, bottom + 0.059)),
            (0.983, top - 0.054),
            (0.939, top - 0.015),
            (0.835, top + 0.001),
            (0.634, top + 0.026),
            (0.34, top + 0.039),
            (0.0, top + 0.045),
        ]
        yz = half + [(-z, y) for z, y in half[-2:0:-1]]
        return np.array([(x, y, z * width) for z, y in yz])

    axes = sorted(
        set(
            [round(x, 4) for x in shape[:, 0]]
            + [round(w + i * 0.353 / 8, 4) for w in (-1.20, 1.24) for i in range(-8, 9)]
            + [round(x, 4) for x in np.linspace(-1.88, 1.88, 22 if simple else 39)]
        )
    )
    skin = np.array([paint_section(x) for x in axes])

    def unit(v):
        return v / max(1e-9, np.linalg.norm(v))

    rows = len(axes)
    cols = skin.shape[1]
    ns = np.zeros_like(skin)
    for i in range(rows):
        for j in range(cols):
            dx = skin[min(i + 1, rows - 1), j] - skin[max(i - 1, 0), j]
            around = skin[i, (j + 1) % cols] - skin[i, (j - 1) % cols]
            ns[i, j] = unit(np.cross(dx, around))
    body = m.part("N01")
    for i in range(rows - 1):
        for j in range(cols):
            k = (j + 1) % cols
            row = [(i, j), (i + 1, j), (i + 1, k), (i, k)]
            body.face([skin[a, b] for a, b in row], WHITE, [ns[a, b] for a, b in row])
    body.face(skin[0], WHITE)
    body.face(skin[-1][::-1], WHITE)
    glass = m.part("K04")
    for side in (-1, 1):

        def side_window(points, key="K04", tint="b5ced0"):
            p = [(x, y, side * z) for x, y, z in points]
            m.part(key).face(p[::-1] if side > 0 else p, tint)

        side_window(
            [
                (-1.22, 0.91, 0.847),
                (-0.93, 1.205, 0.742),
                (-0.68, 1.354, 0.662),
                (-0.49, 1.403, 0.631),
                (0.17, 1.416, 0.631),
                (0.35, 1.385, 0.656),
                (0.59, 1.221, 0.736),
                (0.94, 0.926, 0.841),
            ],
            "N01",
        )
        side_window(
            [
                (-1.09, 0.962, 0.855),
                (-0.868, 1.213, 0.759),
                (-0.664, 1.325, 0.698),
                (-0.451, 1.362, 0.681),
                (-0.291, 1.362, 0.683),
                (-0.29, 0.963, 0.860),
            ]
        )
        side_window(
            [
                (-0.228, 0.963, 0.860),
                (-0.229, 1.362, 0.683),
                (0.177, 1.370, 0.68),
                (0.317, 1.337, 0.697),
                (0.834, 0.975, 0.856),
            ]
        )
        m.part("N02").beam((-0.27, 0.94, side * 0.846), (-0.26, 1.337, side * 0.690), 0.035, 0.034, "3f4848")
        for x in (-0.79, 0.29):
            m.box("N02", (x, 0.78, side * 0.881), (0.131, 0.019, 0.013))
        m.part("N01").beam((0.55, 0.972, side * 0.829), (0.54, 1.00, side * 0.94), 0.036, 0.037, WHITE)
        m.box("N01", (0.55, 1.017, side * 0.957), (0.125, 0.067, 0.065))
        for x in (-1.2, 1.24):
            z = side * 0.77
            radius = 0.311
            arch = [
                (
                    x + 0.355 * cos(i * 3.14159 / 24),
                    0.322 + 0.355 * sin(i * 3.14159 / 24),
                    side * (0.901 if x > 0 else 0.911),
                )
                for i in range(25)
            ]
            m.path("N02", arch, 0.008, "646d6a", 5)
            for a, b, r, r2, ID in [
                (-0.083, -0.058, 0.275, radius, "N04"),
                (-0.058, 0.062, radius, radius, "N04"),
                (0.062, 0.092, radius, 0.268, "N04"),
                (0.092, 0.096, 0.179, 0.173, "K06"),
            ]:
                m.rod(ID, (x, 0.32, z + a * side), (x, 0.32, z + b * side), r, r2, n=16 if simple else 28)
            for i in range(5):
                a = i * tau / 5
                m.part("N02").beam(
                    (x + 0.075 * sin(a), 0.32 + 0.075 * cos(a), z + side * 0.097),
                    (x + 0.166 * sin(a + 0.10), 0.32 + 0.166 * cos(a + 0.10), z + side * 0.097),
                    0.029,
                    0.007,
                    "474e4f",
                )
            if not simple:
                for i in range(30):
                    a = i * tau / 30
                    m.part("N04").beam(
                        (x + 0.312 * sin(a), 0.32 + 0.312 * cos(a), z - 0.043),
                        (x + 0.310 * sin(a + 0.045), 0.32 + 0.310 * cos(a + 0.045), z + 0.043),
                        0.012,
                        0.002,
                        "525c59",
                    )
            m.rod("K06", (x, 0.32, z + side * 0.095), (x, 0.32, z + side * 0.106), 0.051, 0.046, n=14)
    # Crown and curved windscreen: longitudinal strips have different heights and
    # inclinations, including the side gutter and the seated screen in the A-pillars.
    for j in range(-8, 8):

        def roof(t, x, edge_y, w):
            return (x, edge_y + 0.041 * (1 - t * t), t * w)

        r0 = j / 8
        r1 = (j + 1) / 8
        for (x0, y0, w0), (x1, y1, w1) in zip(
            [(-0.90, 1.209, 0.743), (-0.69, 1.356, 0.662), (-0.49, 1.402, 0.632), (0.17, 1.416, 0.632)],
            [(-0.69, 1.356, 0.662), (-0.49, 1.402, 0.632), (0.17, 1.416, 0.632), (0.35, 1.385, 0.653)],
        ):
            body.face(
                [roof(r0, x0, y0, w0), roof(r1, x0, y0, w0), roof(r1, x1, y1, w1), roof(r0, x1, y1, w1)], WHITE
            )
        for lower, upper, ly, uy, uw in [(-1.21, -0.90, 0.919, 1.208, 0.744), (0.939, 0.35, 0.942, 1.383, 0.654)]:

            def windshield(t, h):
                x = lower + (upper - lower) * h
                return (
                    x + (1 - t * t) * (0.038 if lower > 0 else -0.038) * (1 - h),
                    ly + (uy - ly) * h + (1 - t * t) * (0.028 + 0.011 * h),
                    t * (0.844 * (1 - h) + uw * h),
                )

            for h0, h1 in [(0, 0.24), (0.24, 0.73), (0.73, 1)]:
                pts = [windshield(r0, h0), windshield(r1, h0), windshield(r1, h1), windshield(r0, h1)]
                glass.face(pts if lower < 0 else pts[::-1], "c8d4d0")
    for side in (-1, 1):
        # Door shut lines follow the shoulder and return beneath the sill.
        for x, dx in [(-1.02, -0.06), (-0.25, -0.025), (0.80, -0.13)]:
            m.path(
                "N02",
                [
                    (x, 0.86, side * 0.908),
                    (x + dx * 0.43, 0.72, side * 0.916),
                    (x + dx, 0.51, side * 0.918),
                    (x + dx * 0.8, 0.366, side * 0.894),
                ],
                0.004,
                "5a6260",
                4,
            )
        for end, mat in [(-1, "L04")]:
            profile = [
                (0.29, 0.62, 1.893),
                (0.52, 0.681, 1.877),
                (0.664, 0.709, 1.843),
                (0.759, 0.719, 1.80),
                (0.833, 0.715, 1.711),
            ]
            for i in range(len(profile) - 1):
                w, h, x = profile[i]
                ww, hh, xx = profile[i + 1]
                shade = "cbd7d4" if end == 1 else "b4917e"
                pts = [
                    (end * (x + 0.033), h - 0.068, side * w),
                    (end * (xx + 0.033), hh - 0.053, side * ww),
                    (end * (xx + 0.033), hh + 0.027, side * ww),
                    (end * (x + 0.033), h + 0.025, side * w),
                ]
                m.part(mat).face(pts if end * side < 0 else pts[::-1], shade)
    m.box("N02", (1.897, 0.467, 0), (0.028, 0.115, 0.68), "74807c")
    for y in (0.437, 0.469, 0.502):
        m.box("K06", (1.913, y, 0), (0.006, 0.005, 0.61), "838e89")
    return m


def cabin():
    m = Object(2.3)
    # X increases towards the front passenger, Z towards the back of the cabin.
    heights = [
        (-0.54, -0.218),
        (-0.40, -0.208),
        (-0.27, -0.177),
        (-0.17, -0.157),
        (0, -0.145),
        (0.18, -0.168),
        (0.27, -0.204),
        (0.49, -0.203),
        (0.84, -0.211),
        (1.14, -0.228),
    ]
    for (x, h), (xx, hh) in zip(heights, heights[1:]):

        def shape(x, y):
            return [
                (x, -0.56, -0.58),
                (x, -0.37, -0.61),
                (x, y, -0.69),
                (x, y - 0.014, -0.86),
                (x, -0.29, -0.98),
                (x, -0.55, -0.88),
            ]

        m.loft("N02", [shape(x, h), shape(xx, hh)])
    for x in (-0.34, 0.17, 0.29, 0.62):
        m.box("K04", (x, -0.225, -0.662), (0.11, 0.048, 0.018), "768489")
        for i in range(5):
            m.box("N02", (x, -0.242 + i * 0.008, -0.650), (0.105, 0.003, 0.004), "9baba5")
    # Two dials tilted towards the eye. UVs and etched ticks are independent from the pointer.
    for x, r in [(-0.057, 0.051), (0.067, 0.051)]:
        y = -0.178
        z = -0.619
        m.rod("K06", (x, y, z - 0.010), (x, y, z), r, r, n=28)
        m.rod("P04", (x, y, z), (x, y, z + 0.003), r * 0.91, r * 0.91, n=28)
        for i in range(25):
            a = (-0.69 + i * 1.38 / 24) * 3.14159
            v = np.array((sin(a), cos(a), 0))
            org = np.array((x, y, z + 0.004))
            m.rod(
                "L02",
                org + v * (r * (0.64 if i % 4 == 0 else 0.73)),
                org + v * (r * 0.837),
                0.00085 if i % 4 == 0 else 0.00043,
                tint="e5ddc3",
                n=4,
            )
        a = -0.64 if x < 0 else 0.43
        m.rod(
            "L04",
            (x, y, z + 0.006),
            (x + sin(a) * r * 0.7, y + cos(a) * r * 0.7, z + 0.006),
            0.0014,
            0.00055,
            tint="e79f8b",
            n=4,
        )
        m.rod("N02", (x, y, z + 0.006), (x, y, z + 0.008), 0.004, tint="768985")
    m.box("N02", (0.263, -0.208, -0.534), (0.18, 0.106, 0.048))
    m.box("P04", (0.268, -0.183, -0.508), (0.125, 0.032, 0.006), "aebbb8")
    for x in (0.218, 0.307):
        m.rod("N04", (x, -0.199, -0.534), (x, -0.185, -0.5), 0.016, 0.014, n=20)
    for i in range(5):
        m.box("L03", (0.23 + i * 0.015, -0.214, -0.507), (0.009, 0.003, 0.002), "b8ac7f")
    for side in (-1, 1):
        # Peripheral A-pillars frame the windscreen without obstructing the road.
        x = -0.55 if side < 0 else 0.96
        m.part("N03").beam((x, -0.22, -0.77), (x * 1.08, 0.39, -0.43), 0.049, 0.045, "8a918a")
    m.round_box("N03", 0.62, -0.69, -0.20, 0.36, 0.115, 0.43, 0.052)
    for i in range(5):
        m.box("N03", (0.62, -0.573, -0.31 + i * 0.055), (0.28, 0.003, 0.004), "b7b8aa")
    m.round_box("N05", 0, -0.81, -0.51, 0.39, 0.013, 0.54, 0.018)
    return m


def wheel():
    # Mesh-local XY is the rim plane and +Z faces the driver.
    m = Object(5)
    R = 0.163
    tube = 0.0145
    n = 46
    s = 8
    part = m.part("N03")

    def pt(i, k):
        a = tau * i / n
        b = tau * k / s
        off = R + tube * cos(b)
        return (off * sin(a), off * cos(a), tube * sin(b))

    for i in range(n):
        for k in range(s):
            coords = [(i, k), (i, k + 1), (i + 1, k + 1), (i + 1, k)]
            normals = [
                (sin(tau * a / n) * cos(tau * b / s), cos(tau * a / n) * cos(tau * b / s), sin(tau * b / s))
                for a, b in coords
            ]
            part.face([pt(a, b) for a, b in coords], "f1eee2", normals)
    for side in (-1, 1):
        # Upper webs follow the base of the thumb; twin separated lower webs leave
        # the open pockets of a moulded four-spoke wheel.
        for outline in [
            [(0.036, 0.033), (0.118, 0.039), (0.157, 0.061), (0.161, 0.032), (0.126, 0.018), (0.052, -0.007)],
            [(0.014, -0.032), (0.044, -0.040), (0.081, -0.141), (0.067, -0.151), (0.039, -0.133)],
        ]:
            m.loft("N02", [[(side * x, y, z) for x, y in outline] for z in (-0.006, 0.010)], "9da69e")
    # Raised, chamfered airbag pad with a return lip around the centre.
    cushion = []
    for depth, scale in [
        (0.0, 0.72),
        (0.010, 0.92),
        (0.018, 1.0),
        (0.026, 0.985),
        (0.034, 0.91),
        (0.040, 0.76),
        (0.044, 0.48),
        (0.045, 0.10),
    ]:
        row = []
        for i in range(36):
            angle = i * tau / 36
            c, sn = cos(angle), sin(angle)
            x = 0.089 * np.sign(c) * abs(c) ** 0.71 * (0.86 + 0.14 * (0.5 + 0.5 * sn)) * scale
            y = 0.060 * np.sign(sn) * abs(sn) ** 0.67 * scale
            row.append((x, y, depth))
        cushion.append(row)
    skin = np.array(cushion)
    smooth = []
    for i, row in enumerate(skin):
        around = np.roll(row, -1, axis=0) - np.roll(row, 1, axis=0)
        along = skin[min(i + 1, len(skin) - 1)] - skin[max(i - 1, 0)]
        ns = np.cross(around, along)
        smooth.append(ns / np.maximum(1e-9, np.linalg.norm(ns, axis=1))[:, None])
    for j in range(len(cushion) - 1):
        for i in range(36):
            k = (i + 1) % 36
            corners = [(j, i), (j, k), (j + 1, k), (j + 1, i)]
            part.face([skin[a, b] for a, b in corners], "bdc6bc", [smooth[a][b] for a, b in corners])
    part.face(skin[-1], "bdc6bc", [(0, 0, 1)] * 36)
    m.path(
        "N02",
        [(-0.012, 0.004, 0.045), (-0.006, 0.008, 0.045), (0.004, 0.008, 0.045), (0.011, 0.012, 0.044)],
        0.0009,
        "9aa098",
        5,
    )
    return m


def vehicle_models():
    return {"sedan": sedan(False), "sedan_low": sedan(True), "dashboard": cabin(), "driver_rim": wheel()}


if __name__ == "__main__":
    blender_build("vehicle")
