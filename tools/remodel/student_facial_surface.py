"""Round the visible cheek, ear and jaw contour without subdividing the body or its rig."""
import numpy as np


def lip_curve(world, neutral, indices):
    """Ordered anatomical edge in the fitted mesh, including both commissures."""
    ids = np.asarray(indices)
    reflected = [np.argmin(np.sum((neutral-neutral[i]*[-1,1,1])**2,axis=1)) for i in ids]
    vertices = world[np.unique(np.r_[ids,reflected])]
    return vertices[np.argsort(vertices[:,0])]


def refine_skin_surface(world, uv, skin, joints, weights, eye, role):
    tris=np.array([[p[0],p[i],p[i+1]] for p in skin for i in range(1,len(p)-1)],dtype=int)
    ids=tris[:,:,0]
    a,b,c=world[ids].transpose(1,0,2)
    area=np.cross(b-a,c-a)
    normal=np.zeros_like(world)
    for corner in ids.T:
        np.add.at(normal,corner,area)
    normal/=np.maximum(np.linalg.norm(normal,axis=1,keepdims=True),1e-12)
    local=world-[0,eye[1],eye[2]]
    # A polygon shared by refined and unchanged regions still uses the same curved midpoint.
    # Keep the dense cartilage, lash and lip rims, and every full-body vertex untouched.
    visible=(local[:,1]>-.125)&(local[:,1]<.058)&(local[:,2]<.118)
    cheek=(abs(local[:,0])>.035)&(local[:,1]<.040)
    edges=np.unique(np.sort(ids[:,[[0,1],[1,2],[2,0]]].reshape(-1,2),axis=1),axis=0)
    nose=(abs(local[:,0])<.024)&(local[:,1]>-.059)&(local[:,1]<-.023)&(local[:,2]<-.003)
    if role=='qiao':
        cheek|=nose
    edges=edges[np.all((visible&cheek)[edges],axis=1)]
    edge_vectors=world[edges[:,1]]-world[edges[:,0]]
    length=np.linalg.norm(edge_vectors,axis=1)
    limit=np.where(np.all(nose[edges],axis=1),.0020,.0040) if role=='qiao' else .0040
    edges=edges[length>limit]
    if not len(edges):
        return world,uv,skin,joints,weights
    a,b=edges.T
    vector=world[b]-world[a]
    na,nb=normal[a],normal[b]
    correction=(np.sum(vector*nb,axis=1)[:,None]*nb-np.sum(vector*na,axis=1)[:,None]*na)/8
    correction*=np.minimum(1,.00115/(np.linalg.norm(correction,axis=1,keepdims=True)+1e-12))
    midpoints=(world[a]+world[b])*.5+correction
    # Reuse native weights for the new edge points, including the chin-to-neck transition.
    counts=int(joints.max())+1
    influence=np.zeros((len(edges),counts))
    row=np.repeat(np.arange(len(edges)),4)
    for part in (a,b):
        np.add.at(influence,(row,joints[part].ravel()),weights[part].ravel()*.5)
    midj=np.argsort(-influence,axis=1)[:,:4]
    midw=np.take_along_axis(influence,midj,axis=1)
    midw/=np.maximum(1e-9,midw.sum(axis=1,keepdims=True))
    edge_map={tuple(pair):len(world)+i for i,pair in enumerate(edges)}
    extra_uv=[];uv_ids={};result=[]
    for tri in tris.tolist():
        corners=[tuple(x) for x in tri]
        mids=[]
        for p,q in zip(corners,corners[1:]+corners[:1]):
            vertex=edge_map.get(tuple(sorted((p[0],q[0]))))
            if vertex is None:
                mids.append(None)
                continue
            key=tuple(sorted((p[1],q[1])))
            if key not in uv_ids:
                uv_ids[key]=len(uv)+len(extra_uv)
                extra_uv.append((uv[p[1]]+uv[q[1]])*.5)
            mids.append((vertex,uv_ids[key]))
        n=sum(p is not None for p in mids)
        if n==0: result.append(corners)
        elif n==3:
            for i in range(3): result.append([corners[i],mids[i],mids[(i-1)%3]])
            result.append(mids)
        elif n==1:
            i=next(j for j in range(3) if mids[j] is not None)
            result.extend(([corners[i],mids[i],corners[(i+2)%3]],[mids[i],corners[(i+1)%3],corners[(i+2)%3]]))
        else:
            i=mids.index(None);a,b,c=corners[i],corners[(i+1)%3],corners[(i+2)%3]
            bc,ca=mids[(i+1)%3],mids[(i+2)%3]
            result.extend(([a,b,bc],[a,bc,ca],[ca,bc,c]))
    return np.vstack((world,midpoints)),np.vstack((uv,extra_uv)),result,np.vstack((joints,midj)),np.vstack((weights,midw))
