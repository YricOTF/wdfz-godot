"""Furniture in the existing game's seat, tabletop and bunk coordinate frames."""
from math import cos, hypot, pi, sin

from campus_mesh import Part
from campus_reference_details import custodial, kitchen_curtain, shutters

STEEL, CHROME, FOOT, WOOD = '839094', 'b5bec0', '454d4c', 'c9aa7e'
BLUE, YELLOW = '56829c', 'd7af48'


def rounded_outline(x, z, w, d, radius):
    outline = []
    for cx,cz,start in [(w/2-radius,d/2-radius,0),(-w/2+radius,d/2-radius,90),
                        (-w/2+radius,-d/2+radius,180),(w/2-radius,-d/2+radius,270)]:
        for k in range(4):
            a=(start+30*k)*pi/180
            outline.append((x+cx+radius*cos(a),z+cz+radius*sin(a)))
    return outline


def plate(p, x,y,z, w,h,d, radius, top, edge):
    outline = rounded_outline(x, z, w, d, radius)
    lower=[(xx,y-h,zz) for xx,zz in outline]
    upper=[(xx,y,zz) for xx,zz in outline]
    p.face(upper[::-1],top)
    p.face(lower,edge)
    for i in range(len(upper)):
        j=(i+1)%len(upper)
        p.face([lower[i],upper[i],upper[j],lower[j]],edge)


def basin(p, x,y,z,w,d,depth):
    def ring(scale, yy):
        return [(x+xx*w*scale*.5, yy, z+zz*d*scale*.5)
                for xx,zz in [(-.84,-1),(.84,-1),(1,-.80),(1,.80),(.84,1),(-.84,1),(-1,.80),(-1,-.80)]]
    levels=[ring(1,y),ring(.91,y+.002),ring(.85,y-.009),ring(.69,y-depth)]
    for layer,(outer,inner) in enumerate(zip(levels, levels[1:])):
        for i in range(8):
            j=(i+1)%8
            if depth>.05 and layer==2 and i==0:
                # Leave a real overflow slot in the back slope, with a short
                # glazed return around a recessed, shadowed cavity.
                def wall(u,v):
                    a=tuple(outer[i][k]+u*(outer[j][k]-outer[i][k]) for k in range(3))
                    b=tuple(inner[i][k]+u*(inner[j][k]-inner[i][k]) for k in range(3))
                    return tuple(a[k]+v*(b[k]-a[k]) for k in range(3))
                for a,b in ((0,.39),(.39,.61),(.61,1)):
                    for c,d0 in ((0,.22),(.22,.33),(.33,1)):
                        if a==.39 and c==.22: continue
                        p.face([wall(a,c),wall(a,d0),wall(b,d0),wall(b,c)], 'd2d2be')
                rim=[wall(.39,.22),wall(.39,.33),wall(.61,.33),wall(.61,.22)]
                back=[(xx,yy,zz-.005) for xx,yy,zz in rim]
                for side in range(4):
                    next_side=(side+1)%4
                    p.face([rim[side],back[side],back[next_side],rim[next_side]], 'd2d2be')
                old=p.finish; p.finish=None
                p.face(back,'202624');p.finish=old
            else:
                p.face([outer[i],inner[i],inner[j],outer[j]], 'd2d2be')
    p.face(levels[-1][::-1], 'a8b1a4')
    if depth>.05:
        old=p.finish
        p.finish='G04'
        p.disk(x,y-depth+.001,z,.014,.002,'838983',sides=12)
        p.finish=old


def glass_tube(p, x,y,z,r,h):
    # Open tube with rolled borosilicate lip and a visible interior wall.
    rings=[(r*.42,0),(r,.015),(r,h-.006),(r*1.12,h-.003),
           (r*1.12,h),(r*.86,h),(r*.83,.018)]
    from math import tau
    for j,((r0,y0),(r1,y1)) in enumerate(zip(rings,rings[1:])):
        for i in range(12):
            a,b=tau*i/12,tau*(i+1)/12
            p.face([(x+rr*cos(an),y+yy,z+rr*sin(an))
                    for rr,yy,an in [(r0,y0,b),(r1,y1,b),(r1,y1,a),(r0,y0,a)]],'bacdcb',
                   [(cos(an),.16 if j in (2,3) else 0,sin(an)) for an in (b,b,a,a)])


def textile(p, x0,x1,z0,z1,y):
    from math import tau
    def folded(t,z,drop):
        return (x0+(x1-x0)*t, y+.007*cos(t*tau*4.2+z*2)-drop,z)
    for i in range(16):
        a,b=i/16,(i+1)/16
        for za,zb,da,db in ((z0,z1,0,0),(z1,z1+.012,0,.019),(z1+.012,z1+.009,.019,.076),
                             (z1+.009,z1+.013,.076,.081)):
            p.face([folded(a,za,da),folded(a,zb,db),folded(b,zb,db),folded(b,za,da)],'82929b')


