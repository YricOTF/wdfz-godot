"""Role-specific equipment, fitted to the surface of the rebuilt uniforms."""
import numpy as np

from student_glasses import add_glasses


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


def add_gear(mesh, role, coat, layout, polygons, eye, skin, skin_faces):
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
    if role in ('xu', 'teacher'):
        # Folded points of the oxford shirt / zip jacket sit directly on the fitted
        # garment. The fold has an inner edge, outer wing and a physical turned hem.
        if role == 'xu':
            tint, edging, width = 'd7cec3', 'bdb5aa', .074
        elif role == 'teacher':
            tint, edging, width = 'a0adbf', '8997ac', .077
        for side in (-1,1):
            folded = [(side*.014,1.408),(side*.039,1.449),(side*.072,1.454),(side*width,1.402),(side*.049,1.410)]
            pts=[shell(x,y,gap=.0045) for x,y in folded]
            mesh.patch(pts,tint,chest)
            mesh.tube([pts[2],pts[3],pts[4]],.00135,edging,chest,5)
    if role == 'xu':
        for side in (-1,1):
            rows=[]
            for t in np.linspace(0,1,16):
                y=1.310+t*.122
                x=side*(y-1.310)*.67
                rows.append([mesh.vertex(shell(x+side*w,y,gap=.0035),'54413d' if w>.003 else '69534a',chest)
                             for w in (0,.004,.009)])
            for inner,outer in zip(rows,rows[1:]):
                for k in (0,1):
                    faces=[(inner[k],outer[k],inner[k+1]),(inner[k+1],outer[k],outer[k+1])]
                    mesh.tris.extend(faces if side<0 else [f[::-1] for f in faces])
    if role.startswith('class_'):
        return
    if role == 'lin':
        # Compact rangefinder, hung by both strap lugs at the upper chest.
        x, y, z = shell(-.007, 1.174, gap=.029)
        panel_box(mesh, (x, y, z), (.129, .077, .043), .006, '353b3d', chest)
        panel_box(mesh, (x, y+.028, z-.001), (.128, .019, .042), .004, 'bdc0c1', chest)
        for side in (-1, 1):
            lug = [x+side*.062, y+.026, z]
            path = [(lug, chest)]
            for h in np.linspace(1.221, 1.414, 9):
                f = (h-1.221)/(1.414-1.221)
                path.append((shell((-.007+side*.063)*(1-f)+side*.087*f, h), chest))
            path.extend([(shell(side*.083, 1.431), chest), (shell(side*.080, 1.442, True), chest),
                         (shell(side*.052, 1.450, True), chest), (shell(0, 1.452, True), chest)])
            ribbon(mesh, path, .010, '53483e')
        lens = np.array([x+.011, y-.004, z-.018])
        for depth, r, length, tint in [(0, .029, .008, 'c9c9c2'), (.008, .0275, .021, '2b2e31'),
                                       (.028, .0255, .004, 'a6aaa9'), (.033, .022, .003, '232930')]:
            mesh.tube([lens+[0, 0, -depth], lens+[0, 0, -depth-length]], r, tint, chest, 32)
        mesh.oval(lens+[0,0,-.036], (.019, .019, .002), '495a65', chest, 24)
        for rad,tint in ((.024,'a2a5a5'),(.019,'363c43')):
            ring=[lens+[rad*np.cos(a),rad*np.sin(a),-.037] for a in np.linspace(0,2*np.pi,36)]
            mesh.tube(ring,.0014,tint,chest,6)
        mesh.oval(lens+[-.005,.005,-.038], (.004,.002,.0008),'8b9da4',chest,12)
        panel_box(mesh, (x-.042, y+.028, z-.023), (.027, .013, .004), .002, '273337', chest)
        mesh.rings([(x+.040, y+.035, z, .009, .009),(x+.040, y+.042, z, .009, .009)], '52585b', chest, 16)
    elif role == 'qiao':
        # Slim sports watch; the strap encircles the cuff, the face sits on its outside.
        wrist = mesh.bones['HandR'][1]
        near = skin[(abs(skin[:, 1]-(wrist[1]+.025)) < .010) & (abs(skin[:, 0]-wrist[0]) < .047) & (abs(skin[:, 2]-wrist[2]) < .042)]
        if len(near):
            x, _, z = (near.max(axis=0)+near.min(axis=0))*.5
            rx = np.ptp(near[:, 0])*.5+.0015
            rz = np.ptp(near[:, 2])*.5+.0015
        else:
            x, _, z = wrist
            rx = rz = .04
        wy = wrist[1]+.025
        mesh.rings([(x, wy-.009, z, rx, rz), (x, wy+.009, z, rx, rz)], '28292c', 'ElbowR', 28)
        face = np.array([x-rx*.37, wy, z-rz*.90])
        normal = np.array([-.38, 0, -.92])
        for lift, radius, tint in ((0, .017, '34373b'), (.004, .014, '181e23'), (.006, .010, '30383d')):
            mesh.tube([face+normal*lift, face+normal*(lift+.002)], radius, tint, 'ElbowR', 32)
        normal/=np.linalg.norm(normal)
        vertical=np.array([0.,1.,0.])
        tangent=np.cross(vertical, normal)
        dial=face+normal*.0062
        centre=mesh.vertex(dial, '273037', 'ElbowR')
        rim=[mesh.vertex(dial+.0141*(tangent*np.cos(a)+vertical*np.sin(a)), '293238', 'ElbowR')
             for a in np.linspace(0,2*np.pi,32,endpoint=False)]
        for i in range(32):
            mesh.tris.append((centre,rim[i],rim[(i+1)%32]))
        for a in (0,np.pi*.5,np.pi,1.5*np.pi):
            line=tangent*np.cos(a)+vertical*np.sin(a)
            mesh.tube([dial+line*.0109+normal*.0004,dial+line*.0125+normal*.0004],.00036,'8d9291','ElbowR',5)
        pivot=dial+normal*.00068
        mesh.tube([pivot,pivot+tangent*.0032+vertical*.0068],.00053,'a6aaa6','ElbowR',5)
        mesh.tube([pivot,pivot-tangent*.0052+vertical*.0022],.00063,'8e9798','ElbowR',5)
    elif role in ('shen', 'teacher'):
        add_glasses(mesh,role,eye,skin,skin_faces)
        if role == 'teacher':
            return
        # Wrap a canvas gusset around the left hip. Rotating the entire bag leaves both front
        # and rear strap lugs on that same hip when the camera goes behind the wearer.
        hip = mesh.bones['Hips'][1]
        bag = hip + [-.182, -.056, .006]
        first = len(mesh.vertices)
        panel_box(mesh, (0,0,0), (.208, .171, .056), .014, '574b3c', 'Hips')
        panel_box(mesh, (0,.035,-.031), (.213,.112,.011), .010, '76644e', 'Hips')
        for offset in (-.074,.074):
            panel_box(mesh, (offset,-.015,-.038), (.011,.055,.005), .002, '594936', 'Hips')
            panel_box(mesh, (offset,-.012,-.0415), (.017,.012,.004), .002, '928475', 'Hips')
        twist = -1.02
        turn = np.array([[np.cos(twist),0,-np.sin(twist)],[0,1,0],[np.sin(twist),0,np.cos(twist)]])
        mesh.vertices[first:] = [bag + turn @ point for point in mesh.vertices[first:]]
        for back in (False, True):
            path = [(bag+turn @ np.array([-.081 if back else .081,.08,0]), 'Hips')]
            for t in np.linspace(.07, 1, 16):
                h = 1.016+t*.409
                point = shell(-.140+t*.240, h, back)
                if h < 1.24:
                    weight = float(np.clip((h-1.02)/.22, 0, 1))
                    bind = [('Spine', 1-weight), ('Chest', weight)]
                else:
                    bind = chest
                path.append((point, bind))
            path.append(((shell(.094, 1.443) + shell(.094, 1.443, True))*.5, chest))
            ribbon(mesh, path, .031, '625442')
    elif role == 'xu':
        # A padded headband lies around the collar and joins the two swivelling ear cups.
        cups = [shell(side*.071, 1.411, gap=.017) for side in (-1, 1)]
        path = [cups[0], shell(-.077, 1.434), shell(-.064, 1.461, True), shell(0, 1.465, True),
                shell(.064, 1.461, True), shell(.077, 1.434), cups[1]]
        mesh.tube(path, .011, '27272b', chest, 12)
        for sign, centre in zip((-1, 1), cups):
            normal = np.array([sign*.64, .20, -.74])
            normal /= np.linalg.norm(normal)
            horizontal = np.cross([0, 1, 0], normal)
            horizontal /= np.linalg.norm(horizontal)
            vertical = np.cross(normal, horizontal)
            # Padded cushion, bevelled ear cup and recessed back plate.
            rows = []
            for offset, rx, ry, tint in ((-.010,.029,.038,'24252a'), (.003,.035,.047,'252529'),
                                         (.016,.034,.045,'16191d'), (.022,.033,.043,'434549'),
                                         (.029,.027,.037,'282c30'), (.030,.001,.001,'22262b')):
                rows.append([mesh.vertex(centre + normal*offset + horizontal*rx*np.cos(a) + vertical*ry*np.sin(a), tint, chest)
                             for a in np.linspace(0, 2*np.pi, 28, endpoint=False)])
            for inner, outer in zip(rows, rows[1:]):
                for j in range(28):
                    k = (j+1) % 28
                    mesh.tris.extend(((inner[j], inner[k], outer[j]), (inner[k], outer[k], outer[j])))
            yoke = [centre + normal*.016 + horizontal*x + vertical*y
                    for x, y in [(-.027, .002), (-.025,.026), (0,.041), (.025,.026), (.027,.002)]]
            mesh.tube(yoke, .0023, '53555b', chest, 7)
