"""Moving/open states of the objects in the V02–V06 hand studies, in metres."""
from math import cos, sin, tau
import numpy as np
from reference_props import Object, save, OUT

def umbrella():
    model = Object(4)
    model.rod('K06',(0,-.026,0),(0,.528,0),.0035,n=12)
    for y,r in [(.09,.0046),(.27,.0042),(.377,.009)]:
        model.rod('K06',(0,y,0),(0,y+.01,0),r,n=12)
    hook = [(0,.051,0),(0,-.076,0)]
    # A continuous J-shaped rubber grip, with a rounded return.
    for k in range(1,15):
        a=k*np.pi/14
        hook.append((.0265*(1-cos(a)),-.076-.027*sin(a),0))
    hook.append((.053,-.058,0))
    model.path('N04',hook,.0081,n=12)
    for k in range(9):
        y=-.055+k*.006
        model.rod('N04',(0,y,0),(0,y+.0014,0),.0084,tint='bec1c2')
    # The cut and seam of each gore bow independently between spring ribs.
    for j in range(8):
        start=tau*j/8
        rows=[]
        for frac,height in [(.012,.515),(.34,.503),(.69,.460),(1,.373)]:
            row=[]
            for i in range(7):
                t=i/6
                a=start+tau/8*t
                rad=.43*frac*(1-.052*sin(np.pi*t)**2)
                y=height+.012*sin(np.pi*t)*frac**.6
                row.append((rad*cos(a),y,rad*sin(a)))
            rows.append(row)
        for upper,lower in zip(rows,rows[1:]):
            for i in range(6):
                face=[upper[i],upper[i+1],lower[i+1],lower[i]]
                model.part('K09').face(face,'aebcba')
                model.part('K09').face(face[::-1],'889798')
        model.path('K06',[p[0] for p in rows],.0015,tint='777e7b',n=5)
        model.path('K06',[(0,.326,0),rows[2][0]],.0013,tint='767973',n=5)
    return model

def folded_map():
    m=Object(3)
    def height(x):
        return .006*abs((((x+.166)/.083)%2)-1)
    def print_poly(points,tint,level=.00032):
        # Clip each printed shape to the four actual creases, or the ink will
        # bridge the crease instead of following the two adjoining faces.
        for col in range(4):
            lo=-.166+.083*col; hi=lo+.083
            poly=list(points)
            for boundary,sign in ((lo,1),(hi,-1)):
                clipped=[]
                for a,b in zip(poly,poly[1:]+poly[:1]):
                    ain=(a[0]-boundary)*sign>=-1e-8
                    bin=(b[0]-boundary)*sign>=-1e-8
                    if ain: clipped.append(a)
                    if ain!=bin:
                        t=(boundary-a[0])/(b[0]-a[0])
                        clipped.append((boundary,a[1]+(b[1]-a[1])*t))
                poly=clipped
                if len(poly)<3: break
            if len(poly)<3:continue
            area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(poly,poly[1:]+poly[:1]))
            if abs(area)<1e-9:continue
            if area>0:poly=poly[::-1]
            m.part('J08').face([(x,height(x)+level,z) for x,z in poly],tint)
    def rect(x,z,w,d,c,layer=.0005):
        print_poly([(x,z),(x,z+d),(x+w,z+d),(x+w,z)],c,layer)
    rect(-.166,-.116,.332,.232,'d3d0bb',0.)
    for col in range(4):
        rect(-.162+col*.083,-.112,.077,.225,'d9d8c4',.00012)
    rect(-.148,-.09,.070,.034,'9fb5bb')
    rect(-.157,-.035,.064,.075,'a3b59f')
    rect(-.148,.070,.112,.030,'93aeba')
    rect(-.062,-.081,.134,.029,'c79e95')
    rect(.032,-.079,.031,.058,'c79e95')
    rect(-.059,-.022,.059,.039,'c5a29b')
    rect(-.048,.022,.028,.032,'c09b94')
    rect(-.080,.038,.018,.034,'b9b29f')
    rect(.081,-.083,.052,.027,'b99d94')
    rect(.103,-.046,.041,.022,'9aad9b')
    # Athletics oval and its infield as on the approved opened sheet.
    def track(rx,rz,z,c,level):
        pts=[]
        for side in (-1,1):
            mid=.073+side*.033
            for k in range(15):
                angle=(.25+(0 if side<0 else .5)+k/28)*tau
                pts.append((mid+rx*cos(angle),z+rz*sin(angle)))
        print_poly(pts,c,level)
    track(.027,.030,.045,'be938c',.00057)
    track(.023,.024,.045,'a4b49b',.00071)
    for z in (-.075,-.042,.024,.066):
        rect(-.163,z,.322,.0012,'a4a59c',.00083)
    for x in (-.087,-.067,.012,.089,.147):
        rect(x,-.104,.0011,.202,'a6aa9e',.00085)
    for i in range(11):
        rect(-.150+i*.0032,-.102,.0015,.0034,'797c72',.00088)
    for i in range(4):
        rect(.110,-.100+i*.0035,.036-i*.004,.00067,'86877c',.00088)
    return m


