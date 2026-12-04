"""Local geometric ambient visibility from the neighbouring oriented facial triangles."""
from collections import defaultdict
from itertools import product

import numpy as np


def cavity_visibility(world,faces,eye):
    triangles=np.array([[p[0][0],p[i][0],p[i+1][0]] for p in faces for i in range(1,len(p)-1)])
    tri=world[triangles]
    selected=(tri[:,:,1].min(1)<eye[1]+.051)&(tri[:,:,1].max(1)>eye[1]-.14)&(tri[:,:,2].min(1)<eye[2]+.116)
    triangles=triangles[selected]
    tri=world[triangles]
    cross=np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0])
    norm=np.linalg.norm(cross,axis=1)
    normals=cross/np.maximum(norm[:,None],1e-12)
    verts=np.zeros_like(world)
    for i in range(3):
        np.add.at(verts,triangles[:,i],cross)
    verts/=np.maximum(1e-12,np.linalg.norm(verts,axis=1,keepdims=True))
    centres=tri.mean(1)
    radius=.021
    cells=defaultdict(list)
    for i,cell in enumerate(np.floor(centres/radius).astype(int)):
        cells[tuple(cell)].append(i)
    blocks={}
    out=np.ones(len(world))
    for v in np.unique(triangles):
        point=world[v]
        cell=tuple(np.floor(point/radius).astype(int))
        if cell not in blocks:
            blocks[cell]=np.array([i for shift in product((-1,0,1),repeat=3)
                    for i in cells.get(tuple(a+b for a,b in zip(cell,shift)),())],dtype=int)
        ids=blocks[cell]
        delta=centres[ids]-point
        d2=np.einsum('ij,ij->i',delta,delta)
        close=(d2<radius**2)&(d2>.0007**2)
        if not np.any(close): continue
        ids=ids[close]; d2=d2[close]
        ray=delta[close]/np.sqrt(d2[:,None])
        facing=np.maximum(0,ray@verts[v]-.025)
        blocking=np.maximum(0,-np.einsum('ij,ij->i',ray,normals[ids]))
        # The projected solid angle of each patch, attenuated over 21 mm. Clipping bounds
        # creases without lighting the image as if it were permanently in a shadow.
        cover=np.sum(norm[ids]*.5*facing*blocking*(1-d2/radius**2)/(np.pi*d2))
        out[v]=1-np.clip(cover,0,.48)
    return out
