"""Sculpt the approved front-view facial landmarks onto each deformable HM08 head."""
from functools import lru_cache
import json
from pathlib import Path

import numpy as np


@lru_cache
def face_shapes():
    return json.loads(Path(__file__).with_name('student_landmarks.json').read_text())


def fit_portrait(body, base, role, eye, face_height):
    # The control table records front-plane positions and XYZ shifts, in millimetres relative
    # to the centre of the pupils. The depth component is deliberately weaker than the two
    # measured image axes. Neither the reference nor a projection of its pixels is distributed.
    controls = np.asarray(face_shapes().get(role, []))
    if not len(controls):
        return
    skin = np.unique([v for poly in base.groups['body'] for v, _ in poly])
    scale = 1690 / np.ptp(body[skin,1])
    local = (body-[0, eye[1], eye[2]]) * [scale, -scale*face_height, -scale]
    # Hold skull, ears and upper neck steady, while neighbouring eyelid, lip and cheek vertices
    # follow the same smooth deformation. Regularization keeps coincident closed lips stable.
    pins = np.array([[-92,-94],[0,-116],[92,-94],[-104,-22],[104,-22],[-94,60],[94,60],
                     [-64,130],[0,154],[64,130],[-43,-58],[43,-58]])
    xy = np.vstack((controls[:,:2], pins))
    target = np.vstack((controls[:,2:], np.zeros((len(pins), 3))))
    def average(p, values, radius):
        d2 = ((p[:, None]-xy[None, :])**2).sum(2)
        weights = np.exp(-d2/(2*radius**2))
        return weights @ values / (weights.sum(1,keepdims=True)+.015)
    # First move the whole jaw/cheek continuously, then apply a smaller local landmark
    # correction. A hard interpolator between lip and contour samples produces a pointed chin.
    residual = target-average(xy,target,29.0)
    mask = (abs(local[:,0])<119) & (local[:,1]>-120) & (local[:,1]<161) & (local[:,2]<73)
    selected = local[mask]
    delta = average(selected[:,:2],target,29.0)+.48*average(selected[:,:2],residual,12.0)
    delta *= [.94, .95, .68]
    depth = np.clip((70-selected[:,2])/38,0,1)
    delta *= (depth*depth*(3-2*depth))[:,None]
    body[mask] += delta / [scale,-scale*face_height,-scale]
