"""Scalp roots and face-framing sections for the athlete and the distressed classmate."""
from functools import lru_cache

import numpy as np


ANGLES=np.array([0.,.19,.39,.58,.79,.97,1.12,1.27,1.46,1.65,1.91,2.22,2.58,np.pi])
ATHLETE=np.array([.076,.075,.069,.060,.045,.032,.019,.004,.006,.012,-.009,-.033,-.049,-.054])
CLASSMATE=np.array([.077,.073,.063,.045,.021,-.001,-.017,-.023,-.020,-.010,-.020,-.039,-.052,-.057])


def clamp(x):
    return np.clip(x,0.,1.)


def ease(x):
    x=clamp(x)
    return x*x*(3.-2.*x)


def unit(v):
    return v/max(np.linalg.norm(v),1e-10)


def spherical(a,p):
    return np.array([np.sin(a)*np.sin(p),np.cos(p),-np.cos(a)*np.sin(p)])


def against_skin(s,point,normal,gap):
    if s.skin_tree is None:
        return point
    from mathutils import Vector
    direction=unit(point-s.origin)
    hit,face_normal,_,_=s.skin_tree.ray_cast(Vector(s.origin+direction*.27),Vector(-direction),.26)
    if hit is None or np.linalg.norm(np.asarray(hit)-point)>.025:
        return point
    n=unit(np.asarray(face_normal))
    if np.dot(n,normal)<0:n=-n
    return np.asarray(hit)+n*gap


def hairline(person,a):
    a=(a+np.pi)%(2*np.pi)-np.pi
    table=ATHLETE if person=='qiao' else CLASSMATE
    j=max(0,min(np.searchsorted(ANGLES,abs(a))-1,len(ANGLES)-2))
    # Cubic Hermite interpolation keeps a continuous slope across forehead and temple.
    h=ANGLES[j+1]-ANGLES[j]; t=(abs(a)-ANGLES[j])/h
    left=(table[j+1]-table[max(j-1,0)])/(ANGLES[j+1]-ANGLES[max(j-1,0)]) if j else 0.
    k=min(j+2,len(ANGLES)-1)
    right=(table[k]-table[j])/(ANGLES[k]-ANGLES[j]) if j+1<len(ANGLES)-1 else 0.
    y=(2*t**3-3*t*t+1)*table[j]+(t**3-2*t*t+t)*h*left
    y+=(-2*t**3+3*t*t)*table[j+1]+(t**3-t*t)*h*right
    front=max(0.,np.cos(a))
    rough=.0009 if person=='qiao' else .0019
    return y+front*(.0015*np.sin(2.3*a)+rough*np.sin(12.4*a-.4)+.00045*np.sin(28.7*a))


def polar(s,side,a,t,lift=0.,gap=1.):
    """Two banks of hair leave a physical, front-widening channel over real skin."""
    a=max(0.,min(np.pi,a))
    theta=side*a
    phi=.006+t*(s.end_phi(theta)-.006)
    d=spherical(theta,phi)
    front=np.exp(-(a/.56)**2)
    forward=ease((phi-.15)/.56)
    if s.person=='qiao':
        width=(.0017+.00020*np.sin(phi*14.1+.3))*ease((phi-.28)/.62)
        # A short off-centre, meandering part, with retraced hairs partly bridging the crown.
        middle=-.0004+.00125*np.sin(4.9*phi+.1)-.00071*np.sin(10.8*phi-.4)
    else:
        width=(.00110+.00015*np.sin(phi*18.8))*ease((phi-.49)/.49)
        middle=-.0011+.0017*np.sin(phi*6.6)-.00125*np.cos(phi*11.)
    d[0]+=front*(middle+side*gap*width)/s.axes[0]
    d=unit(d)
    p,n=s.sample(d,lift)
    # At the edge of the part the stems lie on skin, before they lift into the two banks.
    if front>.002:
        lateral=s.axes[0]*abs(np.sin(a)*np.sin(phi))
        volume=(.0038 if s.person=='qiao' else .0055)*forward*np.exp(-(lateral/.010)**2)*front
        p-=volume*n
        weight=np.exp(-(lateral/.0075)**2)*forward*front
        if weight>.02:
            attached=against_skin(s,p,n,.0014+lift)
            p=(1-weight)*p+weight*attached
    if s.person=='qiao' and 1.70<a<2.68 and t>.70:
        neighbor=against_skin(s,p,n,.0019)
        outside=np.dot(neighbor-p,n)
        if 0.<outside<.009:
            p+=n*outside*ease((t-.70)/.16)
    return p,n


