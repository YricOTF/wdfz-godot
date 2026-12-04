"""Pose each student's measured HM08 skeleton in game coordinates, in metres."""
import numpy as np


SKIRT_WAIST = (.967, .164, .121)


# Small variations around the age-shaped body. The existing avatar height still sets world scale.
# Leg length, ribcage breadth, waist breadth, and leg cross-section, respectively.
BUILDS = {
    'class_boy': (1.014, .94, .94, .94),
    'class_girl': (1.001, .94, .96, .96),
    'teacher': (.991, 1.024, 1.035, 1.013),
    'lin': (1.02, .96, .96, .97),
    'shen': (1.035, .95, .96, .97),
    'qiao': (1.015, 1.025, 1.01, 1.075),
    'xu': (.985, .99, 1.025, 1.015),
}


def shape_build(body, base, role):
    leg_length, ribcage, waist, leg_width = BUILDS[role]
    hip = base.joint('pelvis', body)
    neck = base.joint('neck', body)
    x, y, z = body.T.copy()
    trunk = (y - hip[1]) / (neck[1] - hip[1])
    central = np.exp(-(x / 2.05) ** 6)
    width = central * ((ribcage - 1) * np.exp(-((trunk-.68)/.32)**2)
                       + (waist - 1) * np.exp(-((trunk-.30)/.20)**2))
    body[:, 0] += x * width
    midline = hip[2] + np.clip(trunk, 0, 1) * (neck[2] - hip[2])
    body[:, 2] += (z - midline) * width * .65
    for side, sign in (('l-', 1), ('r-', -1)):
        ankle, knee, thigh = (base.joint(side + joint, body) for joint in ('ankle', 'knee', 'upper-leg'))
        stations = np.array([ankle, knee, thigh])
        center_x = np.interp(y, stations[:, 1], stations[:, 0])
        center_z = np.interp(y, stations[:, 1], stations[:, 2])
        distance = (y-ankle[1])/(thigh[1]-ankle[1])
        muscle = np.exp(-((distance-.78)/.18)**2) + .75*np.exp(-((distance-.34)/.14)**2)
        change = (leg_width-1) * muscle * (x*sign > 0)
        body[:, 0] += (x-center_x)*change
        body[:, 2] += (z-center_z)*change
    body[:, 1] += np.minimum(y-hip[1], 0) * (leg_length-1)