def chair(tint):
    p=Part(finishes={STEEL:'F04', CHROME:'F04'})
    for x in (-.145,.145):
        for z in (-.138,.14):
            p.tube((x*1.15,.017,z*1.19),(x,.417,z),.014,.013,CHROME,8)
            p.disk(x*1.15,0,z*1.19,.021,.027,FOOT,sides=8)
        p.tube((x,.396,.115),(x*.94,.776,.198),.012,.012,STEEL,8)
    plate(p,0,.445,0,.385,.041,.37,.065,tint,tint)
    # A moulded back with a grip slot and a gentle transverse curve.
    def point(x,y):
        return (x,y,.147+.14*(y-.5)+.026*(1-(x/.19)**2))
    cols=(-.19,-.138,-.077,.077,.138,.19)
    for i,(lo,hi) in enumerate(zip(cols,cols[1:])):
        for j,(a,b) in enumerate(((.52,.70),(.70,.748),(.748,.81))):
            if i==2 and j==1: continue
            taper=.024 if i in (0,4) else 0
            face=[point(lo,a),point(hi,a),point(hi,b-(taper if i==4 else 0)),point(lo,b-(taper if i==0 else 0))]
            back=[(x,y,z+.020) for x,y,z in face]
            p.face(face[::-1],tint)
            p.face(back,tint)
            for k in range(4):
                n=(k+1)%4
                p.face([face[k],face[n],back[n],back[k]],tint)
    return p


def desk():
    p=Part(finish='F01', finishes={STEEL:'F04', CHROME:'F04', FOOT:'Q07',
                                 'bbc3bc':'F04', 'b1b9b4':'F04'})
    # One closed laminate panel. The top and underside have outward faces,
    # and the edge's UV follows the actual perimeter around the rounded corners.
    profile = ((.724,.771,.431,.030),(.729,.780,.440,.032),
               (.756,.780,.440,.032),(.761,.774,.434,.032))
    rings = [[(x,y,z) for x,z in rounded_outline(0,0,w,d,r)] for y,w,d,r in profile]
    p.face(rings[-1][::-1], 'dfcda5')
    p.face(rings[0], 'c9aa7e')
    edge = rings[1]
    distance = [0.]
    for i, (x,_,z) in enumerate(edge):
        xx, _, zz = edge[(i+1) % len(edge)]
        distance.append(distance[-1] + hypot(xx-x, zz-z))
    for low, high in zip(rings, rings[1:]):
        for i in range(len(edge)):
            j = (i+1) % len(edge)
            a, b = distance[i:i+2]
            y0, y1 = low[i][1], high[i][1]
            p.face([low[i],high[i],high[j],low[j]], 'aa8c65',
                   uv=[(a,-y0),(a,-y1),(b,-y1),(b,-y0)])
    p.finish = None
    for x in (-.31,.31):
        p.block((x,.58,0),(.032,.28,.38),STEEL)
        for z in (-.18,.18):
            p.tube((x,.025,z),(x,.735,z),.019,.021,CHROME,8)
            p.disk(x,.003,z,.024,.032,FOOT,sides=8)
    # The book shelf sits under the far half of the top, clear of seated knees.
    p.block((0,.685,-.195),(.62,.09,.025),'bbc3bc')
    p.block((0,.635,-.095),(.63,.025,.22),'b1b9b4')
    return p


