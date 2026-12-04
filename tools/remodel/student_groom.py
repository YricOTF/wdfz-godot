"""Fitted scalp surfaces, fringe locks, tied hair and classroom fabric damage."""
import numpy as np


class Groom:
    def __init__(self, skin, eye, role, guide_path=None, scalp_source=None):
        self.role=role
        section=skin[(skin[:,1]>eye[1]+.008)&(skin[:,1]<eye[1]+.16)]
        lo,hi=np.percentile(section,[.4,99.6],axis=0)
        self.origin=np.array([0.,eye[1],(lo[2]+hi[2])*.5])
        self.axes=np.array([(hi[0]-lo[0])/2,section[:,1].max()-eye[1],(hi[2]-lo[2])/2])
        points=skin[(skin[:,1]>eye[1]-.085)&(skin[:,1]<eye[1]+.16)]
        scaled=(points-self.origin)/self.axes
        radial=np.linalg.norm(scaled,axis=1)
        direction=scaled/np.maximum(radial[:,None],.0001)
        # Fit each ray to the actual scalp, including the rounded forehead and occiput.
        # Cap boundaries cannot sink into the forehead when the source haircut sweeps back.
        polar=np.linspace(.013,2.52,36)
        angle=np.linspace(-np.pi,np.pi,81)
        radii=np.empty((len(polar),len(angle)))
        for i,phi in enumerate(polar):
            rays=np.stack((np.sin(phi)*np.sin(angle),np.full(len(angle),np.cos(phi)),
                           -np.sin(phi)*np.cos(angle)),axis=-1)
            cosine=rays@direction.T
            near=np.argpartition(-cosine,7,axis=1)[:,:8]
            weight=1/np.maximum(.00006,1-np.take_along_axis(cosine,near,axis=1))
            radii[i]=(weight*radial[near]).sum(1)/weight.sum(1)
        # Close polar sampling gaps between the sparse native crown vertices.
        for _ in range(3):
            along=(np.roll(radii,1,axis=1)+2*radii+np.roll(radii,-1,axis=1))*.25
            radii[1:-1]=(along[:-2]+4*along[1:-1]+along[2:])/6
            radii[:,0]=radii[:,-1]=(radii[:,0]+radii[:,-1])*.5
        self.radii=radii
        from student_strands import build
        head={}
        if scalp_source is not None and role in ('qiao','class_girl'):
            skin_indices,polygons=scalp_source
            faces=np.array([(p[0][0],p[i][0],p[i+1][0]) for p in polygons for i in range(1,len(p)-1)])
            faces=np.searchsorted(skin_indices,faces)
            faces=faces[(skin[faces,1].min(axis=1)>eye[1]-.105)]
            used,local=np.unique(faces,return_inverse=True)
            head={'head_points':skin[used], 'head_faces':local.reshape(-1,3)}
        result = build(role, self.origin, self.axes, radii, guide_path, head)
        self.vertices, self.uv, triangles, self.cap_faces, self.tail_face_start, self.opaque_face_count = result
        self.faces = np.repeat(triangles[:, :, None], 2, axis=2)

    def texture(self):
        from student_strands import fiber_maps
        return fiber_maps(self.role)[0]

    def configure_material(self, glb, material_index, embed_image):
        from student_strands import hair_material
        hair_material(self.role, glb, material_index, embed_image)
        if self.role in ('qiao','class_girl'):
            from student_tied_grooms import root_maps,wet_maps
            albedo,relief,orientation=root_maps() if self.role=='qiao' else wet_maps()
            texture=embed_image(glb,'Forehead growth and parting density',albedo,True)
            normal=embed_image(glb,'Root relief',relief,True)
            direction=embed_image(glb,'Root tangent direction',orientation,True)
            self.root_material=len(glb.doc['materials'])
            name='SoftScalpRoots' if self.role=='qiao' else 'WetTempleWisps'
            glb.doc['materials'].append({'name':name,'alphaMode':'BLEND','doubleSided':True,
                'pbrMetallicRoughness':{'baseColorTexture':{'index':texture},'roughnessFactor':.59,'metallicFactor':0.},
                'normalTexture':{'index':normal,'scale':.76},
                'extensions':{'KHR_materials_specular':{'specularFactor':.48},
                              'KHR_materials_anisotropy':{'anisotropyStrength':.49,'anisotropyRotation':0.,
                                                        'anisotropyTexture':{'index':direction}}}})


def frayed_cuffs(mesh, coat, layout, role):
    rng = np.random.default_rng(47 if role=='class_boy' else 59)
    for side,sign in (('L',1),('R',-1)):
        sleeve = coat[(layout[:,0]*sign>.17) & (layout[:,1]<1.12) & (layout[:,1]>.83)]
        if not len(sleeve):
            continue
        hem = sleeve[:,1].min()
        lip = sleeve[sleeve[:,1] < hem+.018]
        centre = (lip.min(0)+lip.max(0))/2
        rx, rz = np.maximum(np.ptp(lip, axis=0)[[0,2]]*.5,.016)
        for a in np.linspace(0,2*np.pi,19,endpoint=False):
            d = rng.uniform(.005,.023)
            p = centre + [rx*np.sin(a),.002,-rz*np.cos(a)]
            p[1]=hem+.006+rng.uniform(0,.005)
            w=np.array([np.cos(a),0,np.sin(a)])*rng.uniform(.0006,.0016)
            q=p+[rng.uniform(-.003,.003),-d,rng.uniform(-.003,.003)]
            paint=('686766','444647','807d72','494a4d')[rng.integers(4)]
            ids = [mesh.vertex(pt,paint,'Elbow'+side) for pt in (p-w,p+w,q+.2*w,q-.2*w)]
            mesh.tris.extend([(ids[0],ids[1],ids[3]),(ids[1],ids[2],ids[3]),
                              (ids[3],ids[1],ids[0]),(ids[3],ids[2],ids[1])])