def chalk_box():
    m=Object(8)
    m.round_box('C05',0,0,0,.096,.034,.062,.004,'b3ada2')
    m.round_box('F08',0,.034,0,.098,.006,.064,.004,'c9bfb1')
    m.box('J01',(0,.0404,.001),(.045,.0006,.023),'b0ad9c')
    for i in range(4):
        m.box('P05',(-.010+i*.007,.0408,0),(.003,.0003,.007),'8c9582')
    return m

def medicine():
    bottle=Object(12)
    for ya,yb,ra,rb in [(0,.004,.017,.020),(.004,.048,.020,.020),(.048,.055,.020,.014),(.055,.068,.014,.013)]:
        bottle.rod('J07',(0,ya,0),(0,yb,0),ra,rb,tint='d4c9ac',n=28)
    bottle.rod('J01',(0,.006,0),(0,.038,0),.0203,tint='b6bba2',n=28)
    for i in range(3):
        bottle.box('P05',(0,.013+.005*i,.0201),(.018-i*.003,.001,.0007),'86927c')
    cap=Object(18)
    cap.rod('J07',(0,-.005,0),(0,.005,0),.016,tint='b9b9a2',n=32)
    for i in range(24):
        a=tau*i/24
        x,z=cos(a)*.016,sin(a)*.016
        cap.rod('J07',(x,-.004,z),(x,.004,z),.0005,tint='e0dfd4',n=4)
    pill=Object(16)
    for a,b,r,s in [(-.003,-.0018,.0028,.0058),(-.0018,.0018,.0058,.0058),(.0018,.003,.0058,.0028)]:
        pill.rod('J01',(0,a,0),(0,b,0),r,s,n=24)
    return {'medicine_bottle':bottle,'bottle_cap':cap,'loose_pill':pill}

def open_pack(removed=False):
    """Open, worn charcoal canvas zip pouch with a stitched mesh pocket."""
    m=Object(10)
    def rim(rx,rz,y,noise=.001):
        points=[]
        for i in range(48):
            a=tau*i/48; cx,cz=cos(a),sin(a)
            x=rx*np.sign(cx)*abs(cx)**.51
            z=rz*np.sign(cz)*abs(cz)**.50
            points.append((x,y+noise*sin(3*a)+noise*.8*cos(5*a),z))
        return points
    rings=[rim(.085,.056,.002),rim(.101,.066,.007),rim(.105,.068,.025,.002),
           rim(.102,.066,.047,.0017),rim(.098,.062,.052),rim(.093,.058,.047),
           rim(.087,.053,.013)]
    for k,(outer,inner) in enumerate(zip(rings,rings[1:])):
        for i in range(48):
            j=(i+1)%48
            face=[outer[i],outer[j],inner[j],inner[i]]
            m.part('I08').face(face,'33373b' if k in (0,1,2) else '292d31')
            m.part('I08').face(face[::-1],'313437')
    m.part('I08').face(rings[-1][::-1],'323537')
    for y,rad,tint in [(.008,.0014,'575b5c'),(.045,.0012,'606263'),(.049,.0016,'3e4348')]:
        line=rim(.102 if y>.01 else .10,.066,y,.0016)
        m.path('I08',line+[line[0]],rad,tint,n=5)
    # Fabric hinge at the back. Front surface bows over an interior mesh pocket.
    def lid(u,v):
        x=u*.100*(1-.048*v*v)
        y=.047+v*.090-.005*u*u
        z=-.060-v*.041+.006*u*u+.003*sin(np.pi*v)
        return np.array((x,y,z))
    for row in range(5):
        for col in range(12):
            u,v=-1+2*col/12,row/5
            pts=[lid(u,v),lid(u+2/12,v),lid(u+2/12,v+.2),lid(u,v+.2)]
            m.part('I08').face(pts,'414649');m.part('I08').face(pts[::-1],'373b3e')
    for v in (0.,.98):
        pts=[lid(u,v) for u in np.linspace(-1,1,21)]
        m.path('K09',pts,.0023,'888b8c',n=6)
    for side in (-1,1):
        m.path('K09',[lid(side,v) for v in np.linspace(0,1,9)],.002,'7d8182',n=5)
    # The elastic pocket and crossed woven mesh are actual narrow strips.
    for j in range(5):
        v=.10+j*.10
        for k in range(18):
            u=-.91+k*.1
            for d in (-1,1):
                p0=lid(u,v)+[0,0,.0013]
                p1=lid(u+.05,v+d*.049)+[0,0,.0013]
                m.rod('I08',p0,p1,.00048,tint='22272b',n=4)
    m.path('I08',[lid(u,.57)+[0,0,.0014] for u in np.linspace(-.92,.92,13)],.0028,'22262a')
    # A separate zipper carriage at the right and the pull loop between two fingers.
    pull=lid(.83,.97)+[0,0,.002]
    m.box('K06',pull,(.010,.005,.005),'8a8b88')
    m.path('K06',[pull,pull+[.007,.001,.004],pull+[.013,-.003,.005],pull+[.012,-.006,.003],pull+[.005,-.003,0]],.0009,'a5aaa7',n=5)
    # Sterile packs with individually sealed edges and a plaster visible inside.
    for x,angle in [(-.032,-.13),(.008,.12)]:
        c,s=cos(angle),sin(angle)
        def packet(u,y,v): return (x+u*c-v*s,y,.004+u*s+v*c)
        for margin,y,shade in [(.002,.037,'c5c8be'),(0,.039,'eeeee0')]:
            pts=[packet(u,y,v) for u,v in [(-.035-margin,-.045),(-.035-margin,.046),(.035+margin,.046),(.035+margin,-.045)]]
            m.part('J07').face(pts,shade)
        for k in range(6):
            z=-.041+k*.015
            m.part('J01').face([packet(u,.0395,v) for u,v in [(-.034,z),(-.034,z+.003),(-.030,z+.003),(-.030,z)]],'bcc0b5')
        if x<0:
            m.part('J01').face([packet(u,.040,v) for u,v in [(-.024,-.007),(-.024,.006),(.024,.006),(.024,-.007)]],'bd9474')
    if not removed:
        m.rod('J01',(.072,.034,-.008),(.072,.034,.032),.016,.015,tint='e5e1d2',n=24)
        for z in (-.005,.003,.011,.019,.027):
            m.rod('I08',(.072,.034,z),(.072,.034,z+.0009),.0162,tint='c7c4b7',n=22)
    return m