def lab(chemistry):
    p=Part(finishes={STEEL:'F04', CHROME:'G04', 'c5d5cc':'F08', 'b3c6ba':'F08'})
    p.block((0,.402,-.035),(.81,.714,.59),'c5d5cc')
    p.block((0,.057,-.035),(.75,.07,.52),'52615c')
    for x in (-.20,.20):
        p.block((x,.44,.265),(.382,.71,.021),'b3c6ba')
        p.block((x+.125,.69,.285),(.035,.10,.025),STEEL)
    p.finish='F06'
    if chemistry:
        # Four pieces form one continuous phenolic worktop around a real opening.
        for x,z,w,d in [(0,-.255,.93,.24),(0,.268,.93,.214),
                        (-.4265,.013,.077,.296),(.2115,.013,.507,.296)]:
            p.block((x,.888,z),(w,.064,d),'2d3533')
    else:
        plate(p,0,.92,0,.93,.058,.75,.029,'333835','242a2a')
        plate(p,0,.862,0,.919,.007,.739,.025,'292b2b','202725')
    p.finish=None
    # Circular blue laboratory stool on the same footprint as the original.
    xx,zz=.02,.46
    p.disk(xx,.415,zz,.146,.036,'548aa6',sides=16)
    p.disk(xx,.395,zz,.137,.020,'37576a',sides=16)
    for dx,dz in ((-.085,-.076),(.085,-.076),(0,.096)):
        p.tube((xx+dx*1.25,.015,zz+dz*1.25),(xx+dx,.397,zz+dz),.012,.012,STEEL,6)
    if chemistry:
        # Enamel basin slopes down to a separate drain below the rim.
        p.finish='F07'
        basin(p,-.215,.923,.013,.345,.296,.111)
        p.finish=None
        p.tube((-.34,.92,-.16),(-.34,1.16,-.16),.014,.014,CHROME,8)
        p.tube((-.34,1.16,-.16),(-.22,1.16,-.10),.014,.014,CHROME,8)
        p.tube((-.22,1.16,-.10),(-.22,1.10,-.10),.013,.013,CHROME,8)
        p.finish='F03'
        for xx in (.066,.338):
            p.block((xx,.965,-.23),(.016,.083,.110),'a59476')
        for yy in (.927,.990):
            for zz in (-.263,-.197):
                p.block((.202,yy,zz),(.289,.011,.026),'b6a080')
        p.finish=None
        p.finish='F09'
        for x,h in ((.13,.119),(.23,.151),(.30,.106)):
            glass_tube(p,x,.936,-.23,.020,h+.062)
        p.finish=None
    else:
        p.block((-.17,.985,-.13),(.32,.13,.22),'e3dcca')
        p.block((-.17,1.007,-.011),(.19,.064,.009),'414f4d')
        for x,tint in ((-.29,'a94d3a'),(-.08,FOOT)):
            p.disk(x,1.05,-.13,.019,.026,tint,sides=8)
        p.disk(.24,.92,.05,.105,.032,STEEL)
        p.tube((.24,.952,.05),(.24,1.28,.05),.009,.009,CHROME,8)
        p.tube((.24,1.22,.05),(.13,1.22,.05),.008,.008,CHROME,8)
    return p


def extractor():
    p=Part()
    # The flared mouth is hollow. Its dark interior is visible at player eye height.
    p.block((0,2.93,-.20),(.30,.13,.30),'e8e6dd')
    elbow=(0,2.36,-.21)
    end=(.21,1.94,-.08)
    for a,b in [((0,2.90,-.20),elbow),(elbow,end)]:
        p.tube(a,b,.047,.047,'e3e1d6')
    for x,y,z in (elbow,end):
        p.tube((x-.059,y,z),(x+.059,y,z),.078,.078,'a3a6a0',12)
    p.tube(end,(.21,1.78,-.08),.065,.176,'e5e2d4',20)
    p.disk(.21,1.774,-.08,.15,.008,'7a837d',sides=20)
    shutters(p,0,2.885,-.039,.18,.11)
    return p


def bunk():
    p=Part(finishes={CHROME:'F04','98a6a3':'F04','83918e':'F04'})
    for x in (-.405,.405):
        for z in (-.667,.667):
            p.tube((x,.014,z),(x,1.845,z),.024,.024,'98a6a3',10)
            p.disk(x,1.845,z,.026,.02,'758280',sides=8)
    for y in (.30,1.33):
        for x in (-.402,.402):
            p.block((x,y,0),(.036,.084,1.37),'83918e')
        for z in (-.659,.659):
            p.block((0,y,z),(.83,.078,.037),'83918e')
        for i in range(8):
            p.block((0,y+.035,(i-3.5)*.16),(.785,.044,.155),('c6a16e','bf996b','d0ab79')[i%3])
        p.finish='G01'
        plate(p,0,y+.122,0,.772,.065,1.28,.035,'b5c3b4','8fa597')
        for xx in (-.385,.385):
            p.tube((xx,y+.112,-.60),(xx,y+.112,.60),.005,.005,'c0b8a2',6)
        p.finish='G02'
        # The hem folds over the near rail, and each fold changes the silhouette.
        textile(p,-.37,.37,.08,.605,y+.134)
        plate(p,-.008,y+.167,-.441,.55,.047,.231,.040,'e7e3ce','d4cfba')
        p.finish=None
    for x in (-.41,.41):
        for y in (1.51,1.68):
            p.tube((x,y,-.64),(x,y,.22),.015,.015,CHROME,8)
        p.tube((x,1.37,.22),(x,1.68,.22),.016,.016,CHROME,8)
    for x in (.11,.37):
        p.tube((x,.02,.69),(x,1.69,.69),.017,.017,CHROME,8)
    for y in (.24,.50,.76,1.02,1.28):
        p.tube((.11,y,.69),(.37,y,.69),.014,.014,CHROME,8)
    return p