def cap(h):
    s=h.scalp
    for side in (-1,1):
        xyz=[]; uv=[]; ns=[]
        for ring in np.linspace(.002,1.,34):
            row=[]; coords=[]; normals=[]
            for a in np.linspace(0.,np.pi,77):
                # Front and temple undercoat finish above the source hairline. A translucent
                # root surface continues over the remaining 1.3–1.8 cm on the athlete.
                inside=.889+.111*ease((a-1.47)/.78) if s.person=='qiao' else 1.
                t=ring*inside
                p,n=polar(s,side,a,t)
                row.append(p); normals.append(n)
                coords.append((.003+.414*a/np.pi,.003+.985*t))
            xyz.append(row);uv.append(coords);ns.append(normals)
        h.sheets(xyz,uv,np.asarray(ns)[:-1,:-1])
    h.weld_foundation()


def swept(h):
    s,rng=h.scalp,h.rng
    rough=s.person=='class_girl'
    for side in (-1,1):
        for i in range(105 if rough else 94):
            q=(i+rng.uniform(.20,.80))/(105 if rough else 94)
            # Root along the sagittal line from anterior scalp to the crown, then behind it.
            start_signed=1.00-1.97*q
            if start_signed>0:
                start=min(.81,start_signed/s.end_phi(0.))
                p0,n0=polar(s,side,0.,start,.00038)
            else:
                p0,n0=s.sample(spherical(side*np.pi,-start_signed),.001)
            ds=unit((p0-s.origin)/s.axes)
            knots=[(p0,n0)]
            # The guide initially leaves the part tangent to skin, then sweeps to the nape.
            for j,(delta,y,z) in enumerate(((.19,.12,.09),(.46,.15,.30),(.70,.18,.60),(.60,.11,.86),(.32,.12,.97),(.06,.18,1.))):
                f=(j+1)/6
                if j<3:
                    d=unit(ds*(1-f)+np.array([side*delta,y+.24*q,z])*f)
                else:
                    d=unit(np.array([side*delta,y+.31*q*(1-f),z]))
                p,n=s.sample(d, (.0008+.0021*q)*np.sin(np.pi*f)+.00025)
                if rough:p+=n*(.0015+.0022*np.sin(6*q+f*2))*np.sin(np.pi*f)
                knots.append((p,n))
            ps,norms=zip(*knots)
            thin=i%3==2
            w=rng.uniform(.00035,.00077) if thin else rng.uniform(.0017,.0044 if rough else .0031)
            h.ribbon(ps,norms,w,int(rng.integers(12)),thin=thin,camber=.17 if rough else .085)


def cushion(h):
    """Wet, supported panels drape in front of, and partly across, the ear."""
    s,rng=h.scalp,h.rng
    for side in (-1,1):
        banks=((.55,.73,.043,.0032),(.76,.96,.055,.0066),(1.03,1.22,.066,.012),
               (1.25,1.44,.049,.010),(1.43,1.58,.037,.007))
        for root_angle,end_angle,length,base_width in banks:
            for j in range(3 if root_angle<.72 else 5):
                seed=rng.uniform(-1.,1.)
                a0=root_angle+rng.uniform(-.042,.042)
                a1=end_angle+rng.uniform(-.075,.075)
                top=s.end_phi(side*a0)-rng.uniform(.31,.48)
                bottom=s.end_phi(side*a0)+.11+length/.145+rng.uniform(-.085,.09)
                ps=[];ns=[]
                for t in np.linspace(0.,1.,9):
                    a=(1-t)*a0+t*a1+(.07+.035*seed)*np.sin(np.pi*t)-.05*np.sin(2*np.pi*t)
                    phi=top+(bottom-top)*t
                    # Below the frontotemporal bulge these clumps fall with gravity.
                    hold=min(phi,1.72)
                    p,n=s.sample(spherical(side*a,hold),.001+.005*np.sin(np.pi*t))
                    if phi>hold:
                        fall=(phi-hold)*.100
                        p[1]-=fall
                        p[0]-=side*(.0025+fall*.08)*ease((phi-hold)/.65)
                        p[2]-=.0036*np.sin((phi-hold)*3)
                    ps.append(p);ns.append(n)
                width=base_width if j==0 else base_width*rng.uniform(.16,.56)
                h.ribbon(ps,ns,width,int(rng.integers(12)),camber=.18)
        for j in range(19):
            a0=rng.uniform(.15,2.75)
            top=rng.uniform(.18,.80)
            sweep=rng.uniform(-.17,.35)
            lift=rng.uniform(.0035,.008)
            ps=[];ns=[]
            for t in np.linspace(0.,1.,7):
                p,n=s.sample(spherical(side*(a0+sweep*t),top+.28*t),
                             .0006+lift*np.sin(np.pi*t))
                ps.append(p);ns.append(n)
            h.ribbon(ps,ns,rng.uniform(.00040,.00090),int(rng.integers(12)),thin=True,camber=.17)

    # Dark roots under the welded rear seam prevent tiny subpixel gaps from becoming a
    # bright fork when the seated mesh is lit from above. The anterior part still shows skin.
    ps=[];ns=[]
    for t in np.linspace(.06,.78,15):
        p,n=polar(s,1,0.,t,.0006,gap=0.)
        ps.append(against_skin(s,p,n,.00095));ns.append(n)
    h.ribbon(ps,ns,.00385,0,part=True,camber=.04)


