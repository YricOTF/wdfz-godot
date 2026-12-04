"""Prescription frames fitted to the student's or teacher's eyes and outer ears."""
import numpy as np


def add_glasses(mesh, role, eye, skin, skin_faces):
    # Positive local X points from the nose towards the temple of either eye.
    # The thin metal teacher rims and Shen's upper acetate rims taper differently.
    teacher = role == 'teacher'
    half_width, half_height = (.0256,.0150) if teacher else (.0273,.0166)
    anchors = np.array([
        [-1., .39], [-.92, .76], [-.64, .94], [-.08, 1.01], [.59,.97],
        [.91,.85], [1., .61], [.985,.10], [.89,-.64], [.72,-.89],
        [.23,-.99], [-.48,-.96], [-.80,-.79], [-.91,-.49],
    ])
    outline=[]
    for i, start in enumerate(anchors):
        prior,end,following=anchors[i-1],anchors[(i+1)%len(anchors)],anchors[(i+2)%len(anchors)]
        for t in (0.,.25,.50,.75):
            smooth=.5*((2*start)+(-prior+end)*t+(2*prior-5*start+4*end-following)*t*t+
                       (-prior+3*start-3*end+following)*t**3)
            outline.append(smooth)
    outline=np.array(outline)
    cx=abs(eye[0])
    cy=eye[1]-(.003 if teacher else .0041)
    lens_z=eye[2]-(.0205 if teacher else .0220)
    tint='73716a' if teacher else '3f3936'
    idx=np.array([[face[0][0],face[i][0],face[i+1][0]]
                  for face in skin_faces for i in range(1,len(face)-1)])
    polygons=skin[idx]
    # Use the naked face rather than hair or HM08 joint proxies as the obstacle.
    local=(polygons[:,:,1].max(axis=1)>cy-.028) & (polygons[:,:,1].min(axis=1)<cy+.024)
    a,b,c=polygons[local].transpose(1,0,2)
    u,v=b-a,c-a
    det=u[:,0]*v[:,1]-u[:,1]*v[:,0]
    good=abs(det)>1e-10
    denominator=np.where(good,det,1.0)

    def face_depth(x,y):
        dx,dy=x-a[:,0],y-a[:,1]
        bu=(dx*v[:,1]-dy*v[:,0])/denominator
        bv=(u[:,0]*dy-u[:,1]*dx)/denominator
        hit=good & (bu>=0)&(bv>=0)&(bu+bv<=1)
        return float((a[:,2]+bu*u[:,2]+bv*v[:,2])[hit].min()) if hit.any() else float('inf')

    # Fit a common plane to the two lenses so neither lower/inner wire vanishes
    # into a high nasal sidewall. Each nose pad can still rest on its own side.
    safe=0.
    for side in (-1,1):
        for u0,v0 in outline:
            x,y=side*(cx+u0*half_width),cy+v0*half_height
            z=lens_z+.0038*u0-.0016*v0
            safe=max(safe,z-face_depth(x,y)+.0022)
    lens_z-=safe
    lens_shape=[]
    for side in (-1,1):
        def on_rim(u,v):
            return np.array([side*(cx+u*half_width),cy+v*half_height,lens_z+.0038*u-.0016*v])
        rim=[on_rim(u,v) for u,v in outline]
        # Wire remains continuous below the eye. The wider browline replaces the
        # uniform thick frame that used to obscure the eyelids in close-up.
        radius=(.00040 if teacher else .00058)+(.00021 if teacher else .00056)*np.clip((outline[:,1]+.28)/1.10,0,1)
        mesh.tube(rim+rim[:1],radius.tolist()+[radius[0]],tint,'Head',8)
        lens_shape.append((side,rim,on_rim(0,0)-[0,0,.0012]))
        hinge=on_rim(.976,.60)
        front=np.array([side*(abs(hinge[0])+.004),hinge[1]+.0005,hinge[2]+.001])
        tragion=skin[12224]
        # Measure the actual side of this fitted skull and carry the earpiece
        # down behind the ear, along the temple of the same character.
        ear_x=abs(tragion[0])+.0028
        ear_y=tragion[1]+.012
        ear_z=tragion[2]+.003
        path=[hinge,front,np.array([side*(abs(front[0])+.0036),hinge[1]+.0011,hinge[2]+.015]),
              np.array([side*(ear_x+.0011),ear_y+.003,ear_z-.017]),
              np.array([side*ear_x,ear_y,ear_z]),np.array([side*(ear_x-.0013),ear_y-.006,ear_z+.010]),
              np.array([side*(ear_x-.0030),ear_y-.014,ear_z+.014])]
        mesh.tube(path,[.00088,.00155,.00124,.00087,.00105,.00128,.0011],
                  '49474a' if teacher else '423a35','Head',8)
        screw=hinge+np.array([side*.002,0,-.0009])
        mesh.oval(screw,(.00066,.00066,.00026),'9d9990','Head',8,3)
        pad=on_rim(-.93,.16)+np.array([-side*.001,-.001,.0031])
        pad[2]=min(pad[2]+.006,face_depth(pad[0],pad[1])-.0008)
        mesh.tube([on_rim(-.96,.28),pad],.00047,tint,'Head',6)
        mesh.oval(pad,(.0017,.0031,.0011),'8a7971','Head',10,4)
    half_bridge=cx-half_width*.94
    bridge=[]
    for t in np.linspace(-1.,1.,11):
        x=half_bridge*t
        y=cy+half_height*(.31+.23*(1-t*t))
        bridge.append([x,y,min(lens_z-.0036-.0016*(1-t*t),face_depth(x,y)-.0022)])
    mesh.tube(bridge,.00059 if teacher else .00107,tint,'Head',8)
    mesh.prescription_lenses=lens_shape


def add_lens_surface(glb, mesh):
    """A single transparent draw for both lenses, centred in their physical rims."""
    if not hasattr(mesh,'prescription_lenses'):
        return
    positions,normals,triangles=[],[],[]
    for side,rim,center in mesh.prescription_lenses:
        start=len(positions)
        positions.append(center)
        normals.append(np.array([side*.09,-.08,-1.0]))
        for point in rim:
            vec=point-center
            positions.append(center+.968*vec)
            normals.append(np.array([side*.09+vec[0]*3,-.08+vec[1]*3,-1.]))
        for i in range(len(rim)):
            f=[start,start+1+i,start+1+(i+1)%len(rim)]
            points=np.array([positions[j] for j in f])
            if np.cross(points[1]-points[0],points[2]-points[0])[2]>0: f.reverse()
            triangles.extend(f)
    normals=np.array(normals);normals/=np.linalg.norm(normals,axis=1,keepdims=True)
    n=len(positions);joints=np.zeros((n,4),int);weights=np.zeros((n,4));joints[:,0]=mesh.names.index('Head');weights[:,0]=1
    mat=len(glb.doc['materials']);glb.doc['materials'].append({
        'name':'ClearPrescriptionGlass','doubleSided':True,'alphaMode':'BLEND',
        'pbrMetallicRoughness':{'baseColorFactor':[.75,.84,.88,.028],'metallicFactor':0,'roughnessFactor':.16}})
    glb.doc['meshes'][0]['primitives'].append({'material':mat,'indices':glb.array(triangles,'SCALAR','H'),
        'attributes':{'POSITION':glb.array(positions,'VEC3',bounds=True),'NORMAL':glb.array(normals,'VEC3'),
                      'JOINTS_0':glb.array(joints,'VEC4','B'),'WEIGHTS_0':glb.array(weights,'VEC4')}})