def canteen():
    p=Part(finishes={STEEL:'F04', CHROME:'F04'})
    plate(p,0,.758,0,.86,.04,.80,.04,'e3e5d8','9cafae')
    for z in (-.52,.52):
        p.finish='G06'
        plate(p,0,.445,z,.78,.052,.257,.049,'766159','503b36')
        plate(p,0,.398,z,.773,.009,.251,.046,'715350','604342')
        p.finish=None
        for zz in (z-.123,z+.123):
            p.tube((-.333,.424,zz),(.333,.424,zz),.0038,.0038,'a09783',6)
        for x in (-.28,.28):
            p.block((x,.223,z),(.027,.403,.03),STEEL)
            p.block((x,.065,z*.72),(.032,.038,.34),STEEL)
    for x in (-.28,.28):
        for z in (-.28,.28):
            p.block((x,.367,z),(.036,.70,.036),CHROME)
    return p


def serving_bay():
    p=Part(finishes={CHROME:'G04'})
    for x in (-.455,.455):
        p.block((x,1.57,-.14),(.052,1.18,.055),CHROME)
    p.block((0,2.14,-.14),(.965,.23,.13),'a4cbd1')
    p.block((0,2.265,-.14),(.985,.025,.15),'ecede1')
    kitchen_curtain(p,-.423,2.017,-.15,.158,.632)
    p.block((0,1.02,.15),(.965,.047,.24),CHROME)
    # A stamped tray has a turned rim and three separate recessed food wells.
    p.finish='G04'
    for xx,zz,w,d in ((-.27,.13,.11,.17),(-.098,.084,.156,.078),(-.098,.178,.156,.078)):
        basin(p,xx,1.077,zz,w,d,.024)
    p.finish='G07'
    p.disk(.17,1.044,.14,.080,.012,'d5cfb1',.103,24)
    p.disk(.17,1.056,.14,.102,.008,'e3dfbf',.098,24)
    p.finish='G05'
    plate(p,.363,1.068,.14,.151,.020,.132,.014,'d8d9c9','b1b2a5')
    plate(p,.363,1.083,.14,.146,.013,.128,.014,'e5e4d7','c6c6ba')
    p.finish=None
    return p


def workstation():
    p=Part()
    # Felt dividers fitted to the back and sides of the existing computer desks.
    for x in (-.46,.46):
        p.block((x,1.06,-.03),(.032,.51,.58),'b8c4bd')
        p.block((x,1.325,-.03),(.038,.025,.59),'6c8d92')
    p.block((0,1.10,-.31),(.92,.59,.029),'c6d1cb')
    p.block((0,1.40,-.31),(.95,.024,.040),'62858a')
    # Keys sit on the real computer-desk keyboard. Each cap tapers to its
    # finger face and the home keys have separate, raised orientation marks.
    p.finish='F05'
    for row in range(4):
        z=.030+row*.030
        for column in range(13):
            if row==3 and 3<=column<=7: continue
            x=-.172+column*.0285
            wide=.134 if row==3 and column==2 else .023
            if wide>.1: x+=.055
            outline=[(-1,-1),(1,-1),(1,1),(-1,1)]
            bottom=[(x+a*wide*.5,.7761,z+b*.0100) for a,b in outline]
            top=[(x+a*(wide*.5-.0014),.782,z+b*.0082) for a,b in outline]
            p.face(top[::-1],'2e3333')
            for i in range(4):
                j=(i+1)%4
                p.face([bottom[i],top[i],top[j],bottom[j]],'24272a')
            if row==2 and column in (3,6):
                p.block((x,.7825,z+.003),(.0047,.001,.0014),'777c78')
    # Folded USB receptacles protrude ahead of the original case panel. The
    # dark inset and internal tongue sit behind the rim at each contact point.
    p.finish=None
    for x in (.219,.246):
        p.block((x,.361,.1638),(.0145,.0065,.0014),'171b1c')
        for y in (.3577,.3643):
            p.block((x,y,.1654),(.0156,.0014,.0045),'828886')
        for dx in (-.00714,.00714):
            p.block((x+dx,.361,.1654),(.0013,.006,.0045),'777e7d')
        p.block((x,.3616,.1652),(.0098,.0012,.003),'3e4b54')
    p.finish='Q07'
    for i in range(2):
        y=1.29-i*.017
        p.tube((-.30,y,-.291),(-.36,y-.09,-.282),.0045,.0045,'484946',6)
        p.tube((-.36,y-.09,-.282),(-.38,.77,-.282),.0045,.0045,'484946',6)
    return p


def furniture():
    return {'Desk':desk(), 'BlueChair':chair(BLUE), 'LanguageChair':chair(YELLOW),
            'PhysicsBench':lab(False), 'ChemistryBench':lab(True), 'Extractor':extractor(),
            'Bunk':bunk(), 'CanteenTable':canteen(), 'ServingBay':serving_bay(), 'Workstation':workstation(), 'CleaningStation':custodial()}
