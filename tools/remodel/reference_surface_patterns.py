"""Periodic mesostructure for the numbered campus finishes, in material space."""
from dataclasses import dataclass

import numpy as np

TAU = 2 * np.pi


def fade(low, high, x):
    t = np.clip((x - low) / (high - low), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def blend_texture_edges(rgb):
    width = rgb.shape[0] // 12
    weight = (.25 * (1 + np.cos(np.linspace(0, np.pi, width))))[:, None, None]
    for rows in (rgb, rgb.transpose(1, 0, 2)):
        start, end = rows[:width], rows[-1:-width-1:-1]
        shift = (end - start) * weight
        start += shift
        end -= shift


@dataclass
class Surface:
    height: np.ndarray
    lightness: np.ndarray
    accent: np.ndarray
    coverage: object = None
    roughness_offset: object = None


class Field:
    def __init__(self, size, seed):
        self.rng = np.random.default_rng(seed)
        self.v, self.u = (np.indices((size, size), dtype=np.float32) + .5) / size
        self.big = self.noise(5, 5)
        self.mid = self.noise(23, 23)
        self.fine = self.noise(71, 71)
        self.grit = self.rng.normal(0, .43, (size, size)).astype(np.float32)
        self.grit = self.grit.clip(-1, 1)

    def noise(self, nx, ny):
        """Bicubic-smooth value noise wraps at the two texture borders."""
        table = self.rng.uniform(-1, 1, (ny, nx)).astype(np.float32)
        sx, sy = self.u * nx, self.v * ny
        x, y = sx.astype(int), sy.astype(int)
        tx, ty = fade(0, 1, sx - x), fade(0, 1, sy - y)
        a = table[y, x] * (1 - tx) + table[y, (x + 1) % nx] * tx
        b = table[(y + 1) % ny, x] * (1 - tx) + table[(y + 1) % ny, (x + 1) % nx] * tx
        return a * (1 - ty) + b * ty

    def cells(self, nx, ny):
        """Two nearest jittered centres give joint lines and a pigment per grain."""
        jitter = self.rng.uniform(.15, .85, (ny, nx, 2))
        tint = self.rng.uniform(-1, 1, (ny, nx))
        sx, sy = self.u * nx, self.v * ny
        ix, iy = sx.astype(int), sy.astype(int)
        first = np.full_like(sx, 10)
        second = first.copy()
        grain = np.zeros_like(sx)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                cx, cy = (ix + dx) % nx, (iy + dy) % ny
                j = jitter[cy, cx]
                distance = (ix + dx + j[:, :, 0] - sx) ** 2 + (iy + dy + j[:, :, 1] - sy) ** 2
                nearer = distance < first
                second = np.where(nearer, first, np.minimum(second, distance))
                grain = np.where(nearer, tint[cy, cx], grain)
                first = np.minimum(first, distance)
        return np.sqrt(first), np.sqrt(second) - np.sqrt(first), grain


def masonry(f, mode):
    # Number of units in one square metre-scale repeating field.
    nx, ny, stagger = {
        'brick': (4, 12, .5), 'slip': (9, 4, 0), 'paver': (4, 7, .5),
        'small_tile': (6, 6, 0), 'tile': (3, 3, 0), 'raised_floor': (2, 2, 0),
        'wet_seam': (3, 3, 0), 'roof': (7, 6, .5),
    }[mode]
    u, v = f.u, f.v
    row = np.floor(v * ny).astype(int)
    sx = u * nx + row % 2 * stagger
    tx, ty = sx % 1, v * ny % 1
    dist = np.minimum(np.minimum(tx, 1 - tx) / nx, np.minimum(ty, 1 - ty) / ny)
    width = .0028 if mode in ('tile', 'raised_floor', 'slip') else .0040
    # Exposed arrises crumble preferentially where a joint is already open.
    chips = fade(.31, .66, f.mid*.80 + f.fine*.48) * .006
    edges = fade(width*.55, width + .004, dist + f.fine * .0015 - chips)
    unit_tint = f.rng.uniform(-.075, .075, (ny, nx))[row, np.floor(sx).astype(int) % nx]
    grain = f.mid*.07 + f.fine*.046 + f.grit*.033
    if mode == 'roof':
        edges *= .55 + .45 * np.cos((tx - .5) * TAU * .85)
    pits = fade(.32, .8, f.mid + f.grit*.3) * .10
    height = edges * (.88 - pits + grain) + (1 - edges)*(.09 + f.grit*.07)
    light = edges*(unit_tint + grain - pits*.32) - (1 - edges)*.085 + f.big*.047
    pigment = 1 - edges
    if mode in ('brick', 'slip', 'paver', 'wet_seam', 'roof'):
        # The water stain continues across courses. The joint itself stays
        # rough and scatters light even where a fired face becomes glossy.
        streak = f.noise(20, 3)
        damp = fade(-.16, .53, f.big*.61 + streak*.57 + f.mid*.13)
        light -= damp * (.31 if mode in ('brick','wet_seam') else .19)
        chalk = fade(.32, .69, f.fine*.34 + f.mid*.45 + f.big*.54)
        pigment = np.maximum(pigment, chalk*edges*.22)
        return Surface(height, light, pigment, roughness_offset=-damp*edges*.34 + (1-edges)*.15)
    return Surface(height, light, pigment)


def mineral(f, mode):
    distance, joint, cell = f.cells(31, 31)
    fleck = fade(.050, .33, joint) * fade(-.18, .65, cell)
    if mode in ('terrazzo', 'gravel', 'chipboard'):
        face = fade(.035, .16, joint)
        if mode == 'terrazzo':
            # Pale angular aggregate and dark basalt chips inside polished cement.
            small = fade(.12,.60, f.fine*.8 + f.grit*.37)
            return Surface(face*.15 + f.fine*.055, f.grit*.043 + np.minimum(0, cell+.28)*face*.40,
                           fleck*.68 + small*.19, roughness_offset=-(fleck+small)*.12)
        if mode == 'chipboard':
            slivers = fade(.04, .55, f.noise(62, 15) + f.grit*.35)
            return Surface(slivers*.29 + face*.20, cell*face*.13 + f.grit*.07, slivers*.65 + fleck*.18)
        return Surface(face*(.73+cell*.2) + f.fine*.10, cell*face*.24-(1-face)*.23, fleck*.65)
    if mode == 'cracked':
        def fault(cx, angle):
            cross = (f.u-angle*f.v-cx + .5 + f.big*.059 + f.mid*.019) % 1 - .5
            return abs(cross)
        main = fault(.20, 1)
        spur = fault(.71, -1)
        branches = fade(.12, .49, f.big+.25*f.mid)
        fissure = np.maximum(1-fade(.002, .012, main), (1-fade(.001,.005,spur))*branches)
        crumbling = (1-fade(.006,.05,main)) * fade(.08,.52,f.mid+f.fine*.53)
        return Surface(.58 + f.mid*.055 + f.grit*.076 - fissure*.8 - crumbling*.52,
                       f.mid*.09 - fissure*.43 - crumbling*.18, np.maximum(fissure, crumbling*.78))
    if mode == 'cracked_skin':
        _, seam, tint = f.cells(6, 6)
        fractures = (1-fade(.015, .088, seam + f.fine*.035))*fade(-.42,.22,f.big+.1)
        rim = np.exp(-((seam-.095)/.052)**2)*.22
        return Surface(.65-fractures*.65+rim+f.fine*.09, f.mid*.10 + rim*.34-fractures*.12, fractures*.92)
    density = {'asphalt':.60, 'roughcast':.52, 'rubber_grit':.64, 'foam':.55,
               'bitumen':.38, 'mortar':.44, 'court':.25, 'moss':.37,
               'soil':.52, 'acoustic':.19}.get(mode, .16)
    pores = (1-fade(.12, .30, distance))*fade(-.35,.6,cell)
    broad = f.big*.09 + f.mid*.067
    grain = (f.fine*.48 + f.grit*.52)*density
    accent = fade(.05, .76, f.mid*.63 + f.big*.40 + grain)*.35 + fleck*density
    if mode == 'acoustic':
        pores *= 2.8
        accent += pores*.32
    elif mode == 'moss':
        accent = fade(.0, .46, f.big + f.mid*.54)*.90
    elif mode == 'limestone':
        layer = np.sin(TAU*(f.v*4 + f.big*.55))
        broad += layer*.037
        accent += fade(.72,.99,layer)*.13
    elif mode == 'plaster':
        edge = f.big*.86 + f.mid*.29 + f.fine*.12
        exposed = fade(.66,.73, edge)
        lip = np.exp(-((edge-.69)/.032)**2)
        return Surface(.55 + broad + grain*.56 - exposed*.48 + lip*.23,
                       broad*.76 + grain*.24 - exposed*.09 + lip*.05, accent + exposed*.56)
    elif mode in ('concrete','stone','mortar'):
        damp = fade(.04,.62, f.big*.64 + f.noise(14,3)*.53)
        return Surface(.5+broad+grain-pores*.29, broad+grain*.35-pores*.14-damp*.18, accent,
                       roughness_offset=-damp*.27)
    return Surface(.5 + broad + grain - pores*.29, broad + grain*.35 - pores*.14, accent)


def wood(f, mode):
    growth = f.u + .0028*f.noise(8,3) + .014*f.noise(2,4)
    knot_x = (f.u-.35+.5) % 1 - .5
    knot_y = (f.v-.54+.5) % 1 - .5
    knot = np.exp(-(knot_x/.09)**2 - (knot_y/.18)**2)
    ring = np.sin(TAU*(growth*19 + knot*1.35 + f.big*.24))
    fibers = f.noise(87,8)
    pigment = ((ring+1)*.5)**6*.38 + fade(.02,.64,fibers)*.25 + knot*.13
    height = .50 - pigment*.33 + fibers*.08 + f.fine*.035
    light = ring*.05 + fibers*.072 + f.mid*.038
    if mode == 'planks':
        row = (f.u*6) % 1
        crossing = (f.v*1.0 + np.floor(f.u*6)*.5) % 1
        gap = np.minimum(np.minimum(row,1-row)/6,np.minimum(crossing,1-crossing))
        joints = 1-fade(.001,.007,gap)
        height -= joints*.70
        light -= joints*.27
    elif mode in ('paint_wood', 'scuffed_wood'):
        chip = fade(.32,.66,f.noise(63,8)*.47+f.big*.52+f.mid*.18)
        height -= chip*.37
        pigment = chip*.80 + pigment*.23
        return Surface(height, light, pigment, roughness_offset=chip*.26 - (1-chip)*.12)
    return Surface(height, light, pigment)


def coating(f, mode):
    dent, joint, cell = f.cells(12,12)
    grit = f.grit*.025 + f.fine*.035
    wear = fade(.29,.62,f.big*.60 + f.mid*.49 + f.fine*.23)
    if mode in ('plastic', 'rubber', 'phenolic', 'pvc', 'melamine', 'polycarbonate'):
        pits = fade(.22,.58,f.fine+.25*f.grit)*.26
        return Surface(.44 + pits + grit, grit + f.big*.033, pits*.19+wear*.15)
    if mode in ('coated_metal', 'paint', 'enamel', 'lacquer', 'carpaint'):
        chip = wear * fade(.018,.25,joint)
        amount = .12 if mode == 'carpaint' else .42
        return Surface(.69-chip*amount+grit, grit+f.big*.052, chip*(amount+.13))
    if mode in ('glaze','laminate','phone'):
        scratches = fade(.44,.78,f.noise(92,4))*fade(.2,.66,f.big)*.38
        return Surface(.45+grit*.6-scratches, f.big*.025+grit*.35, wear*.064+scratches*.56)
    if mode == 'leather':
        cells = fade(.014,.16,joint)
        wrinkles = np.maximum(0,np.sin(TAU*(4*f.v+f.big*.45)))**12
        return Surface(cells*.43 + f.mid*.11-wrinkles*.15, cells*.08+grit+f.big*.06, wrinkles*.18+(1-cells)*.31)
    raise ValueError(mode)


def metal(f, mode):
    brushed = f.noise(4,100)
    marks = f.mid*.05 + f.grit*.035
    if mode == 'machined':
        left = np.abs(np.sin(np.pi*40*(f.u+f.v)))
        right = np.abs(np.sin(np.pi*40*(f.u-f.v)))
        diamonds = np.minimum(left, right)
        band = fade(.10,.14,f.v)*(1-fade(.76,.80,f.v))
        turning = np.cos(TAU*42*f.v)
        height = .36 + diamonds*band*.56 + turning*(1-band)*.14 + brushed*.06
        return Surface(height, diamonds*band*.16+turning*(1-band)*.05+marks,
                       fade(.33,.73,f.big+f.fine*.13)*.24)
    if mode == 'galvanized':
        _,joint,crystal = f.cells(17,17)
        return Surface(joint*.11, crystal*.12 + f.grit*.03, (crystal+1)*.23)
    if mode == 'cast_metal':
        return Surface(.5+f.fine*.22+f.grit*.13, f.mid*.069+f.grit*.052, fade(.18,.81,f.big+f.mid*.25)*.4)
    if mode == 'foil':
        folds = f.noise(9,3)*.28 + brushed*.05
        return Surface(.5+folds, folds*.34+marks, fade(.3,.75,f.big+.3*f.mid)*.33)
    oxide = fade(.21,.76,f.big*.75 + f.mid*.33)*(.53 if mode=='brass' else .23)
    return Surface(.49+brushed*.22+marks, brushed*.073+marks, oxide)


def tread(f, mode):
    x, y = f.u, f.v
    if mode == 'diamond':
        sx, sy = (x*8)%1-.5, (y*8+np.floor(x*8)*.5)%1-.5
        ridges = 1-fade(.17,.32,abs(sx+sy*.6)+abs(sy)*.30)
    elif mode == 'expansion':
        seam = np.minimum(x,1-x)
        ridges = fade(.013,.023, seam + f.mid*.0065)
    else:
        v = (y*(8 if mode=='tyre' else 7) + abs((x*3)%1-.5)*1.55) % 1
        ridges = fade(.10,.20,np.minimum(v,1-v))
        if mode == 'tyre':
            row = (x*4)%1
            ridges *= fade(.045,.095,np.minimum(row,1-row))
    return Surface(.11+.71*ridges + f.fine*.07, f.big*.07 + f.grit*.04 - (1-ridges)*.14, (1-ridges)*.65)


def painted_mark(f, mode):
    dry = fade(.16,.59,f.mid*.64+f.fine*.47+f.grit*.24)
    if mode == 'hazard':
        stripe = fade(-.045,.045,np.sin((f.u*2+f.v*2)*TAU))
        return Surface(.65 - dry*.30 + f.fine*.11, f.big*.068 - dry*.10, stripe*(.95-dry*.23))
    return Surface(.63-dry*.56+f.fine*.1, f.big*.069 + f.grit*.04, dry*.87)


def fabric(f, mode):
    warp_count, weft_count = {
        'cotton':(53,46), 'canvas':(33,26), 'linen':(29,24), 'quilt':(41,42),
        'tricot':(43,43), 'pique':(36,30), 'ribbon':(52,29), 'twill':(39,39),
        'pleat':(42,42), 'rib':(29,44), 'nylon':(59,55),
    }[mode]
    warp = .5+.5*np.cos(TAU*warp_count*f.u + f.mid*.20)
    weft = .5+.5*np.cos(TAU*weft_count*f.v + f.fine*.12)
    balance = .5+.5*np.sin(TAU*(warp_count*f.u*.5+weft_count*f.v*.5))
    weave = warp*balance+weft*(1-balance)
    pigment = weave*.22
    height = weave*.40+.28+f.fine*.06
    if mode in ('twill','tricot'):
        bias = .5+.5*np.cos(TAU*(warp_count*f.u+int(weft_count/2)*f.v))
        height += bias*.24
        pigment += bias*.13
    elif mode=='quilt':
        folds = np.minimum(abs(np.sin(TAU*(2*f.u+2*f.v))), abs(np.sin(TAU*(2*f.u-2*f.v))))
        cushion = fade(.00,.31,folds)
        height = height*.13+cushion*.79
        pigment += (1-cushion)*.43
    elif mode=='rib':
        height += (.5+.5*np.cos(TAU*15*f.u))*.45
    elif mode=='pique':
        height += (warp*weft)**1.8*.29
    elif mode=='pleat':
        band = (f.u*4)%1
        fold = fade(.02,.12,band)*(1-fade(.59,.97,band))
        height += fold*.64
        pigment += (1-fold)*.18
    elif mode=='ribbon':
        accent = (f.u*2)%1
        pigment = .92*(1-fade(.10,.15,abs(accent-.49)))+pigment*.17
    return Surface(height, (weave-.45)*.12 + f.big*.034 + f.grit*.026, pigment)


def vegetation(f, mode):
    x,y = f.u,f.v
    if mode in ('leaf','hedge'):
        taper=np.sin(np.pi*y).clip(0,1)**(.82 if mode=='leaf' else .60)
        axis=.50+.055*np.sin(TAU*y)
        across=np.abs(x-axis)
        width=(.32 if mode=='leaf' else .39)*taper
        cover=1-fade(width-.012,width+.006,across+.009*f.fine)
        vein=np.exp(-((x-axis)/.008)**2)
        secondary=np.exp(-(np.sin(np.pi*(y*12-across*10))/.17)**2)*cover
        return Surface(vein*.25 + secondary*.12+taper*.32, f.mid*.064+f.big*.08, vein*.7+secondary*.28, cover)
    if mode == 'needles':
        needles = np.zeros_like(x)
        edge = np.zeros_like(x)
        stem = (1-fade(.009,.02,abs(x-.47-.08*y)))*fade(.46,.53,y)
        for _ in range(42):
            angle = f.rng.uniform(-1.33, 1.33)
            length = f.rng.uniform(.21, .59)
            rise = f.rng.uniform(.47, .84)
            dx, dy = x-.47-.08*rise, rise-y
            along = (dx*np.sin(angle)+dy*np.cos(angle))/length
            across = dx*np.cos(angle)-dy*np.sin(angle) - .034*along**2*np.sin(angle)
            radius = .0042*(1-.67*np.clip(along,0,1))
            needle = (1-fade(radius,radius+.003,abs(across)))*(along>=0)*(along<1)
            needles = np.maximum(needles, needle)
            edge = np.maximum(edge, needle*f.rng.uniform(.20,.86))
        cover = np.maximum(needles, stem)
        return Surface(needles*.38+stem*.52, f.mid*.08, np.maximum(edge,stem*.59), cover)
    if mode=='petals':
        stem = (1-fade(.010,.022,abs(x-.25-.30*(1-y)-.045*np.sin(TAU*y))))*fade(.20,.26,y)
        petals = np.zeros_like(x)
        ridges = np.zeros_like(x)
        for cx, cy, scale in [(.495,.24,1),(.36,.58,.56)]:
            for angle in np.linspace(-2.1,2.1,6):
                dx,dy=(x-cx)/scale,(y-cy)/scale
                along=dx*np.sin(angle)+dy*np.cos(angle)
                across=dx*np.cos(angle)-dy*np.sin(angle)
                t=np.clip(along/.255,0,1)
                width=.054*np.maximum(0, np.sin(np.pi*t))**.8
                offset=across-.026*t*t*np.sin(angle)
                petal=(1-fade(width,width+.003,abs(offset)))*(along>=0)*(along<.255)
                crest=np.exp(-(offset/.011)**2)
                petals=np.maximum(petals,petal)
                ridges=np.maximum(ridges,petal*(.56+.30*crest+.12*t))
        return Surface(ridges*.74+stem*.48+f.fine*.05, f.mid*.09, ridges, np.maximum(stem,petals))
    if mode == 'grass':
        clump = f.noise(38,21)
        light = f.big*.12 + clump*.09 + f.fine*.12
        fibres = np.zeros_like(x)
        for _ in range(185):
            bx,by=f.rng.uniform(0,1,2)
            angle=f.rng.uniform(-np.pi,np.pi)
            dx,dy=(x-bx+.5)%1-.5,(y-by+.5)%1-.5
            along=dx*np.sin(angle)+dy*np.cos(angle)
            across=dx*np.cos(angle)-dy*np.sin(angle)
            t=np.clip(along/f.rng.uniform(.075,.20),0,1)
            bent=across-f.rng.uniform(-.033,.033)*t*t
            blade=(1-fade(.002*(1-t),.006*(1-t)+.0001,abs(bent)))*(t>0)*(t<1)
            light=light*(1-blade*.75)+f.rng.uniform(-.18,.21)*blade
            fibres=np.maximum(fibres,blade*t)
        return Surface(clump*.27+fibres*.66+f.grit*.11,light, .12+fibres*.61)
    if mode == 'bark':
        # Overlapping plates with ragged raised ends. Splits in the underlying
        # cork remain visible between them at the trunk's actual metre scale.
        sx=x+.024*f.big+.009*f.mid+.007*f.noise(45,14)
        sy=y+.046*f.noise(7,8)+.013*f.fine
        root_grain=f.noise(78,19)
        relief=-.28+.13*root_grain+.17*f.mid+.08*f.grit
        pigment=-.38+.21*root_grain+.15*f.mid+.09*f.grit
        for nx,ny,strength in ((13,6,.89),(26,14,.39)):
            xx,yy=sx*nx,sy*ny
            column,row=np.floor(xx).astype(int),np.floor(yy).astype(int)
            cells=f.rng.uniform(0,1,(ny,nx,6))
            for dy in (-1,0,1):
                for dx in (-1,0,1):
                    t=cells[(row+dy)%ny,(column+dx)%nx]
                    along=(yy-(row+dy+.14+.69*t[:,:,1]))/(.46+.39*t[:,:,3])
                    across=(xx-(column+dx+.16+.70*t[:,:,0])-(t[:,:,2]-.41)*.54*along)/(.30+.32*t[:,:,4])
                    width=np.clip(1.-np.abs(along*.91)**2.15,.03,1)**.46
                    cut=(width-abs(across))*(.91-.14*along)+.14*f.fine+.065*f.grit
                    rim=np.minimum(cut,(1.-abs(along))+.11*f.fine+.036*f.grit)
                    cover=fade(-.02,.19,rim)
                    crown=(.34+.37*(.5+.5*along)+.17*(1-np.minimum(abs(across),1)))
                    curl=fade(.24,.91,along)*(.52+.48*f.mid)
                    edge=fade(-.005,.105,rim)*(1-fade(.12,.30,rim))
                    height=strength*(crown+.23*curl+.16*edge)
                    local=.18*t[:,:,5]+.14*f.fine+.09*f.grit+.10*root_grain+.16*edge*curl
                    relief=np.where(cover>0,relief*(1-cover)+height*cover,relief)
                    pigment=pigment*(1-cover)+(local-.13+.06*along)*cover
        splits=(1-fade(.09,.38,relief))*fade(-.38,.52,.6*root_grain+.5*f.mid)
        moss=fade(.40,.76,f.big+.47*f.fine)*fade(-.18,.58,f.mid+.38*f.grit)
        return Surface(relief+.095*root_grain+.09*f.fine+.062*f.grit+.085*moss,
                       pigment+.20*f.fine+.14*f.grit-.29*splits+.05*moss,
                       np.clip(.23+.16*f.mid+.14*root_grain+.44*splits+.53*moss,0,1))
    if mode == 'bristles':
        longitudinal=f.noise(76,7)
        split=(.5+.5*np.cos(TAU*(53*x+f.big*.77+f.mid*.37)))**4
        crest=.55+.28*longitudinal-split*.25
        return Surface(crest+f.grit*.07, longitudinal*.19+f.mid*.10-split*.12, split*.66+fade(.2,.8,longitudinal)*.20)
    if mode=='litter':
        relief, pigment, light = f.fine*.16, f.mid*.12, f.big*.13 + f.grit*.06
        for _ in range(75):
            cx,cy=f.rng.uniform(0,1,2)
            angle=f.rng.uniform(0,TAU)
            dx,dy=(x-cx+.5)%1-.5,(y-cy+.5)%1-.5
            along=(dx*np.cos(angle)+dy*np.sin(angle))/f.rng.uniform(.055,.17)
            across=(dy*np.cos(angle)-dx*np.sin(angle))/f.rng.uniform(.023,.065)
            folded=across-.15*np.sin(np.pi*along)
            width=np.maximum(0,1-abs(along))**.69 + .08*f.fine
            leaf=(1-fade(width-.06,width+.02,abs(folded)))*(abs(along)<1)
            vein=np.exp(-(folded/.07)**2)
            ribs=np.maximum(0,np.cos(TAU*(along*6-abs(folded)*1.8)))**12
            relief=relief*(1-leaf)+leaf*(.60+.22*folded+.16*vein+.10*ribs)
            light=light*(1-leaf)+leaf*(f.rng.uniform(-.23,.15) + folded*.12 + ribs*.045)
            pigment=pigment*(1-leaf)+leaf*(f.rng.uniform(.12,.67)+vein*.19)
        return Surface(relief, light, pigment)
    raise ValueError(mode)


def anatomy(f, mode):
    x,y = f.u,f.v
    if mode in ('skin','knuckle'):
        spots,_,hue=f.cells(37,37)
        pores=(1-fade(.09,.27,spots))*.35
        folds = np.cos(TAU*(4*y + .29*np.cos(TAU*x) + .23*f.big))
        wrinkles = (np.maximum(0,folds)**22)*(.14 if mode=='knuckle' else .022)
        return Surface(.5+f.fine*.10-pores-wrinkles, f.mid*.042 + f.grit*.025 - pores*.11, pores*.50 + wrinkles + (hue+1)*.025)
    if mode=='iris':
        dx,dy=x-.5,y-.5
        r=np.hypot(dx,dy)
        a=np.arctan2(dy,dx)
        fibers=np.sin(a*69 + 2.8*np.sin(TAU*r*4)+f.fine*.9)
        pupil=1-fade(.185,.206,r)
        limbus=fade(.43,.492,r)
        return Surface(.55+fibers*.09, fibers*.12-pupil*.60-limbus*.18, np.maximum(pupil,limbus)*.92+f.big*.045)
    bend = (.095 if mode=='ponytail' else .045)*np.sin(TAU*y)
    streaks = .5+.5*np.cos(TAU*(72*(x+bend)+f.mid*.45))
    shade = f.noise(66,3)
    return Surface(.5+streaks*.21+shade*.22, (streaks-.5)*.09+shade*.087, streaks*.17+fade(.28,.7,shade)*.26)


def glass(f, mode):
    x,y=f.u,f.v
    area=f.big*.035 + f.mid*.016
    rough = .23 if mode=='frosted' else .045
    height=.45+f.fine*rough+f.grit*rough*.56
    accent=np.maximum(0,area)*1.4
    if mode=='wired':
        wire=np.maximum(np.exp(-(np.sin(np.pi*x*8)/.12)**2),np.exp(-(np.sin(np.pi*y*8)/.12)**2))
        height+=wire*.28
        accent+=wire*.93
        return Surface(height, area-wire*.23, accent, .59+.41*wire)
    if mode=='ribbed_glass':
        rib=(.5+.5*np.cos(TAU*x*19))**.80
        return Surface(height*.12+rib*.76, area+rib*.155, rib*.26)
    if mode=='optical':
        radius=np.hypot(x-.5,y-.5)
        rings=np.sin(TAU*radius*27)*.5+.5
        return Surface(height+rings*.20, area+rings*.038, rings*.105)
    if mode=='mirror':
        patina=fade(.28,.70,f.big*.76+f.mid*.42+f.fine*.2)
        return Surface(height-patina*.26, area-patina*.14, patina*.8)
    if mode=='pet':
        groove=(np.maximum(0,np.cos(TAU*y*5)))**12
        return Surface(height+groove*.32, area-groove*.04, groove*.13)
    return Surface(height, area, accent)


def paper(f, mode):
    fibre=f.noise(62,17)
    islands=fade(.27,.74,f.big*.70+f.mid*.43+f.fine*.17)
    height=.5+.11*(fibre*.53 + f.fine*.27 + f.grit*.20)
    accent=islands*(.37 if mode in ('kraft','photo','board') else .22)
    if mode=='folded_paper':
        fold=np.exp(-(np.sin(np.pi*3*f.u)/.056)**2)
        height+=fold*.53
        accent+=fold*.24
    return Surface(height, f.big*.035+fibre*.024+f.grit*.021, accent)


def weather(f, mode):
    x,y=f.u,f.v
    if mode=='dew':
        distance,_,hue=f.cells(10,13)
        radius=.13+.14*(hue+1)/2
        bead=np.sqrt(np.maximum(0,1-(distance/radius)**2))
        streak=fade(.46,.8, f.noise(36,3))*.18
        return Surface(bead+.22*streak, bead*.065+f.big*.045, bead*.26+streak, .12+bead*.85+streak)
    if mode=='rain':
        slash=(np.maximum(0,np.cos(TAU*(x*28-y*4)+f.mid*.35)))**15
        slash*=fade(.06,.75,f.noise(28,7))
        return Surface(slash+.12*f.fine, slash*.19, slash*.50, slash)
    if mode in ('liquid','water','oil'):
        dist,_,_=f.cells(5,5)
        ripple=np.cos(TAU*(dist*3 + f.big*.23))*np.exp(-dist*3)
        bands=np.sin(TAU*(3*y+f.mid*.25)+1.8*np.sin(TAU*3*x))
        return Surface(.48+ripple*.27+bands*.17, f.big*.061+ripple*.055, (.5+.5*bands)*(.67 if mode=='oil' else .12))
    if mode=='mist':
        fog=fade(-.54,.62,f.big+f.mid*.3+f.fine*.06)
        return Surface(f.big*0, f.mid*.05, fog*.35, fog*.75)
    if mode=='dust':
        dist,_,cell=f.cells(19,19)
        mote=(1-fade(.02,.115,dist))*fade(-.18,.7,cell)
        return Surface(mote, mote*.15, f.big*.13, mote)
    raise ValueError(mode)


def ageing(f, mode):
    x,y=f.u,f.v
    stain=f.big + f.mid*.34+f.fine*.14
    if mode=='tide':
        band=np.exp(-((stain-.16)/.10)**2)
        region=fade(.08,.34,stain)
        return Surface(.2+band*.31, f.fine*.05, band*.85, np.maximum(band,region*.31))
    if mode=='palmprint':
        def oval(cx,cy,rx,ry):
            q=((x-cx)/rx)**2+((y-cy)/ry)**2
            return 1-fade(.62,1.05,q+f.fine*.15)
        hand=oval(.5,.68,.20,.215)
        for cx,cy,rx,ry in [(.33,.36,.043,.18),(.44,.28,.047,.21),(.55,.24,.045,.21),(.65,.32,.043,.17),(.76,.57,.07,.13)]:
            hand=np.maximum(hand,oval(cx,cy,rx,ry))
        ridges=.53+.47*np.cos(TAU*(45*y+.7*np.sin(TAU*x*3)))
        mark=hand*(.3+.58*ridges)*fade(-.65,.10,stain+.26)
        return Surface(mark*.28, mark*-.09, mark, mark)
    if mode in ('mould','ink','chalk','ink_stroke'):
        sparse=fade(.13,.56,stain)
        granules=fade(-.21,.38,f.grit+f.fine*.32)
        if mode == 'chalk':
            sparse = np.zeros_like(x)
            for lower, upper, start in [(.08,.91,.75),(.25,.83,.64),(.41,.94,.78)]:
                slope = (x-lower)*.45
                stroke = np.exp(-((y-start+slope+.010*f.mid)/.013)**2)
                mask = fade(lower,lower+.045,x)*(1-fade(upper-.07,upper,x))
                sparse = np.maximum(sparse, stroke*mask*(.36+.64*granules))
        if mode == 'ink_stroke':
            t = np.clip((x-.09)/.83,0,1)
            curve = y - (.78-.55*t+.05*np.sin(np.pi*2*t))
            width = .031 * np.maximum(0, np.sin(np.pi*t))**.75
            sparse = (1-fade(width,width+.016,abs(curve)+f.fine*.007))*(.44+.56*granules)*(t>0)*(t<1)
        return Surface(sparse*.34+f.grit*.06, f.fine*.060, sparse*.60, sparse)
    raise ValueError(mode)


def illuminated(f, mode):
    x,y=f.u,f.v
    if mode in ('static','phosphor','projection'):
        scan=np.cos(TAU*90*y)*.5+.5
        scatter=f.grit*.13+f.fine*.075
        band=f.noise(3,53) if mode=='static' else f.big*.18
        return Surface(scan*.12, scatter + band*.16 - scan*.10, .12+scan*.23+np.maximum(band,0)*.22)
    if mode=='edge':
        width=np.minimum(np.minimum(x,1-x),np.minimum(y,1-y))
        glow=np.exp(-width*32)
        return Surface(glow*0, glow*.22+f.big*.066, glow*.55, glow)
    grime=fade(.13,.68,f.big*.7+f.mid*.39)
    return Surface(.46+f.grit*.06, f.big*.04+f.grit*.013-grime*.24, grime*.61)


PATTERNS = {mode: make for make, modes in [
    (masonry, 'brick slip tile small_tile raised_floor wet_seam paver roof'),
    (mineral, 'terrazzo gravel chipboard asphalt roughcast bitumen acoustic mortar limestone concrete plaster stone lime moss soil rubber_grit court foam cracked cracked_skin'),
    (wood, 'plywood paint_wood scuffed_wood planks'),
    (coating, 'coated_metal paint enamel lacquer carpaint plastic rubber phenolic pvc melamine polycarbonate glaze laminate phone leather'),
    (metal, 'machined galvanized brushed cast_metal foil brass'),
    (tread, 'tread tyre diamond expansion'), (painted_mark, 'marking hazard'),
    (fabric, 'cotton canvas linen quilt tricot pique ribbon twill pleat rib nylon'),
    (vegetation, 'grass bark leaf hedge needles litter petals bristles'),
    (anatomy, 'skin knuckle iris brow hair ponytail'),
    (glass, 'glass frosted wired lab_glass optical ribbed_glass mirror pet'),
    (paper, 'paper kraft board folded_paper photo'),
    (weather, 'water liquid dew rain oil mist dust'),
    (ageing, 'tide palmprint mould ink chalk ink_stroke'),
    (illuminated, 'static phosphor projection lamp edge'),
] for mode in modes.split()}
