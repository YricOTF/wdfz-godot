"""Fit facial projection independently of width, in the original strict profile view."""
from functools import lru_cache
import json
from pathlib import Path

import numpy as np


@lru_cache
def measurements():
    return json.loads(Path(__file__).with_name('student_side_profiles.json').read_text())


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x*x*(3-2*x)


def sagittal_sections(points, triangles, heights):
    """Intersect the real face triangles with horizontal planes, excluding ears and hair."""
    tri = points[triangles]
    result = np.full((len(heights),3), np.nan)
    for i,h in enumerate(heights):
        depths = []
        for a,b in ((0,1), (1,2), (2,0)):
            edge_a, edge_b = tri[:,a], tri[:,b]
            hit = (edge_a[:,1] <= h) != (edge_b[:,1] <= h)
            p, q = edge_a[hit], edge_b[hit]
            xyz = p+(q-p)*((h-p[:,1])/(q[:,1]-p[:,1]))[:,None]
            visible = (abs(xyz[:,0]) < 29) & (xyz[:,2] > 27)
            if np.any(visible):
                candidates=xyz[visible]
                depths.append(candidates[np.argmax(candidates[:,2])])
        if depths:
            result[i] = max(depths,key=lambda row:row[2])
    return result


def sagittal_front(points, triangles, heights):
    return sagittal_sections(points,triangles,heights)[:,2]


def refine_profile_normals(points, triangles, heights, target):
    # At the undersides of the nose and lips, moving points only forward gives a ridge.
    # Move a small, three-dimensional neighbourhood along the sagittal surface normal instead.
    hits=sagittal_sections(points,triangles,heights)
    valid=np.isfinite(hits[:,2])&(heights<4)&(heights>-125)
    if valid.sum()<5:
        return
    controls=hits[valid].copy()
    controls[:,0]=abs(controls[:,0])
    h=heights[valid]
    slope=(sagittal_front(points,triangles,h+1.3)-sagittal_front(points,triangles,h-1.3))/2.6
    slope=np.clip(np.nan_to_num(slope),-2.75,2.75)
    normals=np.column_stack((-slope,np.ones(len(slope))))/np.hypot(slope,1)[:,None]
    radii=np.column_stack((np.where(h>-56,9.5,15.),np.full(len(h),6.3),np.full(len(h),11.5)))
    def influence(vertices):
        d=(vertices[:,None]-controls[None])/radii[None]
        return np.exp(-.5*np.einsum('mni,mni->mn',d,d))
    response=influence(controls)*(normals[None,:,1]-slope[:,None]*normals[None,:,0])
    residual=target[valid]-controls[:,2]
    amplitudes=np.linalg.solve(response.T@response+np.eye(len(h))*.63,response.T@residual)
    amplitudes=np.clip(amplitudes,-2.65,2.65)
    selection=(abs(points[:,0])<56)&(points[:,1]>-150)&(points[:,1]<23)&(points[:,2]>28)
    area=points[selection].copy()
    area[:,0]=abs(area[:,0])
    delta=influence(area)@(amplitudes[:,None]*normals)
    delta*=np.minimum(1.,3.55/(np.linalg.norm(delta,axis=1)+1e-8))[:,None]
    points[selection,1:]+=delta


def smooth_curve(x, stations, values):
    # Shape-preserving cubic rather than linear triangular ridges at the nose base and mouth.
    widths = np.diff(stations)
    slopes = np.diff(values) / widths
    tangent = np.r_[slopes[0], (slopes[:-1]+slopes[1:])*.5, slopes[-1]]
    tangent[1:-1] *= slopes[:-1]*slopes[1:] > 0
    limits = 3*np.minimum(np.r_[abs(slopes[0]),abs(slopes)], np.r_[abs(slopes),abs(slopes[-1])])
    tangent = np.clip(tangent, -limits, limits)
    i = np.clip(np.searchsorted(stations,x)-1, 0, len(widths)-1)
    t = np.clip((x-stations[i])/widths[i],0,1)
    return (1+2*t)*(1-t)**2*values[i] + t*(1-t)**2*widths[i]*tangent[i] + t*t*(3-2*t)*values[i+1] + t*t*(t-1)*widths[i]*tangent[i+1]


