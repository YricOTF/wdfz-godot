"""Paint procedural complexion, socket shading and wear in anatomical (not image) space."""
import numpy as np
from PIL import Image, ImageFilter
from student_brows import brow_band, paint_follicles
from student_eyes import lid_shading, lower_lid
from student_occlusion import cavity_visibility
from student_facial_surface import lip_curve


def complexion(image, skin, uv, world, eye, role, eyes, neutral):
    # All actors share the HM08 UV topology. Rasterize just the visible facial region and
    # use distances in metres so small details stay attached to the brow, cheeks and lips.
    size = 1024
    xyz = np.zeros((size,size,3), np.float32)
    present = np.zeros((size,size),np.uint8)
    vertex_access = cavity_visibility(world,skin,eye)
    access = np.ones((size,size),np.float32)
    for poly in skin:
        ids = np.array([v for v,_ in poly])
        region = world[ids].mean(0) - [0,eye[1],eye[2]]
        if not (-.151 < region[1] < .092 and region[2] < .125 and abs(region[0])<.096):
            continue
        for i in range(1,len(poly)-1):
            vi, vt = np.array([poly[0],poly[i],poly[i+1]]).T
            st = uv[vt]*size
            a,b,c=st
            edges=np.column_stack((b-a,c-a))
            if abs(np.linalg.det(edges))<.0001:
                continue
            lx,ly=np.maximum(0,np.floor(st.min(0)).astype(int))
            hx,hy=np.minimum(size-1,np.ceil(st.max(0)).astype(int))
            yy,xx=np.mgrid[ly:hy+1,lx:hx+1]
            q,r=(np.stack((xx+.5-a[0],yy+.5-a[1]),-1)@np.linalg.inv(edges).T).transpose(2,0,1)
            inside=(q>=0)&(r>=0)&(q+r<=1)
            sample=np.stack((1-q-r,q,r),-1)@world[vi]
            xyz[yy[inside],xx[inside]]=sample[inside]
            present[yy[inside],xx[inside]]=255
            access[yy[inside],xx[inside]]=(np.stack((1-q-r,q,r),-1)@vertex_access[vi])[inside]
    x,y,z=(xyz - [0,eye[1],eye[2]]).transpose(2,0,1)
    width=abs(x)
    frontal=np.clip((.048-z)/.030,0,1)
    threat=role.startswith('class_')
    tint=np.zeros_like(xyz)
    def blot(cx,cy,rx,ry):
        return np.exp(-((width-cx)/rx)**2-((y-cy)/ry)**2)
    socket=blot(abs(eye[0]),-.006,.023,.0105)
    outer=blot(.043,-.025,.024,.015)
    lip_y = world[[474,493],1].mean()-eye[1]
    lip=blot(.010,lip_y,.026,.0086)
    ex=(width-abs(eye[0]))/.016
    lash,upper_fold,lid_rim=lid_shading(x,xyz[:,:,1],eyes)
    lash_density=.67 if role=='qiao' else 1.
    tint+=lash[:,:,None]*[-38,-37,-33]*lash_density
    tint+=upper_fold[:,:,None]*[-23,-22,-20]
    tint+=lid_rim[:,:,None]*[-11,-12,-10]
    tear=np.zeros_like(x)
    if role in ('qiao','class_girl'):
        tear,pad,fold=lower_lid(x,xyz[:,:,1],eyes)
        density=.85 if role=='qiao' else 1.
        tint+=tear[:,:,None]*[18,13,13]+pad[:,:,None]*[7.5,6.2,5.6]
        tint-=fold[:,:,None]*[12.8,12.2,11.4]*density
    tide=(.40*np.cos(x*173+y*44)+.27*np.sin(y*335-z*126)+.33*np.cos(89*x-49*y+30*z))
    if threat:
        tint += socket[:,:,None]*[-39,-36,-34]
        tint += outer[:,:,None]*[-23,-24,-18]
        tint += lip[:,:,None]*[-28,-25,-22]
        tint += (tide*blot(.046,-.042,.036,.045))[:,:,None]*[14,13,15]
        if role=='class_girl':
            # Cool skin, granular dust and broken dry skin on the asymmetric lip are
            # generated in surface coordinates. They continue around the cheek as she turns.
            def granules(cell,seed):
                xx,yy=x/cell+seed*.37,(y+.31*z)/cell
                ix,iy=np.floor(xx),np.floor(yy)
                rx,ry=xx-ix,yy-iy
                rx=rx*rx*(3-2*rx);ry=ry*ry*(3-2*ry)
                def lattice(i,j):
                    h=np.sin((ix+i)*95.81+(iy+j)*73.73+seed*19.3)*43694.29
                    return (h-np.floor(h))*2-1
                return (1-ry)*(lattice(0,0)*(1-rx)+lattice(1,0)*rx)+ry*(lattice(0,1)*(1-rx)+lattice(1,1)*rx)
            dust=.62*granules(.0041,5)+.38*granules(.0087,13)
            pores=.60*granules(.00115,17)+.40*granules(.00205,7)
            stained=np.clip(.21+blot(.046,-.041,.035,.042)+.52*blot(.023,lip_y,.026,.017),0,1)
            # Sample the actual deformed upper/lower lip curves on both sides. The
            # closed corner remains visible under the same dark, dry vermilion.
            up=lip_curve(world,neutral,[474,7229,7228,7227,7226,11964,7225,7179,7178,7193])
            down=lip_curve(world,neutral,[493,7242,7236,7230,7197,7204])
            upper=np.interp(x,up[:,0],up[:,1]-eye[1]);lower=np.interp(x,down[:,0],down[:,1]-eye[1])
            reach=np.clip(1-(x/.0280)**2,0,1)
            top=np.exp(-((y-upper-.0023)/(.0036*reach+.0003))**2)*reach**.35
            bottom=np.exp(-((y-lower+.0029)/(.0041*reach+.0004))**2)*reach**.35
            tint-=top[:,:,None]*[15,18,16]+bottom[:,:,None]*[9,14,12]
            taper=np.exp(-((width-.0222)/.0046)**2)
            closed=taper*np.exp(-((y-.52*upper-.48*lower)/.00096)**2)
            tint-=closed[:,:,None]*[11,12,10]
            tint+=(stained*(9.8*dust+9.1*pores))[:,:,None]*[.98,.97,1.]
            tint-=blot(.047,-.037,.028,.024)[:,:,None]*[6,7,6]
            tint+=blot(.003,-.023,.010,.020)[:,:,None]*[5,4.5,4.]
            naris_y=.5*(eyes[0][0][1]+eyes[1][0][1])-eye[1]-.0467+np.where(x<0,.0025,-.0011)
            nostril=np.exp(-((width-.0107)/.0038)**2-((y-naris_y-.19*(width-.0107))/.00235)**2)
            tint-=nostril[:,:,None]*[40,36,32]
            under=blot(.033,-.010,.021,.0087)
            tint-=under[:,:,None]*[14,14,12]
            used=np.exp(-((x-.021)/.020)**2-((y-lip_y+.004)/.013)**2)
            flakes=granules(.00090,51)*.72+granules(.00175,19)*.28
            texture=np.maximum(0,flakes-.10)*28.-np.maximum(0,-flakes-.16)*12.
            desquamation=np.maximum(top,bottom)+.35*used+.12*blot(.044,-.040,.021,.024)
            tint+=(desquamation*texture)[:,:,None]*[1.,.93,.83]
            cheek_blush=blot(.040,-.034,.025,.019)
            tint+=cheek_blush[:,:,None]*[2.,-1.3,-1.]
        # Hairline fissures fork at the right cheek on the boy and left cheek on the girl.
        side = 1 if role=='class_boy' else -1
        cheek_x=x*side
        for start,stop,lean,offset in ((-.018,-.081,-.29,.052),(-.034,-.066,.42,.054),
                                      (-.047,-.094,.17,.036),(-.051,-.074,-.45,.036)):
            along = np.clip((y-stop)/.005,0,1)*np.clip((start-y)/.005,0,1)
            line = offset + lean*(y-start) + .0019*np.sin(y*270+offset*65) + .0011*np.cos(y*535)
            crack = np.exp(-((cheek_x-line)/.00065)**2)*along
            tint -= crack[:,:,None]*[42,41,39]*(.71 if role=='class_girl' else 1.)
    else:
        tint += socket[:,:,None]*[-17,-17,-16]
        tint += outer[:,:,None]*[-4,-4,-1]
        tint += lip[:,:,None]*[-12,-10,-9]
        # Fine philtral ridges, warm alar bases and the gently irregular line of closed lips.
        philtral=blot(.0055,lip_y+.014,.0037,.011)
        tint+=philtral[:,:,None]*[3.0,1.0,-.35]
        nostril_height=world[317,1]-eye[1]+.0012+.18*(width-.0078)
        naris=np.exp(-((width-.0088)/.0031)**2-((y-nostril_height)/.00160)**2)
        if role=='qiao':
            centre=.5*(eyes[0][0][1]+eyes[1][0][1])-eye[1]-.0461
            naris_y=centre+.18*(width-.0107)
            opening=((width-.0107)/.00395)**2+((y-naris_y)/.00212)**2
            naris=np.exp(-opening**1.08)
            tint-=naris[:,:,None]*[61,54,45]
            lower_rim=np.exp(-((width-.0138)/.0051)**2-((y-naris_y+.00325)/.00155)**2)
            tint+=lower_rim[:,:,None]*[3.,1.8,1.]
        else:
            tint-=naris[:,:,None]*[39,37,33]
        alar_fold=blot(.016,nostril_height+.0005,.0025,.0035)
        tint-=alar_fold[:,:,None]*[10,10,9]
        tint+=blot(.010,nostril_height+.004,.009,.0065)[:,:,None]*[2.8,-.8,-2.3]
        seam=lip_y+.00055*np.cos(x*326)-.0009*np.exp(-(x/.004)**2)
        line=np.exp(-((y-seam)/.00094)**2-(x/.020)**6)
        tint-=line[:,:,None]*[15,14,12]
        half={'lin':.0218,'qiao':.0241,'shen':.0218,'xu':.0201,'teacher':.0228}[role]
        width_mask=np.maximum(0,1-(x/half)**2)
        upper=(.0059+.0021*np.exp(-((width-.0065)/.0036)**2))*width_mask
        lower=.0079*width_mask**.72
        uv_lip=np.clip((y-seam+lower+.0007)/.0014,0,1)*np.clip((seam+upper+.0007-y)/.0014,0,1)*np.clip(width_mask*16,0,1)
        tint+=uv_lip[:,:,None]*[3.8,-3.8,-2.0]
        border=np.exp(-((y-seam-upper-.00095)/.00095)**2)*width_mask*np.exp(-(x/.017)**4)
        tint+=border[:,:,None]*[4.2,3.3,2.8]
        if role=='lin':
            medial=np.exp(-((y-.023)/.009)**2)
            crease=np.exp(-((width-.0055-.16*(y-.019))/.00116)**2)*medial
            tint-=crease[:,:,None]*[18,16,14]
            tint+=(blot(.009,.021,.0037,.009))[:,:,None]*[3.,2.,1.]
        if role=='teacher':
            for offset,weight in ((.009,12),(.014,7)):
                fold=np.exp(-((y+offset+.0025*np.cos(ex*2))/.00165)**2)*np.exp(-((ex-.2)/1.1)**4)
                tint-=fold[:,:,None]*weight
            crease=.0149+.245*np.clip(-y-.047,0,.040)
            nasolabial=np.exp(-((width-crease)/.0023)**2-((y+.065)/.019)**4)
            outer_crease=np.exp(-((width-crease-.0032)/.0030)**2-((y+.066)/.022)**4)
            tint-=nasolabial[:,:,None]*[10.5,10,9]
            tint+=outer_crease[:,:,None]*[3,2.5,2]
            brow_frown=np.exp(-((width-.005+.045*(y-.022))/.00122)**2-((y-.023)/.011)**4)
            tint-=brow_frown[:,:,None]*[17,17,14]
            philtrum=blot(.009,lip_y+.013,.014,.009)
            tint-=philtrum[:,:,None]*[8,8,6]
            for k in (0,1,2):
                brow_line=.039+k*.0052+.0017*np.cos(x*64+k)
                line=np.exp(-((y-brow_line)/.0008)**2-(x/.042)**6)
                tint-=line[:,:,None]*(5.8-k*.75)
                crow=np.exp(-((y+.0018+k*.0035+(width-.050)*(.11+k*.22))/.00090)**2)
                tint-=crow[:,:,None]*blot(.054,-.006,.010,.012)[:,:,None]*(10-2*k)
        tint += (tide*blot(.048,-.040,.030,.030))[:,:,None]*[3.3,2.6,2.5]
        if role in ('lin','qiao'):
            rng=np.random.default_rng(37 if role=='qiao' else 83)
            for _ in range(31):
                cx,cy=rng.uniform(-.056,.055),rng.uniform(-.048,-.013)
                if abs(cx)<.014: continue
                spot=np.exp(-((x-cx)**2+(y-cy)**2)/(rng.uniform(.00045,.00094)**2))
                tint-=spot[:,:,None]*[14,13,12]
    # Cool muted skin under classroom light. Vary color and contrast independently of the
    # physical lights so faces and hands remain the same character when the actor turns.
    factors={'lin':(.653,.691,.730),'shen':(.661,.698,.731),'qiao':(.636,.666,.701),'xu':(.616,.651,.700),
             'teacher':(.68,.72,.76),'class_boy':(.69,.73,.76),'class_girl':(.547,.568,.612)}[role]
    backdrop=np.array(image.convert('RGB'),dtype=np.float32)
    grey=backdrop @ [.299,.587,.114]
    chroma=.43 if threat else .84
    backdrop=(grey[:,:,None]+chroma*(backdrop-grey[:,:,None]))*factors
    brow=brow_band(x,y,role)*frontal*(present/255)
    brow=np.asarray(Image.fromarray(brow.astype(np.float32)).resize(image.size,Image.Resampling.BILINEAR))
    brow_density=.63 if role=='qiao' else .71
    backdrop=backdrop*(1-brow_density*brow[:,:,None])+np.array([37,34,33])*brow_density*brow[:,:,None]
    adjustment=(tint*frontal[:,:,None]*(present/255)[:,:,None])
    channels=[np.asarray(Image.fromarray(adjustment[:,:,i].astype(np.float32)).resize(image.size,Image.Resampling.BILINEAR))
              for i in range(3)]
    backdrop+=np.stack(channels,axis=-1)
    rough = 225 - frontal*(49*lip+19*socket+18*blot(.010,-.033,.020,.026)+62*tear)
    if role=='class_girl':
        rough-=frontal*(22*blot(.005,-.028,.014,.024)+12*blot(.036,-.019,.024,.023))
    if role=='qiao':
        rough-=frontal*(41*blot(.006,-.033,.016,.020)+13*blot(.017,.021,.035,.021))
    fine = np.random.default_rng(215).normal(0,2.9,rough.shape)
    map_size=(1024,1024) if role in ('lin','shen','qiao','xu') else (512,512)
    roughmap=Image.fromarray(np.uint8(np.clip(rough+fine,135,244))).resize(map_size,Image.Resampling.LANCZOS)
    ao=Image.fromarray(np.uint8(np.clip(access,0,1)*255)).resize(map_size,Image.Resampling.LANCZOS)
    roughmap=Image.merge('RGB',(ao,roughmap,Image.new('L',roughmap.size,0)))
    portrait=Image.fromarray(np.clip(backdrop,0,255).astype('uint8'))
    paint_follicles(portrait,role,world,skin,uv,eye)
    return portrait, roughmap
