"""Profiled architecture and planting attached to existing playable-campus locations."""
from math import cos, pi, sin, tau

import numpy as np

from campus_mesh import Part


def brick_return(p, x, z, direction):
    """Two bonded faces wrap a real facade pier with recessed joints."""
    line = np.asarray(direction)
    across = np.array([-line[2], 0, line[0]])
    origin = np.array([x, 0, z])
    axes = [line, np.array([0,1,0]), across]
    old = p.finish
    p.finish = 'A09'
    p.block(origin+line*.21+across*.025+(0,.76,0),(.44,1.52,.13),'70685e',axes)
    p.finish = 'A01'
    for row in range(19):
        y = row*.08+.039
        layout = ((.111,.219),(.334,.219)) if row % 2 == 0 else ((.054,.105),(.219,.214),(.387,.118))
        for u,width in layout:
            p.block(origin+line*u-across*.044+(0,y,0),(width,.072,.026),'8b5c4f',axes)
        p.block(origin+line*.003+across*.022+(0,y,0),(.025,.072,.113),'795146',axes)
    p.finish=old


def coping_tiles(p, side):
    """Overlapping curved roof caps follow the actual pitch and cast a shadow at the eave."""
    old = p.finish
    p.finish = 'C08'
    # The barrel channels run down the pitch. Each lip overlaps the course below.
    for z in np.arange(-11.92,12,.36):
        for k in range(5):
            x0,x1=.005+k*.515,min(2.65,.005+(k+1)*.515+.043)
            def point(x,a,lip):
                return (side*x,4.027-.373*x+.105*sin(a)+lip, z+.128*cos(a))
            for j in range(6):
                a,b=j*pi/6,(j+1)*pi/6
                strip=[point(x0,a,.006),point(x0,b,.006),point(x1,b,0),point(x1,a,0)]
                p.face(strip if side<0 else strip[::-1],'804835')
                lip=[point(x1,a,0),point(x1,b,0),point(x1,b,-.016),point(x1,a,-.016)]
                p.face(lip if side<0 else lip[::-1],'684637')
    p.finish=old


def leaf(p, center, direction, width, fold, tint):
    center=np.asarray(center); axis=np.asarray(direction); side=np.array([-axis[2],0,axis[0]])
    side=side/(np.linalg.norm(side) or 1)*width
    tip=center+axis
    base=center-axis*.06
    mid=center+axis*.49+np.array([0,fold,0])
    edges=[center+axis*.25+side*.66,center+axis*.59+side,center+axis*.85+side*.39]
    outline=[base,*edges,tip,*[center+(v-center)-side*2*k for v,k in
                                  zip(edges[::-1],(.39,1,.66))]]
    old = p.finish
    if old in ('E03','E04','E09'): p.finish=old+'_blade'
    # Metric UVs from the margin to the central rib; use the centre of the wet
    # leaf colour field. The alpha silhouette is already formed by these points.
    uv=[(.091,.036),(.063,.055),(.065,.097),(.075,.125),(.091,.146),
        (.107,.125),(.117,.097),(.119,.055)]
    for i,(a,b) in enumerate(zip(outline,outline[1:]+outline[:1])):
        u=[(.091,.089),uv[(i+1)%8],uv[i]]
        p.face([mid,b,a],tint,uv=u)
    p.finish=old


def planted_margins(terrace):
    rng=np.random.default_rng(8717)
    sections={}
    for n,(x,z,w,d) in enumerate(((80.1,185,4.2,26),(85,199,3.2,13),(76,280,21,3.8),(149,300,34,3.4))):
        p=Part(); top=(terrace['height'] if z>=terrace['edge_z'] else 0)+.364
        p.finish='E06'
        p.floor(x-w*.5+.16,z-d*.5+.16,x+w*.5-.16,z+d*.5-.16,top,'494235')
        # Granular soil and gravel stay within the beds, clear of all walkways.
        for _ in range(16):
            xx=x+rng.uniform(-.41,.41)*w; zz=z+rng.uniform(-.41,.41)*d
            p.finish='E07'
            for i in range(4):
                rr=rng.uniform(.015,.043)
                p.disk(xx+rng.uniform(-.08,.08),top,zz+rng.uniform(-.08,.08),rr,rr*.34,'8b887e',rr*.53,5)
            p.finish='E08'
            for i in range(2):
                a=rng.uniform(0,tau)
                leaf(p,(xx,top+.013,zz),(cos(a)*.12,rng.uniform(-.004,.007),sin(a)*.12),.035,.016,'786344')
        for i in range(max(22,round(w*d*.64))):
            xx=x+rng.uniform(-.42,.42)*w
            zz=z+rng.uniform(-.45,.45)*d if d>w else z+rng.uniform(-.38,.38)*d
            foot=np.array([xx,top,zz]); hi=foot+np.array([.08,.31+rng.uniform(.0,.16),.06])
            p.finish='E02'; p.tube(foot,hi,.013,.004,'635548',6)
            for j in range(15):
                a=j*tau*.382+i
                v=np.array([cos(a)*.235,rng.uniform(.005,.095),sin(a)*.235])
                pos=foot+(hi-foot)*(.22+.7*j/15)
                p.finish='E04' if n%2==0 else 'E03'
                leaf(p,pos,v,.059,.018,'54653c')
            if i%3==0:
                p.finish='E09'
                for k in range(6):
                    a=tau*k/6
                    leaf(p,hi,(cos(a)*.042,-.037,sin(a)*.042),.021,.006,'b7ab86')
            if i%3==1:
                p.finish='E05_blade'
                for k in range(19):
                    a=k*tau*.3819
                    anchor=foot+(hi-foot)*.78
                    v=np.array([cos(a)*.16,.035+.06*sin(a*3),sin(a)*.16])
                    p.face([anchor,anchor+np.array([.005,.002,.002]),anchor+v],'51603d')
                    p.face([anchor+v,anchor+np.array([.005,.002,.002]),anchor],'51603d')
        sections[f'Planting{n+1}']=p
    return sections


