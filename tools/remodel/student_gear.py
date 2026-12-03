"""Role-specific equipment, fitted to the surface of the rebuilt uniforms."""
import numpy as np


def panel_box(mesh, center, size, corner, paint, bone):
    """Extruded chamfered rectangle, with a turned edge around the front panel."""
    cx, cy, cz = center
    w, h, d = np.array(size) / 2
    outline = [(-w+corner, -h), (w-corner, -h), (w, -h+corner), (w, h-corner),
               (w-corner, h), (-w+corner, h), (-w, h-corner), (-w, -h+corner)]
    loops = []
    for scale, z in ((.97, d), (1., d-.002), (1., -d+.002), (.97, -d)):
        loops.append([mesh.vertex((cx+x*scale, cy+y*scale, cz+z), paint, bone) for x, y in outline])
    for rear, front in zip(loops, loops[1:]):
        for j in range(8):
            k = (j+1) % 8
            mesh.tris.extend(((rear[j], front[j], rear[k]), (front[j], front[k], rear[k])))
    for i in range(1, 7):
        mesh.tris.extend(((loops[0][0], loops[0][i], loops[0][i+1]),
                          (loops[-1][0], loops[-1][i+1], loops[-1][i])))


def ribbon(mesh, path, width, tint):
    front, back = [], []
    previous = np.array([1., 0., 0.])
    for i, (point, bone) in enumerate(path):
        delta = np.subtract(path[min(i+1, len(path)-1)][0], path[max(0, i-1)][0])
        across = np.array([delta[1], -delta[0], 0.])
        if np.linalg.norm(across) < .002:
            across = previous.copy()
        across *= width / (2 * np.linalg.norm(across))
        if np.dot(across, previous) < 0:
            across *= -1
        previous = across
        for face in (front, back):
            face.append([mesh.vertex(point + side*across, tint, bone) for side in (-1, 1)])
    for rows in (front, back):
        for low, up in zip(rows, rows[1:]):
            for tri in ((low[0], low[1], up[0]), (low[1], up[1], up[0])):
                mesh.tris.append(tri if rows is front else tri[::-1])