def wet_forehead(h):
    s,rng=h.scalp,h.rng
    for side in (-1,1):
        # The two wet banks are intentionally unequal. Individual strands break off
        # toward the outer eye while the supported mass stays against the temple.
        groups=((.26,.64,1.53,3),(.43,.74,1.75,4),(.62,1.02,1.91,3)) if side<0 else (
                (.34,.71,1.40,2),(.48,.83,1.65,3),(.67,1.06,1.82,4))
        for bank,(a0,a1,phi1,count) in enumerate(groups):
            for j in range(count):
                offset=rng.uniform(-.074,.065)
                phase=rng.uniform(-.38,.45)
                top=.55+.056*bank+rng.uniform(-.035,.04)
                low=phi1+rng.uniform(-.09,.065)
                ps=[];ns=[]
                for t in np.linspace(0.,1.,8):
                    a=a0+(a1-a0)*ease(t)+offset*t+.065*np.sin(1.7*np.pi*t+phase)*np.sin(np.pi*t)
                    phi=top+(low-top)*t
                    p,n=s.sample(spherical(side*a,phi),.0009+.0025*np.sin(np.pi*t))
                    if t>.26:
                        wet=ease((t-.26)/.32)
                        p=(1-wet)*p+wet*against_skin(s,p,n,.00165+.00055*np.sin(np.pi*t))
                    ps.append(p);ns.append(n)
                w=rng.uniform(.00185,.0029) if j==0 else rng.uniform(.00068,.00142)
                translucent_lock(h,ps,ns,w,j%3,'wet')


def root_band(h):
    s=h.scalp
    for side in (-1,1):
        ps=[];uv=[];ns=[]
        for r in np.linspace(0.,1.,10):
            row=[];us=[];norms=[]
            for a in np.linspace(0.,2.42,82):
                interior=.889+.111*ease((a-1.47)/.78)
                overlap=.060*(1-ease((a-1.75)/.65))
                outer=1.016
                t=(1-r)*(interior-overlap)+r*outer
                p,n=polar(s,side,a,t,.00047)
                weight=ease((r-.22)/.63)
                if weight>.005:
                    p=(1-weight)*p+weight*against_skin(s,p,n,.00078)
                row.append(p);norms.append(n);us.append((.006+.472*a/2.42,.006+.988*r))
            ps.append(row);uv.append(us);ns.append(norms)
        h.sheets(ps,uv,np.asarray(ns)[:-1,:-1])
        # Each dark bank fades towards the narrow exposed strip of real scalp.
        ps=[];uv=[];ns=[]
        for r in np.linspace(0.,1.,5):
            row=[];us=[];norms=[]
            for t in np.linspace(.14,.92,47):
                edge=1.85-r*1.51
                p,n=polar(s,side,0.,t,.00075,gap=edge)
                weight=ease((r-.18)/.71)
                p=(1-weight)*p+weight*against_skin(s,p,n,.0011)
                row.append(p);norms.append(n);us.append((.505+.146*t,.008+.985*r))
            ps.append(row);uv.append(us);ns.append(norms)
        h.sheets(ps,uv,np.asarray(ns)[:-1,:-1])


def translucent_lock(h,ctrl,normals,width,tile,opacity_style):
    # Keep the Bézier source editable, and preserve the game strip's continuous soft coverage.
    first=len(h.uv)
    h.ribbon(ctrl,normals,width,0,thin=False,camber=.105,steps=3)
    u0=.665+.111*tile
    for i in range(first,len(h.uv)):
        coord=h.uv[i]
        side=(i-first)%3
        h.uv[i]=(u0+(.006,.055,.104)[side],coord[1])
    if opacity_style=='baby':
        # A shorter, denser central section readable after texture minification.
        for i in range(first,len(h.uv)):
            u,v=h.uv[i]
            h.uv[i]=(u,.22+v*.63)


