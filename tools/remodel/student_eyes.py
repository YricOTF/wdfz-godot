"""Register each iris to the visible sclera and paint the curved upper/lower lids."""
import numpy as np
from PIL import Image


def facing_depth(points, faces, eye):
    triangles = np.asarray([[p[0][0], p[i][0], p[i+1][0]] for p in faces for i in range(1,len(p)-1)])
    tri=points[triangles]
    area=(tri[:,:,1].min(1)<eye[1]+.020)&(tri[:,:,1].max(1)>eye[1]-.016)&(tri[:,:,2].min(1)<eye[2]+.014)
    a,b,c=tri[area].transpose(1,0,2)
    u,v=b-a,c-a
    det=u[:,0]*v[:,1]-u[:,1]*v[:,0]
    valid=abs(det)>1e-11
    det[~valid]=1.
    def query(x,ys):
        dx=x-a[:,0]
        dy=ys[:,None]-a[:,1]
        f=(dx*v[:,1]-dy*v[:,0])/det
        g=(dy*u[:,0]-dx*u[:,1])/det
        hit=valid&(f>=0)&(g>=0)&(f+g<=1)
        return np.where(hit,a[:,2]+f*u[:,2]+g*v[:,2],np.inf).min(1)
    return query


def eye_apertures(skin, skin_faces, globe, eye_faces, eye, role):
    skin_at=facing_depth(skin,skin_faces,eye)
    globe_at=facing_depth(globe,eye_faces,eye)
    heights=eye[1]+np.linspace(-.012,.015,78)
    result=[]
    for sign in (-1,1):
        arc=[]
        for offset in np.linspace(-.019,.019,53):
            x=sign*(abs(eye[0])+offset)
            face_z,eye_z=skin_at(x,heights),globe_at(x,heights)
            exposed=np.flatnonzero(np.isfinite(eye_z)&(eye_z<face_z+.000025))
            if len(exposed)>=2:
                arc.append((x,heights[exposed[-1]],heights[exposed[0]]))
        arc=np.array(sorted(arc))
        if len(arc)<7:
            raise ValueError(f'Unable to register the exposed eyeball for {role}')
        near=arc[(arc[:,0]>np.quantile(arc[:,0],.35))&(arc[:,0]<np.quantile(arc[:,0],.65))]
        # The target irises disappear under the upper lashes. The lower sclera stays visible.
        upward={'lin':.00095,'shen':.00095,'qiao':.00164,'xu':.00118,'class_girl':.00235}.get(role,.00125)
        center=[(arc[0,0]+arc[-1,0])*.5,near[:,1:].mean()+upward]
        result.append((np.array(center),arc))
    return result


def opaque_eyes(sources, asset):
    # The CC0 proxy has a second transparent corneal shell. Exclude it before registering
    # the aperture, since it extends through the lids while the true visible eyeball does not.
    alpha=np.asarray(sources.image('eyes/materials/brown_eye.png',512).getchannel('A'))
    def solid(poly):
        x,y=np.int32(asset.uv[[j for _,j in poly]].mean(0)*(alpha.shape[0]-1))
        return alpha[y,x]>127
    return [p for p in asset.faces if solid(p)]


def iris_material(world, eyes, faces, role):
    radius={'lin':6.05,'shen':5.78,'qiao':6.34,'xu':6.12,'class_girl':6.35}.get(role,5.85)
    pitch=43.0
    uv=np.empty((len(world),2))
    for sign,(center,_) in zip((-1,1),eyes):
        mask=sign*world[:,0]>0
        uv[mask]=.5+(world[mask,:2]-center)*[1000/pitch,-1000/pitch]
    polygons=[[(i,i) for i,_ in f] for f in faces]
    yy,xx=np.mgrid[-.5:.5:384j,-.5:.5:384j]*pitch
    dist,angle=np.hypot(xx,yy),np.arctan2(yy,xx)
    # A greyer sclera at the corners and under the lid makes the black-brown iris continuous
    # with its socket in a close-up. The corneal window and fine radial crypts share this UV.
    sides=(abs(xx)/15)**1.5
    cover=np.exp(-((yy+6.7)/4.0)**2)
    crimson=.6*np.cos(xx*1.2+np.sin(yy*.64))+.4*np.sin(yy*1.9+xx*.81)
    sclera=np.array([130.,119.,119.])-sides[:,:,None]*[7,16,16]-cover[:,:,None]*[17,17,14]
    sclera+=np.maximum(0,crimson-.57)[:,:,None]*[7,-1,-2]
    fibre=(.42*np.sin(96*angle+.3*dist)+.25*np.cos(167*angle+.6*dist)+.17*np.sin(234*angle)
           +.16*np.cos(43*angle-1.3*dist))
    inner=np.exp(-((dist-3.75)/1.75)**2)
    umber=np.array([38.,33.,34.])+inner[:,:,None]*[13,9,6]+fibre[:,:,None]*[13,9,7]
    ring=np.exp(-((dist-radius+.35)/.47)**2)
    umber-=ring[:,:,None]*[14,12,9]
    pupil=np.clip((2.70-dist)/.38,0,1)
    umber=umber*(1-pupil[:,:,None])+np.array([19.,17.,20.])*pupil[:,:,None]
    limbus=np.clip((radius+.45-dist)/.86,0,1)
    if role=='class_girl':
        sclera-=np.array([29.,22.,19.])
        umber*=np.array([.85,.87,.92])
    if role=='qiao':
        sclera-=np.array([7.,6.,5.])
        umber*=np.array([.91,.91,.94])
    rgb=sclera*(1-limbus[:,:,None])+umber*limbus[:,:,None]
    reflect=np.exp(-((xx+1.65)/.64)**2-((yy+2.05)/.45)**2)
    reflect+=.43*np.exp(-((xx-.32)/.35)**2-((yy+2.50)/.31)**2)
    rgb=rgb*(1-reflect[:,:,None]*.78)+np.array([244.,236.,226.])*reflect[:,:,None]*.78
    return uv,polygons,Image.fromarray(rgb.clip(0,255).astype('uint8'))


def lid_shading(x,y,eyes):
    upper,crease,lower=(np.zeros_like(x) for _ in range(3))
    for _,arc in eyes:
        at=np.clip((x-arc[0,0])/.0032,0,1)*np.clip((arc[-1,0]-x)/.0032,0,1)
        fraction=np.clip((x-arc[0,0])/(arc[-1,0]-arc[0,0]),0,1)
        top=np.interp(x,arc[:,0],arc[:,1])
        base=np.interp(x,arc[:,0],arc[:,2])
        distance=3.1e-3*np.sin(np.pi*fraction)**.66+.65e-3
        upper+=at*np.exp(-((y-top-.00015)/.00079)**2)
        crease+=at*np.exp(-((y-top-distance)/.00096)**2)
        lower+=at*np.exp(-((y-base+.00045)/.00115)**2)
    return upper,crease,lower


def lower_lid(x, y, eyes):
    """Small tear meniscus, pretarsal muscle roll and its lower transition."""
    margin, roll, fold = (np.zeros_like(x) for _ in range(3))
    for _, arc in eyes:
        fraction = np.clip((x-arc[0,0])/(arc[-1,0]-arc[0,0]), 0, 1)
        support = np.sin(np.pi*fraction)**.78
        edge = np.interp(x, arc[:,0], arc[:,2])
        below = edge-y
        margin += support*np.exp(-((below-.00050)/.00069)**2)
        roll += support*np.exp(-((below-.00265)/.00185)**2)
        fold += support*np.exp(-((below-.0026-.0032*support)/.00125)**2)
    return margin, roll, fold