def add_gear(mesh, role, coat, layout, polygons, eye, skin):
    faces = [[p[0][0], p[j][0], p[j+1][0]] for p in polygons for j in range(1, len(p)-1)]
    triangles = np.asarray(faces)
    a, b, c = layout[triangles].transpose(1, 0, 2)
    fitted = coat[triangles]
    u, v = b - a, c - a
    denom = u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]
    usable = np.abs(denom) > 1e-9
    denom[~usable] = 1.
    def shell(x, y, back=False, gap=.0025):
        # Drape straps on the actual shirt, including over the shoulder and down the back.
        dx, dy = x - a[:, 0], y - a[:, 1]
        t = (dx * v[:, 1] - dy * v[:, 0]) / denom
        s = (dy * u[:, 0] - dx * u[:, 1]) / denom
        valid = usable & (s >= 0) & (t >= 0) & (s+t <= 1)
        candidates = np.flatnonzero(valid)
        if candidates.size:
            depth = (a[:, 2] + t*u[:, 2] + s*v[:, 2])[candidates]
            i = candidates[np.argmax(depth) if back else np.argmin(depth)]
            point = np.array([1-t[i]-s[i], t[i], s[i]]) @ fitted[i]
        else:
            distance = (a[:, 0]-x)**2 + (a[:, 1]-y)**2
            point = fitted[np.argmin(distance), 0].copy()
        point[2] += gap if back else -gap
        return point

    chest = 'Chest'
    if role == 'lin':
        # Compact rangefinder, hung by both strap lugs at the upper chest.
        x, y, z = shell(-.022, 1.195, gap=.029)
        panel_box(mesh, (x, y, z), (.128, .075, .040), .006, '353b3d', chest)
        panel_box(mesh, (x, y+.028, z-.001), (.128, .019, .042), .004, '93999a', chest)
        for side in (-1, 1):
            lug = [x+side*.062, y+.026, z]
            path = [(lug, chest)]
            for h in np.linspace(1.243, 1.414, 9):
                f = (h-1.243)/(1.414-1.243)
                path.append((shell((-.022+side*.063)*(1-f)+side*.087*f, h), chest))
            path.extend([(shell(side*.083, 1.431), chest), (shell(side*.080, 1.442, True), chest),
                         (shell(side*.052, 1.450, True), chest), (shell(0, 1.452, True), chest)])
            ribbon(mesh, path, .010, '53483e')
        lens = np.array([x+.011, y-.004, z-.018])
        for depth, r, length, tint in [(0, .029, .008, '9b9b95'), (.008, .0275, .021, '2b2e31'),
                                       (.028, .0255, .004, '65686a'), (.033, .022, .003, '232930')]:
            mesh.tube([lens+[0, 0, -depth], lens+[0, 0, -depth-length]], r, tint, chest, 32)
        mesh.oval(lens+[0,0,-.036], (.019, .019, .002), '334954', chest, 24)
        panel_box(mesh, (x-.042, y+.028, z-.023), (.027, .013, .004), .002, '273337', chest)
        mesh.rings([(x+.040, y+.035, z, .009, .009),(x+.040, y+.042, z, .009, .009)], '52585b', chest, 16)
    elif role == 'qiao':
        # Slim sports watch; the strap encircles the cuff, the face sits on its outside.
        wrist = mesh.bones['HandL'][1]
        near = skin[(abs(skin[:, 1]-(wrist[1]+.025)) < .010) & (abs(skin[:, 0]-wrist[0]) < .047) & (abs(skin[:, 2]-wrist[2]) < .042)]
        if len(near):
            x, _, z = (near.max(axis=0)+near.min(axis=0))*.5
            rx = np.ptp(near[:, 0])*.5+.0015
            rz = np.ptp(near[:, 2])*.5+.0015
        else:
            x, _, z = wrist
            rx = rz = .04
        wy = wrist[1]+.025
        mesh.rings([(x, wy-.009, z, rx, rz), (x, wy+.009, z, rx, rz)], '39444a', 'ElbowL', 28)
        panel_box(mesh, (x, wy, z-rz), (.032, .028, .009), .005, '363a3b', 'ElbowL')
        panel_box(mesh, (x, wy, z-rz-.005), (.024, .018, .003), .003, '869699', 'ElbowL')
    elif role == 'shen':
        # Square acetate rims; the bridge and the temples follow the fitted eye line.
        for side in (-1, 1):
            cx = side * abs(eye[0])
            ring = []
            for angle in np.linspace(0, 2*np.pi, 37):
                x, y = np.cos(angle), np.sin(angle)
                x = np.sign(x)*abs(x)**.67
                y = np.sign(y)*abs(y)**.67
                ring.append([cx+side*.0265*x, eye[1]+.016*y, eye[2]-.025+.004*x])
            mesh.tube(ring, .0018, '483e38', 'Head', 8)
            mesh.tube([[cx+side*.026, eye[1]+.005, eye[2]-.021], [side*.072, eye[1]+.006, eye[2]],
                       [side*.081, eye[1], eye[2]+.067], [side*.079, eye[1]-.012, eye[2]+.076]],
                      .0016, '574e45', 'Head')
        dx = abs(eye[0])-.026
        mesh.tube([[-dx, eye[1]+.002, eye[2]-.028], [0, eye[1]+.007, eye[2]-.032],
                   [dx, eye[1]+.002, eye[2]-.028]], .0017, '6b6055', 'Head')
        bag = shell(-.119, .967, gap=.024)
        panel_box(mesh, bag, (.143, .142, .048), .012, '655643', 'Hips')
        panel_box(mesh, bag+[0,.022,-.026], (.143,.080,.008), .009, '807357', 'Hips')
        panel_box(mesh, bag+[0,-.013,-.032], (.018,.019,.004), .003, '605542', 'Hips')
        for back in (False, True):
            path = [(bag+[.037,.058,.0], 'Hips')]
            for t in np.linspace(.07, 1, 16):
                h = 1.016+t*.409
                point = shell(-.088+t*.188, h, back)
                if h < 1.24:
                    weight = float(np.clip((h-1.02)/.22, 0, 1))
                    bind = [('Spine', 1-weight), ('Chest', weight)]
                else:
                    bind = chest
                path.append((point, bind))
            path.append(((shell(.094, 1.443) + shell(.094, 1.443, True))*.5, chest))
            ribbon(mesh, path, .021, '71644e')
    else:
        # A padded headband lies around the collar and joins the two swivelling ear cups.
        cups = [shell(side*.071, 1.411, gap=.017) for side in (-1, 1)]
        path = [cups[0], shell(-.077, 1.434), shell(-.064, 1.461, True), shell(0, 1.465, True),
                shell(.064, 1.461, True), shell(.077, 1.434), cups[1]]
        mesh.tube(path, .008, '494247', chest, 12)
        for sign, centre in zip((-1, 1), cups):
            normal = np.array([sign*.64, .20, -.74])
            normal /= np.linalg.norm(normal)
            horizontal = np.cross([0, 1, 0], normal)
            horizontal /= np.linalg.norm(horizontal)
            vertical = np.cross(normal, horizontal)
            # Padded cushion, bevelled ear cup and recessed back plate.
            rows = []
            for offset, rx, ry, tint in ((-.009,.025,.034,'39343a'), (.003,.030,.040,'343237'),
                                         (.013,.029,.038,'403a3c'), (.018,.028,.036,'87796d'),
                                         (.024,.024,.032,'696158'), (.026,.001,.001,'59564f')):
                rows.append([mesh.vertex(centre + normal*offset + horizontal*rx*np.cos(a) + vertical*ry*np.sin(a), tint, chest)
                             for a in np.linspace(0, 2*np.pi, 28, endpoint=False)])
            for inner, outer in zip(rows, rows[1:]):
                for j in range(28):
                    k = (j+1) % 28
                    mesh.tris.extend(((inner[j], inner[k], outer[j]), (inner[k], outer[k], outer[j])))
            yoke = [centre + normal*.016 + horizontal*x + vertical*y
                    for x, y in [(-.027, .002), (-.025,.026), (0,.041), (.025,.026), (.027,.002)]]
            mesh.tube(yoke, .0023, '8b8477', chest, 7)