def fine_roots(h):
    s,rng=h.scalp,h.rng
    for side in (-1,1):
        # Shorter growth pressed to the forehead, emerging from skin and sweeping rearward.
        for i in range(32):
            a0=.11+1.39*(i+rng.uniform(.1,.9))/32
            sweep=rng.uniform(.036,.094)*(1.+.28*a0)
            depth=rng.uniform(.045,.105)
            ps=[];ns=[]
            for t in np.linspace(0.,1.,6):
                a=a0+sweep*t
                p,n=polar(s,side,a,.994-depth*t-.028*np.sin(np.pi*t),.00038+.0007*np.sin(np.pi*t))
                attach=.84*(1-ease(t))
                p=(1-attach)*p+attach*against_skin(s,p,n,.00095)
                ps.append(p);ns.append(n)
            translucent_lock(h,ps,ns,rng.uniform(.00062,.00102),2,'baby')
        for j in range(21):
            t0=.30+.64*(j+rng.uniform(.05,.95))/21
            ps=[];ns=[]
            for u in np.linspace(0.,1.,5):
                t=t0-.042*u-.013*np.sin(np.pi*u)
                p,n=polar(s,side,.018*u,t,.00085,gap=.42+1.4*u)
                ps.append(p);ns.append(n)
            translucent_lock(h,ps,ns,rng.uniform(.00026,.00057),2,'baby')
        # This continuous broad lock carries several soft fibres within its alpha map.
        # A few shorter hairs converge on it rather than dangling in parallel.
        a0=.93 if side<0 else 1.035
        for j in range(5 if side<0 else 4):
            main=j==0
            phi0=s.end_phi(side*a0)-(.23 if main else rng.uniform(.13,.26))
            phi1=(1.97 if side<0 else 1.83) if main else rng.uniform(1.57,1.82)
            seed=rng.uniform(-.7,.7)
            ps=[];ns=[]
            for t in np.linspace(0.,1.,9):
                bend=.20*np.sin(np.pi*t)-.17*t+.043*np.sin(2.2*np.pi*t)
                deviation=(.052*seed*(1-t)+.045*seed*np.sin(1.6*np.pi*t)) if not main else 0.
                phi=phi0+(phi1-phi0)*t
                p,n=s.sample(spherical(side*(a0+bend+deviation),phi),.0015+.0036*np.sin(np.pi*t))
                if t>.34:
                    w=ease((t-.34)/.66)*.60
                    p=(1-w)*p+w*against_skin(s,p,n,.0018)
                ps.append(p);ns.append(n)
            width=.00305 if main else rng.uniform(.00054,.00110)
            translucent_lock(h,ps,ns,width,j%3,'wisp')


def painted_scalp(a,t,distressed=False):
    # In scalp coordinates x is lateral and z points backwards. Isolines of this
    # scalar fan away from the part and turn behind the ear with the comb stroke.
    heights=np.interp(np.clip(a,0,np.pi),ANGLES,CLASSMATE if distressed else ATHLETE)
    phi=t*np.arccos(np.clip(heights/.114,-.96,.96))
    x=np.sin(a)*np.sin(phi)
    z=-np.cos(a)*np.sin(phi)
    k=.64 if distressed else .49
    flow=z-k*x-.18*x*x+.023*np.sin(3*z+4*x)*x
    flow+=.0050*np.sin(12*x+3*z)+.0027*np.cos(22*x-3*z)
    flow+=(.062 if distressed else .033)*np.sin(4.2*z+3.3*x)*x+.012*np.sin(x*8.4-z*6.2)*x
    large=np.sin(2*np.pi*(flow*13+.29*np.sin(x*11+flow*7)+.18*np.sin(z*6-x*2)))
    mid=np.cos(2*np.pi*(flow*39+.22*np.sin(x*7+flow*16)))
    fiber=np.sin(2*np.pi*(flow*117+.19*x+.2*np.cos(flow*31+x*4)))
    fine=np.cos(2*np.pi*(flow*216-.43*x))
    tone=3.9*large+4.0*mid+6.3*fiber+2.8*fine
    # Hairs gather into a diffuse local reflection near the frontal ridge.
    lobe=np.exp(-((x-.30)/.45)**2-((z+.48)/.44)**2)*(.54+.46*large)
    base=np.array([25,23,23]) if distressed else np.array([31,28,27])
    rgb=base+(tone+5.8*lobe)[:,:,None]
    # Both the normal relief and anisotropy orientation turn with the actual strand field.
    da=(np.sin(a)-k*np.cos(a)-.36*x*np.cos(a))
    dp=(-np.cos(a)-k*np.sin(a)-.36*x*np.sin(a))*np.cos(phi)
    norm=np.maximum(np.hypot(da,dp),.001)
    da/=norm;dp/=norm
    rise=.068*np.cos(2*np.pi*flow*117)+.045*np.sin(2*np.pi*flow*39)+.040*large
    return rgb,da*rise,dp*rise,-dp,da


