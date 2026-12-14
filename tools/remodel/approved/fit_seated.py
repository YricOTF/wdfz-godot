"""Re-fit the four revised student GLBs after export. Requires NumPy and SciPy."""
import json
import struct
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation


def fit(path):
    data = path.read_bytes()
    if data[:4] != b'glTF':
        raise ValueError(path)
    size = struct.unpack_from('<I', data, 12)[0]
    doc = json.loads(data[20:20+size])
    if doc['asset'].get('extras', {}).get('seat_fit') == 1:
        return
    payload = bytearray(data[28+size:])
    nodes = doc['nodes']
    ids = {n['name']: i for i, n in enumerate(nodes)}
    parent = {child: n['name'] for n in nodes for child in n.get('children', [])}
    skin = doc['skins'][0]

    def view(index):
        a = doc['accessors'][index]
        v = doc['bufferViews'][a['bufferView']]
        assert not v.get('byteStride')
        dtype = {5126: '<f4', 5123: '<u2', 5121: 'u1'}[a['componentType']]
        width = {'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[a['type']]
        return np.frombuffer(payload, dtype, count=a['count']*width,
                             offset=v.get('byteOffset', 0)+a.get('byteOffset', 0)).reshape(-1, width)

    def update_limits(index):
        a = doc['accessors'][index]
        if 'min' in a:
            a['min'] = view(index).min(0).tolist()
            a['max'] = view(index).max(0).tolist()

    # The fitted forearms on Qiao splay beyond the relaxed pose. Move the
    # mesh, joint pivots and inverse bind matrices by the same weighted offset.
    if path.stem == 'qiao':
        offsets = np.zeros(len(skin['joints']))
        inverse = view(skin['inverseBindMatrices'])
        for side, dx in [('L', -.026), ('R', .026)]:
            for bone, fraction, local in [('Elbow',.47,.47), ('Hand',1.,.53), ('Fingers',1.,0.)]:
                n = ids[bone+side]
                slot = skin['joints'].index(n)
                nodes[n]['translation'][0] += local*dx
                offsets[slot] = fraction*dx
                inverse[slot, 12] -= fraction*dx
        done = set()
        for primitive in doc['meshes'][0]['primitives']:
            attr = primitive['attributes']
            pos = attr['POSITION']
            if pos in done:
                continue
            done.add(pos)
            view(pos)[:, 0] += (view(attr['WEIGHTS_0'])*offsets[view(attr['JOINTS_0'])]).sum(1)
            update_limits(pos)

    rest = {n['name']: np.array(n.get('translation', [0., 0., 0.])) for n in nodes}
    assert all('rotation' not in n and 'matrix' not in n for n in nodes)
    for clip in doc['animations']:
        if clip['name'] not in ('sit_loop', 'sit_down', 'stand_up'):
            continue
        tracks = {(nodes[ch['target']['node']]['name'], ch['target']['path']):
                  clip['samplers'][ch['sampler']]['output'] for ch in clip['channels']}
        hips = view(tracks['Hips', 'translation'])
        rotations = {j: view(v) for (j, prop), v in tracks.items() if prop == 'rotation'}
        for i in range(len(hips)):
            # Translate the pelvis by the bilateral mean. Close the residual
            # error by rotating the thigh and counter-rotating the knee, which
            # keeps both segment lengths and the orientation of each shoe.
            ref = {}
            thighs = {}
            legs = {}
            for side in 'LR':
                a, b, c = 'Thigh'+side, 'Knee'+side, 'Foot'+side
                assert parent[ids[a]] == 'Hips' and parent[ids[b]] == a and parent[ids[c]] == b
                assert np.allclose(rotations['Hips'], rotations['Hips'][0])
                root = Rotation.from_quat(rotations['Hips'][0])
                thigh = root*Rotation.from_quat(rotations[a][i])
                leg = thigh*Rotation.from_quat(rotations[b][i])
                v = thigh.apply(rest[b])
                foot = hips[i]+root.apply(rest[a])+v+leg.apply(rest[c])
                ref[side] = (rest['Hips']+rest[a]+rest[b]+rest[c]-foot)[1]
                thighs[side] = (a, b, v, thigh)
                legs[side] = leg
            dy = (ref['L']+ref['R'])*.5
            hips[i, 1] += dy
            for side in 'LR':
                a, b, v, thigh = thighs[side]
                err = ref[side]-dy
                if abs(err) < .00005:
                    continue
                radius = np.hypot(v[1], v[2])
                target = np.clip((v[1]+err)/radius, -1., 1.)
                turn = np.copysign(np.arccos(target), v[2])-np.arctan2(v[2], v[1])
                corrected = Rotation.from_rotvec([turn, 0., 0.])*thigh
                rotations[a][i] = (root.inv()*corrected).as_quat()
                rotations[b][i] = (corrected.inv()*legs[side]).as_quat()
        for index in tracks.values():
            update_limits(index)
    doc['asset'].setdefault('extras', {})['seat_fit'] = 1
    header = json.dumps(doc, separators=(',', ':'), ensure_ascii=False).encode()
    header += b' ' * (-len(header) % 4)
    blob = (struct.pack('<4sIII4s', b'glTF', 2, 28+len(header)+len(payload), len(header), b'JSON')
            + header + struct.pack('<I4s', len(payload), b'BIN\0') + payload)
    path.write_bytes(blob)


if __name__ == '__main__':
    for student in ('lin', 'qiao', 'shen', 'xu'):
        fit(Path(__file__).resolve().parents[3] / 'assets/characters/approved' / (student+'.glb'))