def fit_side_vertices(body, triangles, eye_ids, role, face_height):
    ids = np.unique(triangles)
    scale = 1690/np.ptp(body[ids,1])
    eye = body[eye_ids].mean(0)
    # HM08 12224 is the fixed tragal landmark, anterior to the left ear opening.
    origin = np.array([0.,eye[1],body[12224,2]])
    axes = np.array([scale,scale*face_height,scale])
    points = (body-origin)*axes
    x,y,depth = points.T.copy()
    w = abs(x)
    face = smoothstep((depth-13)/52) * smoothstep((142-w)/36)
    malar = np.exp(-((w-45)/25)**2-((y+25)/29)**2)
    maxilla = np.exp(-((w-26)/16)**2-((y+64)/24)**2)
    ramus = np.exp(-((w-47)/21)**2-((y+81)/31)**2)
    temple = np.exp(-((w-66)/14)**2-((y-4)/30)**2)
    # Width, projection and dental arcade taper are independent. This leaves the measured
    # nasal ridge intact as the oblique cheek turns back towards the ear.
    breadth, cheek, dental, jaw = {
        'lin': (2.7,5.9,4.4,2.8), 'shen': (1.4,4.2,3.7,2.9),
        'qiao': (4.1,6.4,5.2,3.3), 'xu': (2.6,5.6,4.8,2.5),
        'class_boy': (3.7,5.3,3.0,2.7), 'class_girl': (3.7,5.1,3.3,2.6),
        'teacher': (1.6,3.0,2.4,1.8)}[role]
    points[:,0] -= np.sign(x)*breadth*face*(.74*malar+.72*ramus+.28*temple)
    points[:,2] -= face*(cheek*malar+dental*maxilla+jaw*ramus+1.8*temple)
    # Keep the underside of the chin connected to the soft upper neck as it recedes.
    junction = np.exp(-((depth-56)/28)**2-((y+103)/25)**2-(w/47)**2)
    points[:,1] -= 2.3*junction
    points[:,2] += 2.5*junction
    if role in ('lin','shen','qiao','xu'):
        # The original faces have more distance between their irises and less angular jaw
        # breadth relative to that distance. Move both sockets with their globe attachment.
        eye_spacing, mandibular, zygomatic, chin_lift = {
            'lin':(2.05,7.65,3.9,3.1),'shen':(1.00,4.1,1.35,1.0),
            'qiao':(1.85,7.60,4.15,1.80),'xu':(.90,3.9,1.25,1.90)}[role]
        eye_region=np.exp(-((w-32)/19)**4-(y/15.8)**2)*smoothstep((depth-22)/40)
        points[:,0]+=np.sign(x)*eye_spacing*eye_region
        if role=='lin':
            inner=np.exp(-((w-18)/11)**2-((y-18)/8.6)**2)*smoothstep((depth-35)/40)
            points[:,1]+=np.where(x<0,2.35,-.75)*inner
            points[:,0]-=np.sign(x)*1.0*inner
            points[:,2]+=1.45*inner
            furrow=np.exp(-((w-5.2)/2.7)**2-((y-22)/9.)**2)
            points[:,2]-=.85*furrow*smoothstep((depth-48)/31)
        if role=='qiao':
            points[:,2]+=.9*np.exp(-((w-7.2)/5.7)**2-((y+61.)/10.9)**2)*smoothstep((depth-49)/30)

        jawline=np.exp(-((y+76)/39)**4-((w-54)/28)**2)
        cheekbone=np.exp(-((y+25)/32)**2-((w-61)/20)**2)
        side_face=smoothstep((depth+10)/66)
        face_width=smoothstep((depth+50)/48)
        points[:,0]-=np.sign(x)*face_width*(mandibular*jawline+zygomatic*cheekbone)
        points[:,1]+=chin_lift*np.exp(-((y+112)/32)**2-(w/46)**4)*side_face
        # Ease the root of each ala into the maxilla rather than outlining the nose in front.
        alar=np.exp(-((w-16.2)/8.4)**2-((y+40.0)/13)**2)*smoothstep((depth-39)/38)
        points[:,2]+=2.1*alar
        seam=points[[474,493],1].mean()
        mouth=np.exp(-(w/25)**4)*smoothstep((depth-39)/36)
        dist=points[:,1]-seam
        lip_lift={'lin':2.6,'shen':1.5,'qiao':1.9,'xu':1.35}[role]
        points[:,1]+=mouth*(lip_lift*np.exp(-(dist/19)**2)
                     -.32*np.minimum(dist,0)*np.exp(-((dist+5)/12)**2))
        cupid=np.exp(-((w-6.5)/3.9)**2)-.62*np.exp(-(w/3.6)**2)
        points[:,1]+=mouth*(1.1*cupid*np.exp(-((dist-5)/4.4)**2)
                     +.44*np.exp(-((dist+4)/3.7)**2))
        points[:,2]+=mouth*(1.36*np.exp(-(dist/2.85)**2)-.8*np.exp(-((dist+8)/5.3)**2)
                     +.57*np.exp(-((dist-3.4)/3.9)**2)*np.exp(-((w-6.4)/11)**2))
    # Register three distinct volumes in front of, on and behind the tragus. The outer
    # helix remains proud of the cheek. The arch turns into the masseter smoothly below
    # the ear, without extending the inset to the already narrow chin.
    lateral_depth=smoothstep((depth+62)/32)*(1-smoothstep((depth-16)/63))
    lateral_width=smoothstep((w-41)/32)
    course=smooth_curve(y,np.array([-91,-77,-65,-54,-43,-26,-8,11,27,46,64.]),
                        np.array([0,.045,.28,.64,.97,1.,.90,.67,.40,.12,0.]))
    shrink={'lin':12.3,'shen':9.4,'qiao':14.1,'xu':8.65,
            'class_boy':8.3,'class_girl':9.6,'teacher':6.1}[role]
    preauricular=np.exp(-((depth-6)/20)**2-((y+38)/21)**2)
    ear_muscle=shrink*course*lateral_depth+1.8*preauricular
    # The zygomatic process travels forward and slightly down. Beneath it, the soft buccal
    # pad fills the front of the masseter instead of leaving a flat plane from ear to mouth.
    arch_level=-7.-.15*np.maximum(depth,0)
    arch=np.exp(-((depth-25)/29)**2-((y-arch_level)/9.5)**2)
    muscle_depth=10.+.16*(-y-26)
    masseter=np.exp(-((depth-muscle_depth)/14)**2-((y+44)/18)**2)
    buccal=np.exp(-((depth-50)/20)**2-((y+41)/19)**2)
    shape=ear_muscle-(1.3*arch+1.18*masseter+1.65*buccal)
    points[:,0]-=np.sign(x)*lateral_width*shape
    pad={'lin':2.45,'shen':1.45,'qiao':4.8,'xu':2.10,
         'class_boy':1.4,'class_girl':2.4,'teacher':1.8}[role]
    lower_cheek=np.exp(-((depth-29)/24)**2-((y+46)/24)**2)*smoothstep((w-33)/25)
    points[:,0]+=np.sign(x)*pad*lower_cheek
    if role=='teacher':
        lower_eye=np.exp(-((w-32)/17)**4)
        infraorbital=1.5*np.exp(-((y+7.5)/4.8)**2)-1.15*np.exp(-((y+14.)/3.9)**2)
        crease=14.9+.245*np.clip(-y-47,0,40)
        philtral=(np.exp(-((w-crease-4.1)/4.6)**2)-1.38*np.exp(-((w-crease)/2.7)**2))
        points[:,2]+=(lower_eye*infraorbital+philtral*np.exp(-((y+65)/20)**4))*smoothstep((depth-32)/37)

    # The original lobule reaches slightly below the masseter origin and remains separate
    # from the jaw. Lower it about four millimetres; a broad fade keeps the ear root attached.
    lobule=np.exp(-((depth+6)/17.5)**2-((y+36)/15)**2)*smoothstep((w-66)/18)
    points[:,1]-=lobule*(4.8 if role in ('lin','qiao') else 3.1)
    points[:,2]+=.85*lobule
    if role=='qiao':
        # The athletic reference shows a narrow strip of pinna in front, despite the
        # full helix seen in profile. Rotate the ear about its own anterior attachment.
        ear=points[12224].copy()
        level=points[:,1]-ear[1]
        fore=points[:,2]-ear[2]
        offset=abs(points[:,0])-abs(ear[0])
        auricle=(smoothstep((offset+6.)/10.)*smoothstep((fore+45)/14.)
                 *(1-smoothstep((fore-3.)/13.))*smoothstep((level+39)/13.)
                 *(1-smoothstep((level-32)/17.)))
        angle=np.deg2rad(22.)*auricle
        side=abs(ear[0])+np.cos(angle)*offset+np.sin(angle)*fore
        points[:,0]=np.sign(x)*side
        points[:,2]=ear[2]-np.sin(angle)*offset+np.cos(angle)*fore
        lobule=np.exp(-((level+29)/9.3)**2-(fore/15.5)**2)*smoothstep((offset+4)/12)
        points[:,1]+=lobule*(2.25*np.clip((offset-2)/12,0,1)-1.1*np.exp(-((fore+6)/7)**2))
        # The *lateral* lower helix tapers to her cheek. Preserve the relief of the concha
        # by scaling its depth off the hinge, rather than clipping every vertex to a plane.
        taper=np.exp(-((level+24)/17.)**2)*np.exp(-((fore+4.)/18.)**2)
        lobe_offset=np.maximum(0,abs(points[:,0])-abs(ear[0])+3.)
        points[:,0]-=np.sign(x)*(.31*taper*lobe_offset+1.5*taper*smoothstep((offset+1)/8))
        shell_tip=np.exp(-((level-17)/10.5)**2-((fore+20)/12.)**2)*smoothstep((offset-2)/9)
        points[:,0]-=2.15*np.sign(x)*shell_tip
        points[:,1]-=.84*shell_tip

        # Restore the reference cheek pad on the front of the masseter, leaving the ear
        # angle independent. Its wide, soft descent into the chin is visible on both turns.
        cheek_pad=np.exp(-((depth-36)/34)**2-((y+46)/30.)**2)*smoothstep((w-30)/25)
        chin_pad=np.exp(-((w-30)/16)**2-((y+94)/17.)**2)*smoothstep((depth-27)/31)
        points[:,0]+=np.sign(x)*(2.85*cheek_pad+1.65*chin_pad)
        points[:,2]+=.71*np.exp(-((w-18)/15.)**2-((y+94.)/13.)**2)*smoothstep((depth-38)/30)
        lip_y=points[[474,493],1].mean()
        v=points[:,1]-lip_y
        mouth=np.exp(-((w-19.)/12.8)**2-(v/13.0)**2)*smoothstep((depth-35)/27)
        points[:,0]+=np.sign(x)*3.85*mouth*smoothstep(w/14.)
        cupid=np.exp(-((w-6.3)/3.9)**2)-.39*np.exp(-(w/3.5)**2)
        points[:,1]+=1.05*cupid*np.exp(-((v-5.2)/4.3)**2)*smoothstep((depth-43)/29)
        points[:,2]+=.85*np.exp(-((w-7)/5.1)**2-((v-3.8)/3.8)**2)*smoothstep((depth-46)/27)
        alae=np.exp(-((w-12.9)/7.4)**2-((y+41.6)/10.2)**2)*smoothstep((depth-44)/32)
        points[:,0]+=np.sign(x)*1.70*alae
        points[:,2]+=1.50*alae
        naris=np.exp(-((w-10.7)/4.1)**2-((y+42.0-.21*(w-10.7))/2.9)**2)
        rim=np.exp(-((w-15.3)/4.9)**2-((y+42.3)/4.2)**2)
        points[:,2]+=smoothstep((depth-42)/31)*(.72*rim-2.10*naris)
        septum=np.exp(-(w/4.6)**2-((y+45.8)/5.7)**2)*smoothstep((depth-48)/33)
        points[:,1]-=.82*septum

        under_eye=np.exp(-((w-31)/17)**4-((y+7.8)/4.9)**2)*smoothstep((depth-34)/38)
        points[:,2]+=1.33*under_eye
    if role=='class_girl':
        # A second actor, with a shorter lower face and softer, higher malar tissue. Leave
        # the observed alar span virtually unchanged relative to her own interpupillary distance.
        orbital=np.exp(-((w-31)/18.)**4-(y/17.)**2)*smoothstep((depth-27)/39)
        points[:,0]+=np.sign(x)*1.20*orbital
        lift=smooth_curve(y,np.array([-146,-120,-106,-89,-73,-58,-44,-27,16.]),
                          np.array([1.9,8.2,7.7,5.6,4.05,2.25,.75,0.,0.]))
        points[:,1]+=lift*smoothstep((depth+23)/70)*np.exp(-(w/79)**6)
        lower=np.exp(-((y+70)/35.)**4-((w-54)/24.)**2)
        upper=np.exp(-((y+31)/28.)**2-((w-63)/20.)**2)
        points[:,0]-=np.sign(x)*smoothstep((depth+47)/46)*(7.30*lower+3.80*upper)
        # Trim the outer soft tissue below the earlobe to her reference proportions;
        # the pinna, forward cheek cushion and rounded tip of the chin keep their volume.
        outer_ramus=np.exp(-((y+69.)/37.)**4-((w-54.)/24.)**4)
        points[:,0]-=2.45*np.sign(x)*outer_ramus*smoothstep((depth+25.)/39.)
        pretragal=np.exp(-((y+41.)/34.)**4-((w-57.)/21.)**4)
        points[:,0]-=2.1*np.sign(x)*pretragal*smoothstep((depth+12.)/23.)
        malar_cushion=np.exp(-((w-39)/18.)**2-((y+23)/17.)**2)*smoothstep((depth-23)/40)
        points[:,2]+=1.9*malar_cushion
        lower_lid=np.exp(-((w-32.)/16.4)**4-((y+7.7)/4.0)**2)*smoothstep((depth-31)/40)
        points[:,2]+=.94*lower_lid
        mouth_height=points[[474,493],1].mean()
        mouth=np.exp(-((w-20.)/12.2)**2-((points[:,1]-mouth_height)/14.)**2)*smoothstep((depth-29)/36)
        points[:,0]+=5.60*np.sign(x)*mouth*smoothstep(w/13.)
        nares=np.exp(-((w-14.)/5.7)**2-((y+43.)/11.)**2)*smoothstep((depth-36)/38)
        points[:,0]+=.50*np.sign(x)*nares
        nose_tip=np.exp(-(w/10.)**2-((y+34.3)/8.8)**2)*smoothstep((depth-47)/33)
        wing=np.exp(-((w-12.)/6.9)**2-((y+40.)/7.9)**2)*smoothstep((depth-42)/35)
        points[:,2]+=1.55*nose_tip+np.where(x>0,2.15,1.42)*wing
        # The centre of her own right cheek stays fleshy even as the opposite corner snarls.
        small_pad=np.exp(-((w-37)/15.)**2-((y+50)/20.)**2)*smoothstep((depth-24)/40)
        points[:,2]+=np.where(x<0,1.62,.68)*small_pad
        ear=points[12224].copy()
        level=points[:,1]-ear[1]
        fore=points[:,2]-ear[2]
        offset=abs(points[:,0])-abs(ear[0])
        auricle=(smoothstep((offset+5)/11)*smoothstep((fore+43)/13)*(1-smoothstep((fore-3)/14))
                 *smoothstep((level+39)/12)*(1-smoothstep((level-18)/14)))
        angle=np.deg2rad(15.)*auricle
        points[:,0]=np.sign(x)*(abs(ear[0])+np.cos(angle)*offset+np.sin(angle)*fore)
        points[:,2]=ear[2]-np.sin(angle)*offset+np.cos(angle)*fore
    spec = measurements().get(role)
    if spec:
        xy=np.asarray(spec['trace'])
        mm=spec['neutral_height_mm']/spec['height_px']
        heights=(spec['eye'][1]-xy[:,1])*mm
        target=(spec['ear'][0]-xy[:,0]+.5)*mm
        order=np.argsort(heights)
        heights,target=heights[order],target[order]
        face_tris=triangles[(points[triangles,1].max(axis=1)>-156) &
                            (points[triangles,1].min(axis=1)<106) &
                            (points[triangles,2].max(axis=1)>25)]
        # Align the nose tip and closed mouth vertically first. Fitting a raw scanline
        # at the wrong height carves grooves through the nasal wings and both lips.
        ref_features = {'lin':(106,126),'shen':(110,126),'qiao':(102,119),'xu':(127,145),'teacher':(94,114)}
        if role in ref_features:
            tip_row,lip_row=ref_features[role]
            nose_h=points[5054,1]
            lip_h=points[[474,493],1].mean()
            tip_goal=(spec['eye'][1]-tip_row)*mm
            lip_goal=(spec['eye'][1]-lip_row)*mm
            dy_tip=np.clip(tip_goal-nose_h,-5.0,5.0)
            dy_lip=np.clip(lip_goal-lip_h,-4.0,4.0)
            dy=smooth_curve(points[:,1],np.array([lip_h-47,lip_h,nose_h,0.,32.]),
                            np.array([0.,dy_lip,dy_tip,0.,0.]))
            points[:,1]+=dy*smoothstep((points[:,2]-22)/58)*np.exp(-(w/51)**4)
        measured=sagittal_front(points,face_tris,heights)
        present=np.isfinite(measured)
        h=heights[present]
        delta=np.clip(target[present]-measured[present],-11,10)
        samples=np.r_[h[0]-26,h,h[-1]+26]
        values=np.r_[0,delta,0]
        # A broad continuous depth correction extends into the maxilla and jaw. Finer
        # corrections follow the nose or the vermilion only, fading with both transverse
        # distance and actual depth behind the centreline. This avoids horizontal ridges.
        def blend(positions, data, radius):
            weights=np.exp(-.5*((positions[:,None]-samples)/radius)**2)
            return (weights@data)/(weights.sum(1)+.0005)
        cy=points[:,1]
        broad=blend(cy,values,15.0)
        remain=values-blend(samples,values,15.0)
        local=blend(cy,remain,5.6)
        radius=17.5-7.0*np.exp(-((cy+33)/22)**2)
        contour=np.interp(cy,h,measured[present])
        front_depth=np.maximum(0,contour-points[:,2])
        surface=np.exp(-(front_depth/16.0)**2)
        frontal=smoothstep((points[:,2]-25)/48)
        fade=smoothstep((cy-h[0]+26)/26)*smoothstep((h[-1]+26-cy)/26)
        points[:,2]+=fade*frontal*(broad*np.exp(-(w/47)**4)
                          +.62*local*np.exp(-(w/radius)**2)*surface)
        if role in ('lin','shen','qiao','xu'):
            refine_profile_normals(points,face_tris,heights,target)
    body[:] = points/axes+origin