def normal_image(nx,ny):
    from PIL import Image
    nz=np.sqrt(np.maximum(0.,1.-nx*nx-ny*ny))
    return Image.fromarray(np.rint((np.stack((nx,ny,nz),axis=-1)*.5+.5)*255).astype('uint8'))


def direction_image(x,y):
    from PIL import Image
    return Image.fromarray(np.rint(np.stack((x*.5+.5,y*.5+.5,np.full_like(x,.86)),axis=-1)*255).clip(0,255).astype('uint8'))


@lru_cache(maxsize=2)
def direction_map(person):
    y,x=np.mgrid[0:384,0:1024]
    u,v=(x+.5)/1024,(y+.5)/384
    _,_,_,dx,dy=painted_scalp(np.clip(u/.42,0.,1.)*np.pi,v,person=='class_girl')
    return direction_image(np.where(u<.42,dx,0.),np.where(u<.42,dy,1.))


@lru_cache(maxsize=1)
def root_maps():
    from PIL import Image
    y,x=np.mgrid[0:384,0:768]
    u=(x+.5)/768;v=(y+.5)/384
    a=np.clip((u-.006)/.472,0.,1.)*2.42
    interior=.889+.111*ease((a-1.47)/.78)
    overlap=.060*(1.-ease((a-1.75)/.65))
    t=(1-v)*(interior-overlap)+v*1.016
    color,nx,ny,dx,dy=painted_scalp(a,t)
    wiggle=np.sin(7*v+83*u)*.0027+np.sin(13*v-29*u)*.002
    f=u+.068*v+wiggle
    fiber=.52*np.sin(2*np.pi*f*317)+.28*np.sin(2*np.pi*f*691)+.20*np.sin(2*np.pi*f*96)
    clusters=.5+.5*np.cos(2*np.pi*(81*f-.55*v)+.64*np.sin(43*u+v*4.5))
    mid=.5+.5*np.cos(2*np.pi*(159*f+.27*v))
    # Keep the two material models identical at the overlap. A broad alpha gradient
    # remains smooth after minification; resolved strokes on top give it direction.
    density=1.-ease((v-.33-.035*fiber-.13*(clusters-.5))/.62)
    density*=1.-(.25*(1-clusters)+.15*(1-mid))*ease((v-.41)/.50)
    part=(u>=.495)&(u<.66)
    density[part]=(1.-ease((v-.08-.16*fiber)/.90))[part]
    stroke=u>=.66
    tile=clamp((u-.665)/.111/3)*3
    q=(tile%1-.50)*2
    strands=(.55+.40*np.cos(np.pi*q)**2)*np.exp(-q*q*2.3)
    strands*=.67+.25*np.cos(q*11+v*2)+.08*np.cos(q*28-v)
    density[stroke]=np.clip(strands*np.sin(np.pi*clamp(v))**.55*.86,0.,1.)[stroke]
    color[stroke]=np.array([34,28,28])+(3.*fiber[stroke])[:,None]
    nx[stroke]*=.15;ny[stroke]*=.15;dx[stroke]=0.;dy[stroke]=1.
    diffuse=Image.fromarray(np.dstack((np.clip(color,5,255),np.rint(density*255))).astype('uint8'))
    return diffuse,normal_image(nx,ny),direction_image(dx,dy)


@lru_cache(maxsize=1)
def wet_maps():
    from PIL import Image
    albedo,normal,direction=root_maps()
    pixels=np.array(albedo)
    # Only three forked strand profiles are used on the distressed girl's damp forehead.
    # A tighter dark core is visible at desk distance while the edges transmit skin colour.
    cut=int(pixels.shape[1]*.66)
    pixels[:,:cut]=0
    band=pixels[:,cut:].astype(float)
    band[:,:,:3]*=.79
    band[:,:,3]=255.*np.minimum(1.,1.04*(band[:,:,3]/255.)**.77)
    pixels[:,cut:]=band.astype('uint8')
    relief=np.array(normal);relief[:,:cut]=[128,128,255]
    axes=np.array(direction);axes[:,:cut]=[128,255,218]
    size=(512,256)
    return tuple(Image.fromarray(data).resize(size,Image.Resampling.LANCZOS)
                 for data in (pixels,relief,axes))
