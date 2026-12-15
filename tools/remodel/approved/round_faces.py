"""Blender pass for oblique head sections. All control dimensions below are mm.
Run from rotation_fit.py on the original meshes, never recursively on the sculpt.
"""
import sys
from pathlib import Path

import bpy
import numpy as np
from scipy import sparse


def gate(t):
    a = np.clip(t, 0, 1)
    return a * a * (3 - 2 * a)


def smooth_role(job):
    src = np.load(job)
    p, t, old, weight = (src[k] for k in ('xyz', 'faces', 'normal', 'weight'))
    # Weld only for sculpting. Copy back to the original loop vertices so the
    # UV and split-normal boundaries, skin weights and morph targets survive.
    _, first, back = np.unique(np.round(p, 6), axis=0, return_index=True, return_inverse=True)
    back = back.ravel()
    points, mask = p[first].astype(float), weight[first, None]
    tri = back[t]
    tri = tri[(tri[:, 0] != tri[:, 1]) & (tri[:, 1] != tri[:, 2]) & (tri[:, 0] != tri[:, 2])]
    m = bpy.data.meshes.new(job.stem)
    m.from_pydata(points.tolist(), [], tri.tolist())
    m.update()
    edges = np.empty(len(m.edges)*2, np.int32)
    m.edges.foreach_get('vertices', edges)
    a, b = edges.reshape(-1, 2).T
    matrix = sparse.csr_matrix((np.ones(len(a)), (a, b)), (len(points),)*2)
    matrix = matrix + matrix.T
    matrix = sparse.diags(1 / np.maximum(1, matrix.sum(axis=1).A1)) @ matrix
    # Relax on the zygoma, jaw hinge and temple, not on the lips, lids or helix.
    # Project a bounded distance along the surface normal, never along UV seams.
    n = np.empty((len(points), 3), np.float32)
    m.vertices.foreach_get('normal', n.ravel())
    target = points.copy()
    for _ in range(12):
        target += .45 * (matrix @ target - target)
    d = ((target - points)*n).sum(axis=1, keepdims=True)
    # A very thin triangle can turn over if each corner moves along its own
    # normal. Diffuse displacement, then bound its component-wise variation
    # against *both* the unmodified surface and the primary landmark warp.
    change = n * mask * (.0025 * np.tanh(d/.0025))
    for _ in range(7):
        change += .60*(matrix @ change - change)
    change *= mask
    ref = src['reference'][first].astype(float)

    def areas(q):
        a, b, c = q[tri].transpose(1,0,2)
        return np.cross(b-a, c-a)

    baseline = areas(ref)
    sq = np.sum(baseline*baseline,axis=1)
    # Scale only the secondary sculpt. Interpolate the scale continuously
    # over the one-ring so that recesses do not move into adjacent triangles.
    strength = np.ones_like(mask)
    for i in range(32):
        moved = areas(points+change*strength)
        dot = np.sum(moved*baseline,axis=1)
        bad = (sq>1e-24)&((dot < .25*sq)|(dot*dot < .35*sq*np.sum(moved*moved,axis=1)))
        if not bad.any():
            break
        strength[tri[bad]] *= .38
        for _ in range(4):
            strength = np.minimum(strength, matrix @ strength)
    else:
        raise ValueError('Could not bound the facial correction on '+job.stem)
    points += change*strength

    m.vertices.foreach_set('co', np.ascontiguousarray(points,dtype=np.float32).ravel())
    m.update()
    m.vertices.foreach_get('normal', n.ravel())
    soft = n.astype(float)
    for _ in range(3):
        soft = .67*soft + .33*(matrix @ soft)
    blend = gate((np.sum(old*soft[back], axis=1, keepdims=True)-.48)/.34)*mask[back]
    ns = old + blend*(soft[back]-old)
    ns /= np.maximum(1e-12, np.linalg.norm(ns,axis=1,keepdims=True))
    np.savez(job.with_suffix('.out.npz'),xyz=p + (points - p[first])[back],normal=ns)
    bpy.data.meshes.remove(m)


if __name__ == '__main__':
    for job in Path(sys.argv[-1]).glob('*.input.npz'):
        smooth_role(job)