def torn_wrapper():
    m=Object(9)
    m.round_box('J03',-.019,0,0,.094,.018,.045,.005,'977e57')
    for side in (-1,1):
        m.part('K06').face([(.026,.005,side*.022),(.032,.031,side*.022),(.043,.013,side*.016),(.040,.006,side*.009)],'aba797')
    m.round_box('J03',.044,.004,0,.054,.012,.030,.005,'826b46')
    for i in range(9):
        x=.022+i*.0052
        m.box('J03',(x,.017,((i*7)%5-2)*.004),(.0025,.0014,.005),'b29c6e')
    return m

def dressing():
    m=Object(12)
    m.rod('J01',(0,-.018,0),(0,.018,0),.0145,tint='dedacb',n=24)
    for i in range(9):
        y=-.014+i*.0034
        m.rod('I08',(0,y,0),(0,y+.00043,0),.0146,tint='c1bdab',n=20)
    return m

def foil():
    m=Object(13)
    verts=[(-.014,0,-.010),(.019,.004,-.013),(.023,.012,-.002),(.028,.007,.012),(-.012,0,.010)]
    m.part('K06').face(verts,'d1ccb6')
    m.part('K06').face(verts[::-1],'cac6b9')
    return m

def wristwatch():
    m=Object(14)
    front=.028
    for j in range(24):
        t0=tau*j/24; t1=tau*(j+1)/24
        pts=[(.032*cos(t0),y,.022*sin(t0)) for y in [-.03,-.014]]
        pts += [(.032*cos(t1),y,.022*sin(t1)) for y in [-.014,-.03]]
        m.part('N04').face(pts,'898e87')
        m.part('N04').face(pts[::-1],'898e87')
    m.rod('K01',(0,-.021,.021),(0,-.021,front),.018,n=30)
    m.rod('K04',(0,-.021,front),(0,-.021,front+.001),.015,n=30)
    for i in range(12):
        v=np.array([cos(tau*i/12),sin(tau*i/12),0])
        pt=np.array([0,-.021,front+.0012])
        m.rod('J01',pt+v*.011,pt+v*.013,.0006,n=4)
    for p in [(.005,-.014,front+.0016),(-.008,-.023,front+.0016)]:
        m.rod('J01',(0,-.021,front+.0016),p,.0006,n=4)
    return m

if __name__=='__main__':
    models={'open_umbrella':umbrella(),'open_map':folded_map(),'chalk_box':chalk_box(),
            'open_medkit':open_pack(),'used_medkit':open_pack(True),'dressing':dressing(),'foil_tab':foil(),'open_snack':torn_wrapper(),'strap_watch':wristwatch(),**medicine()}
    save(OUT.parent/'hands'/'gesture_objects.glb',models)