def road_joint(x, z, width, ground):
    p=Part(finish='Q08')
    for dx in np.arange(-width/2,width/2-.01,.65):
        a=max(dx,-width/2); b=min(width/2,dx+.65)
        p.floor(x+a,z-.025,x+b,z+.025,ground+.002,'4b4947')
    return p


def badminton(obj, footprint):
    p=Part(finish='D07')
    x,z,w,d=footprint(obj)
    p.floor(x,z,x+w,z+d,.102,'547658')
    p.finish='D08'
    count=3 if obj['id']=='bad3' else 2
    for i in range(count):
        lo=x+w*i/count+.32; hi=x+w*(i+1)/count-.32
        near=z+.36; far=z+d-.36; center=(lo+hi)*.5
        for zz in (near,near+.61,far-.61,far):
            p.floor(lo,zz-.022,hi,zz+.022,.108,'cbcabe')
        for xx in (lo,center-1.98,center+1.98,hi):
            p.floor(xx-.022,near,xx+.022,far,.108,'cbcabe')
        p.floor(lo,(near+far)*.5-.022,center-1.98,(near+far)*.5+.022,.108,'cbcabe')
        p.floor(center+1.98,(near+far)*.5-.022,hi,(near+far)*.5+.022,.108,'cbcabe')
    return p


def custodial():
    p=Part(finish='G08')
    p.block((0,.014,.45),(.83,.027,.67),'313533')
    for i in range(19):
        p.block((-.388+i*.043,.033,.45),(.017,.012,.62),'413e36')
    # Cotton tufts bend out from the wooden head of a working floor mop.
    p.finish='Q09'
    p.block((-.18,.074,.12),(.38,.051,.11),'6f6757')
    for i in range(24):
        x=-.36+i*.0155
        for j in (0,1):
            p.beam((x,.073,.093+j*.055),(x+.024*cos(i*2.3+j),.016,.043+j*.144),.011,.014,'89867b')
    p.finish=None
    p.tube((-.18,.091,.12),(-.11,1.27,.026),.012,.014,'9e9477',8)
    return p


def shutters(p, x,y,z,w,h):
    """Tilted slats, open air between blades and two actual control cords."""
    old=p.finish; p.finish='Q04'
    for i in range(8):
        hi=y+(i+.5)*h/8
        p.block((x,hi,z),(w,h/8*.89,.014),'a5aaa0',
                [(1,0,0),(0,.80,-.60),(0,.60,.80)])
    p.finish='Q07'
    for side in (-1,1): p.tube((x+.38*w*side,y,z),(x+.38*w*side,y+h,z),.003,.003,'474b45',5)
    p.finish=old


def kitchen_curtain(p,x,y,z,w,h):
    old=p.finish; p.finish='G03'
    for j in range(16):
        a,b=j/16,(j+1)/16
        def point(t,drop):
            return (x+w*t, y-drop+.009*cos(t*tau*3.3)*drop, z+.029*cos(t*tau*3.7+.2*drop))
        rect=[point(a,0),point(b,0),point(b,h),point(a,h)]
        p.face(rect,'72776c');p.face(rect[::-1],'72776c')
    p.finish=old


def lamp_shades(terrace):
    # Existing lamp posts and the game's switched light sources stay in place.
    # Rolled edges and a curved warm diffuser sit around each actual light panel.
    p=Part(finish='L03')
    coords=((116,35),(127,71),(114,106),(84,131),(151,142),(67,177),(150,210),
            (63,246),(84,276.4),(163,281),(73,304),(167,305),(91,341),(66,375),(151,404))
    for x,z in coords:
        y=terrace['height'] if z>=terrace['edge_z'] else 0
        for side in (-1,1):
            for k in range(5):
                a=k*pi/10; b=(k+1)*pi/10
                def point(dx,t):
                    return (x+.65+dx,y+3.96-.119*sin(t),z+side*(.075+.086*cos(t)))
                q=[point(-.215,a),point(.215,a),point(.215,b),point(-.215,b)]
                p.face(q if side>0 else q[::-1],'d6c49a')
        for dx in (-.215,.215):
            p.block((x+.65+dx,y+3.921,z),(.012,.076,.287),'8a8172')
    return p
