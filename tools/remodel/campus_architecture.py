#!/usr/bin/env python3
"""Bake original campus architecture from the game's own layout, in metres.

Run with Python, NumPy, Pillow and Blender 4.3 or later.
"""
import argparse
import json
from math import atan2, cos, pi, sin, tau
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from campus_mesh import Part, save
from campus_furniture import furniture
from campus_reference_details import badminton, brick_return, coping_tiles, lamp_shades, planted_margins, road_joint

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / 'assets/campus/architecture'
LAYOUT = ROOT / 'assets/campus/layout'
CREAM, LIMESTONE, JOINT, PEACH = 'f6e7cf', 'c9bba8', 'a68e7c', 'e3a28c'
PORTICO_PROJECTION = 3.13
PORTICO_PIER_X = 3.26
RED, OXIDE, TILE, BRONZE = 'b65033', '84402e', 'cb6944', '675343'


def pavers():
    rng = np.random.default_rng(725)
    size = 384
    y, x = np.indices((size, size))
    tile = 48
    field = rng.normal(0, 3.6, (size, size)) + rng.normal(182, 6, (8, 8))[y//tile, x//tile]
    edge = np.minimum(x % tile, y % tile)
    field -= np.where(edge < 2, 50, np.where(edge == 2, -8, 0))
    rgb = np.clip(field[:, :, None] + [6, 4, 1], 0, 255).astype('uint8')
    Image.fromarray(rgb).save(DEST / 'pavers.png', optimize=True)


def footprint(obj):
    scale = 2/9
    return tuple(obj[k]*scale for k in ('x', 'y', 'w', 'h'))


def entrance_frame(obj):
    nx, nz = {'n': (0, -1), 's': (0, 1), 'w': (-1, 0), 'e': (1, 0)}[obj['door'] or 's']
    hint = obj['door_world']
    origin = np.array(((hint['x']-26*nx)/9, 0, (hint['y']-26*nz)/9))
    axes = np.array(((nz, 0, -nx), (0, 1, 0), (nx, 0, nz)))
    return origin, axes


def arch(part, x, z, radii, spring, thickness, depth, tint, stones=25):
    """Solid elliptical voussoirs; a player can walk through the actual opening."""
    rx, ry = radii
    for i in range(stones):
        a, b = pi*i/stones, pi*(i+1)/stones
        face = []
        for r, t in [(0,a), (thickness,a), (thickness,b), (0,b)]:
            face.append(np.array((x+(rx+r)*cos(t), spring+(ry+r)*sin(t), z)))
        back = [v-(0,0,depth) for v in face]
        shade = tint[i % len(tint)]
        part.face(face, shade)
        part.face(back[::-1], shade)
        for j in range(4):
            k = (j+1) % 4
            part.face([face[j],back[j],back[k],face[k]], shade)


def facade(name, obj, link_gaps):
    p = Part(finishes={CREAM:'A07', LIMESTONE:'A03', PEACH:'A02',
                       'ecdbc3':'A03','f3e4ce':'A03','84918d':'C09'})
    x,z,w,d = footprint(obj)
    cx, front = x+w/2, z+d
    dorm = name.startswith('dorm')
    rise = 3 if dorm else 3.2
    floors = 6 if dorm else 5
    if name == 'canteen':
        floors, rise = 2, 4.3
    # Thin courses sit on the floor slabs, above the glazed and walk-through bays.
    for level in range(1, floors+1):
        y = rise*level-.12
        for zz in (z-.05,front+.05):
            p.block((cx,y,zz), (w+.24,.16,.18), CREAM)
            p.block((cx,y-.12,zz), (w+.12,.055,.13), LIMESTONE)
        for xx in (x-.05,x+w+.05):
            p.block((xx,y,z+d/2), (.18,.16,d+.24), CREAM)
    # The accessible teaching roof has an open parapet on the gallery side.
    crown = floors*rise + (.42 if dorm else (.14 if name=='canteen' else 1.17))
    for zz in ([front+.10] if name=='teach' else [z-.10,front+.10]):
        p.block((cx,crown,zz),(w+.55,.19,.34),CREAM)
        p.block((cx,crown+.11,zz),(w+.66,.05,.39),'84918d')
    for xx in (x-.1,x+w+.1):
        p.block((xx,crown,z+d/2),(.30,.19,d+.48),CREAM)
    if name in ('lab','admin'):
        # The entry trim is built in its doorway frame so it follows the mesh and collision port.
        origin, axes = entrance_frame(obj)
        first = len(p.vertices)
        spring = 1.32
        face = PORTICO_PROJECTION
        for side in (-1,1):
            xx = side*PORTICO_PIER_X
            p.block((xx,spring/2,face-.12),(.42,spring,.30),CREAM)
            p.block((xx,.22,face-.10),(.54,.44,.38),LIMESTONE)
            p.block((xx,spring-.02,face-.10),(.56,.13,.41),CREAM)
            p.block((xx,3.20,face/2),(.27,.20,face),LIMESTONE)
            for offset in (4.18, 4.46):
                p.block((side*offset,1.44,.03),(.16,2.88,.22),PEACH)
        arch(p,0,face,(3.06,2.22),spring,.40,.36,[CREAM,'ecdbc3','f3e4ce'])
        arch(p,0,face+.04,(2.98,2.14),spring,.09,.24,[LIMESTONE])
        arch(p,0,face+.02,(3.46,2.62),spring,.09,.32,[LIMESTONE])
        p.block((0,spring+2.49,face+.025),(.32,.39,.39),CREAM)
        for side in (-1,1):
            brick_return(p,side*(PORTICO_PIER_X+.04),face+.10,(side,0,0))
        p.vertices[first:] = [origin+v@axes for v in p.vertices[first:]]
        p.normals[first:] = [v@axes for v in p.normals[first:]]
        # Keep the gallery posts beside the south wall and clear of level-two links.
        projection = front+1.53
        for k in range(1,round(w/4.2)):
            xx = x+k*w/round(w/4.2)
            if any(lo-.5 < xx < hi+.5 for lo,hi in link_gaps): continue
            p.block((xx,(rise+rise*floors)/2,projection-.15),(.31,rise*(floors-1),.32),PEACH)
            for level in range(2,floors+1):
                p.block((xx,rise*level-.25,projection-.15),(.42,.18,.41),CREAM)
    return p


def bridge(orange):
    p = Part(finishes={PEACH:'A05', CREAM:'A07', LIMESTONE:'A03',
                       TILE:'C08', '465357':'Q01','5b5c59':'Q01','b8ada1':'A08'})
    deck, lamps = Part(finish='B05'), Part()
    # Both game bridges use the same 5 x 24 m deck. The two ends remain open.
    p.block((0,-.085,0), (5,.17,24), 'b8ada1')
    deck.floor(-2.5,-12,2.5,12,.004,'fcf8ef')
    for x in (-1.80,1.80):
        p.floor(x-.055,-12,x+.055,12,.009,'ab7763')
    if not orange:
        for z in (-8,-4,0,4,8):
            p.floor(-2.45,z-.055,2.45,z+.055,.009,'ab7763')
    side_color = RED if orange else PEACH
    metal = OXIDE if orange else '465357'
    for side in (-1,1):
        x = side*2.39
        for y,h,w,c in ((.10,.20,.19,side_color),(.22,.075,.09,metal),(.83,.055,.08,metal),
                        (1.08,.075,.12,side_color if orange else '5b5c59')):
            p.block((x,y,0),(w,h,24),c)
        for z in np.arange(-11.75,12,.50):
            p.block((x,.53,z),(.042,.59,.042),metal)
        for z in np.linspace(-11.87,11.87,9):
            p.block((x,.10,z),(.31,.2,.31),OXIDE if orange else LIMESTONE)
            p.block((x,1.50,z),(.19 if orange else .33,2.95,.20 if orange else .36),side_color)
            p.block((x,2.80,z),(.31,.18,.33),side_color if orange else CREAM)
        p.block((x,2.91,0),(.26,.20,24),side_color)
    if orange:
        # Pitched roof visible from underneath; purlins and triangular bracing carry it.
        for side in (-1,1):
            a,b = np.array((0,3.96,0)),np.array((side*2.61,2.99,0))
            run = (b-a)/np.linalg.norm(b-a)
            axis = np.array((0,0,side))
            p.block((a+b)/2,(np.linalg.norm(b-a),.115,24.12),TILE,[run,np.cross(axis,run),axis])
            for k in range(1,7):
                u = k/7
                p.block((side*2.58*u,3.86-.96*u,0),(.065,.11,24),OXIDE)
            coping_tiles(p,side)
        for z in np.linspace(-11.87,11.87,9):
            p.block((0,2.96,z),(4.91,.16,.18),RED)
            for side in (-1,1):
                p.beam((side*2.47,2.96,z),(0,3.91,z),.17,.16,RED)
                p.beam((side*1.58,2.99,z),(side*.78,3.57,z),.10,.12,OXIDE)
                p.beam((side*2.36,2.43,z),(side*1.86,2.93,z),.11,.12,RED)
            p.block((0,3.42,z),(.13,.91,.13),OXIDE)
        p.block((0,4.01,0),(.19,.10,24.16),RED)
    else:
        p.block((0,3.11,0),(5.24,.22,24.1),CREAM)
        for z in np.linspace(-11.87,11.87,9):
            p.block((0,2.92,z),(4.95,.17,.32),LIMESTONE)
    for z in (-8,0,8):
        if orange: p.block((0,2.85,z),(.48,.12,.20),BRONZE)
        lamps.block((0,2.82 if orange else 2.97,z),(.43,.035,.17),'eee5c8')
    return {'Frame':p,'Paving':deck,'CeilingLights':lamps}


def courts(obj):
    p = Part(finishes={'f2edda':'D08','517e68':'D06','b56e5a':'D06'})
    x,z,w,d = footprint(obj)
    # Gameplay hoops face across the longer dimension of each court.
    cx,cz = x+w/2,z+d/2
    length, width = max(w,d), min(w,d)
    def point(u,v,y):
        return (cx+u,y,cz+v) if w>=d else (cx-v,y,cz+u)
    def panel(u0,v0,u1,v1,y,tint):
        p.face([point(u0,v0,y),point(u0,v1,y),point(u1,v1,y),point(u1,v0,y)],tint)
    white='f2edda'
    def stripe(u0,v0,u1,v1):
        panel(u0,v0,u1,v1,.111,white)
    def ring(u,v,r,a,b):
        for a0,a1 in zip(np.linspace(a,b,45)[:-1],np.linspace(a,b,45)[1:]):
            p.face([point(u+(r+e)*cos(t),v+(r+e)*sin(t),.113) for e,t in
                    ((0,a0),(0,a1),(.075,a1),(.075,a0))],white)
    panel(-length/2,-width/2,length/2,width/2,.101,'517e68')
    end, edge = length/2-.32,width/2-.32
    key = min(5.2,end*.48)
    half = min(2.12,edge*.41)
    for side in (-1,1):
        lo,hi=sorted((side*end,side*(end-key)))
        panel(lo,-half,hi,half,.106,'b56e5a')
        stripe(lo,-half,hi,-half+.077)
        stripe(lo,half-.077,hi,half)
        stripe(side*(end-key)-.038,-half,side*(end-key)+.038,half)
        ring(side*(end-key),0,half,0,tau)
        start = -pi/2 if side<0 else pi/2
        ring(side*(end-.68),0,min(edge*.80,key*1.05),start,start+pi)
        stripe(-end,side*edge-.04,end,side*edge+.04)
        stripe(side*end-.04,-edge,side*end+.04,edge)
    stripe(-.04,-edge,.04,edge)
    ring(0,0,min(1.65,half),0,tau)
    return p


def collision_scene(objects):
    data = ['[gd_scene format=3]', '', '[sub_resource type="BoxShape3D" id="PorticoPier"]',
            'size = Vector3(0.54, 1.39, 0.40)', '', '[node name="Courtyard" type="Node3D"]', '']
    for host in ('lab','admin'):
        origin, axes = entrance_frame(objects[host])
        for side in (-1,1):
            xx, _, zz = origin + np.array((side*PORTICO_PIER_X, 0, PORTICO_PROJECTION-.10))@axes
            data += [f'[node name="{host}Pier{"Left" if side<0 else "Right"}" type="CollisionShape3D" parent="."]',
                     f'position = Vector3({xx:.5f}, 0.695, {zz:.5f})',
                     f'rotation = Vector3(0, {atan2(axes[2,0], axes[2,2]):.8f}, 0)',
                     'shape = SubResource("PorticoPier")', '']
    (DEST/'courtyard_collision.tscn').write_text('\n'.join(data))


def main(blend=None):
    DEST.mkdir(exist_ok=True)
    pavers()
    outdoor = json.loads((LAYOUT/'out.json').read_text())
    objects = {o['id']:o for o in outdoor['objects']}
    link_gaps = [(x,x+w) for x,_,w,_ in (footprint(objects[k]) for k in ('c1','c2','c3'))]
    parts = {}
    for host in ('teach','lab','admin','dormN','dormS','canteen'):
        part = facade(host, objects[host], link_gaps)
        if footprint(objects[host])[1] >= outdoor['terrace']['edge_z']:
            rise = np.array((0, outdoor['terrace']['height'], 0))
            part.vertices = [v + rise for v in part.vertices]
        parts[host+'Trim'] = part
    parts.update({key:courts(objects[key]) for key in ('courtA','courtB','courtC','court2','courtEast')})
    x, _, z = entrance_frame(objects['teach'])[0]
    plaza, inlay = Part(finish='D01'), Part()
    left,right,front,back=x-6.4,x+6.4,z-9.3,z-.15
    plaza.floor(left,front,right,back,.034,'f8f8ef')
    for xx in np.arange(left+2,right-1.8,4):
        inlay.floor(xx-.07,front,xx+.07,back,.042,'b47e6a')
    for zz in (front+.55,back-.55):
        inlay.floor(left,zz-.065,right,zz+.065,.042,'b47e6a')
    parts.update(TeachingForecourt=plaza, TerracottaInsets=inlay)
    for key in ('bad2','bad3'):
        parts[key]=badminton(objects[key], footprint)
    parts.update(planted_margins(outdoor['terrace']))
    parts['WalkwayLampHoods']=lamp_shades(outdoor['terrace'])
    parts['NorthDriveJoint']=road_joint(122,45,7.9,.010)
    collision_scene(objects)
    build = ROOT/'build'
    build.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=build) as work:
        raw, finished = Path(work)/'raw', Path(work)/'finished'
        raw.mkdir()
        save(raw/'courtyard.glb',parts)
        save(raw/'gallery.glb',bridge(False))
        save(raw/'orange_walk.glb',bridge(True))
        save(raw/'furnishings.glb',furniture())
        script = Path(__file__).with_name('blender_campus.py')
        command = ['blender','-b','-t','2','--python-exit-code','1','-P',str(script),'--',str(raw),str(finished)]
        if blend: command += ['--blend', str(blend)]
        subprocess.run(command,check=True)
        for model in finished.glob('*.glb'):
            model.replace(DEST/model.name)


if __name__=='__main__':
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument('--blend', type=Path, help='Also save the editable, packed campus Blender scene')
    main(arguments.parse_args().blend)