def fit_student_rig(mesh, base, body, role, face_height):
    """Rotate limbs out of the source A-pose without changing their anatomical lengths."""
    def joint(name):
        return base.joint(name, body)

    body_vertices = np.unique([v for poly in base.groups['body'] for v, _ in poly])
    sole, crown = np.percentile(body[body_vertices, 1], [0, 100])
    scale = 1.69 / (crown - sole)
    axes = np.diag([-scale, scale, -scale])
    source_hip = joint('pelvis')
    origin = np.array([0., -sole*scale, source_hip[2]*scale])

    def world(point):
        return axes @ point + origin

    def put(name, pos):
        mesh.bones[name] = (mesh.bones[name][0], pos)

    trunk = np.column_stack((axes, origin))
    frames = {name: trunk for name in mesh.names}
    for bone, marker in (('Hips', 'pelvis'), ('Spine', 'spine-3'), ('Chest', 'spine-1'),
                         ('Neck', 'neck'), ('Head', 'head')):
        put(bone, world(joint(marker)))
    head_axes = axes.copy()
    head_axes[1, 1] *= face_height
    neck = joint('neck')
    head_frame = np.column_stack((head_axes, world(neck) - head_axes @ neck))
    frames['Head'] = frames['Neck'] = head_frame
    put('Head', head_axes @ joint('head') + head_frame[:, 3])

    def segment(bone, child, a, b, direction):
        source_vector = axes @ (b-a)
        source_length = np.linalg.norm(source_vector)
        u = source_vector / source_length
        v = direction / np.linalg.norm(direction)
        x, y, z = np.cross(u, v)
        k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
        rotate = np.eye(3) + k + k @ k / (1 + u @ v)
        start = mesh.bones[bone][1]
        matrix = rotate @ axes
        frames[bone] = np.column_stack((matrix, start - matrix @ a))
        put(child, start + v*source_length)

    for side, prefix, sign in (('L', 'r-', 1.), ('R', 'l-', -1.)):
        def marker(name):
            return joint(prefix + name)
        for bone, source in (('Clavicle', 'clavicle'), ('Arm', 'shoulder'), ('Thigh', 'upper-leg')):
            put(bone+side, world(marker(source)))
        # Let shoulders follow the source clavicles, elbows clear the ribs, and palms face the thighs.
        opening = {'lin': .083, 'shen': .099, 'qiao': .113, 'xu': .093,
                   'class_boy': .096, 'class_girl': .091, 'teacher': .102}[role]
        for bone, child, a, b, direction in (
            ('Arm', 'Elbow', 'shoulder', 'elbow', [sign*opening, -1., .07]),
            ('Elbow', 'Hand', 'elbow', 'hand', [sign*.025, -1., -.10]),
            ('Hand', 'Fingers', 'hand', 'finger-3-1', [-sign*.036, -1., -.075]),
            ('Thigh', 'Knee', 'upper-leg', 'knee', [sign*.015, -1., -.072]),
            ('Knee', 'Foot', 'knee', 'ankle', [sign*.024, -1., .063]),
        ):
            segment(bone+side, child+side, marker(a), marker(b), np.array(direction))
        # The second palm axis runs from the little finger to the index finger. Align it towards
        # the front so the palms rest against the sides, rather than facing the camera.
        def palm_axes(along, across):
            along = along / np.linalg.norm(along)
            across = across - np.dot(across, along)*along
            across /= np.linalg.norm(across)
            return np.column_stack((along, across, np.cross(along, across)))
        wrist = mesh.bones['Hand'+side][1]
        fingers = mesh.bones['Fingers'+side][1]
        source_palm = palm_axes(axes @ (marker('finger-3-1') - marker('hand')),
                                axes @ (marker('finger-2-1') - marker('finger-5-1')))
        relaxed = palm_axes(fingers - wrist, np.array([sign*.12, 0., -1.]))
        hand = relaxed @ source_palm.T @ axes
        frames['Fingers'+side] = frames['Hand'+side] = np.column_stack((hand, wrist - hand @ marker('hand')))
        # Keep the source shoe pitch and floor plane, including the toe and heel.
        foot = mesh.bones['Foot'+side][1]
        ankle = marker('ankle')
        footwear = np.column_stack((axes, foot - axes @ ankle))
        frames['Foot'+side] = frames['Toe'+side] = footwear
        put('Toe'+side, axes @ marker('toe-1-1') + footwear[:, 3])

    matrices = np.array([frames[name] for name in mesh.names])

    # Cloth controls and the unfolded skirt are authored in one shared pattern around the hips.
    # Measure the drop to the knee on the wearer's skeleton and retain the seated drape in that space.
    cloth_scale = np.array([.96, (mesh.bones['Hips'][1][1] - mesh.bones['KneeL'][1][1])/(.905-.488), .98])
    if 'Lap00' in mesh.bones:
        for name in mesh.names:
            if name.startswith(('Lap', 'Rim', 'Hem')):
                put(name, fit_skirt(mesh.bones[name][1], mesh.bones, cloth_scale))
    return matrices, cloth_scale


def fit_skirt(points, bones, scale):
    return (points - [0, .905, 0]) * scale + bones['Hips'][1]


def pattern_coordinates(points, bones):
    """Map the fitted garment to the sewing pattern used for panels, badge and strap placements."""
    names = ('FootL', 'KneeL', 'Hips', 'ArmL', 'Neck')
    native = np.array([bones[name][1][1] for name in names])
    # Extrapolate the top/bottom outside the five landmarks for collar and shoe edges.
    levels = np.r_[native[0]-1, native, native[-1]+1]
    pattern = np.array([-.893, .107, .488, .905, 1.393, 1.462, 2.462])
    result = points.copy()
    result[:, 1] = np.interp(points[:, 1], levels, pattern)
    result[:, 0] *= .185 / bones['ArmL'][1][0]
    return result
