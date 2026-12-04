"""Finish the campus' metre-scale geometry in Blender and preserve its Godot surface slots.

Invoked by campus_architecture.py. To keep an editable studio file:
blender -b -t 2 --python-exit-code 1 -P tools/remodel/blender_campus.py -- RAW_DIR GAME_DIR --blend path.blend
"""
import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from blender_finishes import blender_materials, preview_material
from blender_campus_io import make_object, new_document, pack_arrays, pack_object, read_glb, read_primitive

FAMILIES = ('courtyard', 'gallery', 'orange_walk', 'furnishings')
# Radii are metres. Thin sheet material, pressed stainless and wood need
# different highlights at the player's normal viewing distance.
BEVELS = {
    'A01': .0018, 'A02': .0012, 'A03': .0045, 'A07': .0026,
    'C08': .0023, 'F01': .0020, 'F03': .0018, 'F06': .0031, 'F07': .0022,
    'F08': .0011, 'G04': .00085, 'G05': .0012, 'G07': .0016, 'Q01': .0017,
}
FOLIAGE = {'E03_blade','E04_blade','E09_blade','E08'}
DRESSED = {'F09','G01','G02','G03','G06','G09','Q04','Q09','E02','E05_blade','L03'}


def leaf_surfaces(arrays, code, low=False):
    """Loft each original leaf from its actual root, tip, camber and left edge."""
    positions, _, uv, colors, triangles = arrays
    fans = triangles.reshape(-1, 8, 3)
    if not np.allclose(positions[fans[:, :, 0]], positions[fans[:, :1, 0]], atol=1e-6, rtol=0):
        raise ValueError(f'{code}: expected the original eight-face leaf fans')
    p_out, uv_out, c_out, tri_out = [], [], [], []
    stations = 3 if low else (7 if code == 'E09_blade' else 8)
    for i, fan in enumerate(fans):
        mid = positions[fan[0,0]]
        edge_ids = fan[:,2]
        edges = positions[edge_ids]
        start, tip = edges[0], edges[4]
        axis = tip-start
        half_width = (edges[2]-edges[6])*.50
        ridge = mid - (tip+start)*.5
        edge_mid = (edges[2]+edges[6])*.50
        crest = np.linalg.norm(ridge)
        along = axis / max(1e-8,np.linalg.norm(axis))
        cross = half_width / max(1e-8,np.linalg.norm(half_width))
        up = np.cross(along,cross)
        if np.dot(up,ridge) < 0: up *= -1
        lean = ((i*73)%19-9)/9
        ucenter = uv[fan[0,0],0]
        amplitude = abs(uv[edge_ids[2],0]-uv[edge_ids[6],0])*.5
        tint = colors[fan[0,0]]
        offset = len(p_out)
        p_out.append(start);uv_out.append(uv[edge_ids[0]]);c_out.append(tint)
        rows = []
        for j in range(1,stations):
            t = j/stations
            s = math.sin(math.pi*t)
            center = start + axis*t + ridge*s + half_width*(lean*.10*math.sin(2*math.pi*t)*s)
            spread = s**(.83 if code in ('E03_blade','E08') else .68) * (1.03-.13*t)
            if code == 'E09_blade': spread *= .48+.90*t
            row = []
            for side in (-1,0,1):
                # Slightly convex, irregular lips flank a continuous midrib. Inspect
                # either side of a blade around a torch instead of a flat picture.
                asym = 1+side*lean*.075*math.sin(2*math.pi*t)
                pt = center + half_width * side * spread * asym
                if side:
                    pt += up*((np.dot(edge_mid-mid,up)*.48-.17*crest)*s)
                    pt += up*(.0048*side*lean*math.sin(math.pi*t*3.0)*s)
                row.append(len(p_out))
                p_out.append(pt);c_out.append(tint)
                uv_out.append((ucenter+side*amplitude*spread,uv[edge_ids[0],1]*(1-t)+uv[edge_ids[4],1]*t))
            rows.append(row)
        end = len(p_out)
        p_out.append(tip);uv_out.append(uv[edge_ids[4]]);c_out.append(tint)
        for col in range(2):
            tri_out.append((offset, rows[0][col], rows[0][col+1]))
            for a,b in zip(rows,rows[1:]):
                tri_out.extend(((a[col],b[col],b[col+1]),(a[col],b[col+1],a[col+1])))
            tri_out.append((rows[-1][col],end,rows[-1][col+1]))
        tri = np.asarray(tri_out[-(len(rows)-1)*4-4:])
        p = np.asarray(p_out[offset:])
        geom = p[tri[0]-offset]
        old = positions[fan[0]]
        if np.dot(np.cross(geom[1]-geom[0],geom[2]-geom[0]),
                  np.cross(old[1]-old[0],old[2]-old[0])) < 0:
            for k in range(len(tri_out)-len(tri),len(tri_out)):
                t = tri_out[k];tri_out[k]=(t[0],t[2],t[1])
    positions = np.asarray(p_out)
    triangles = np.asarray(tri_out,dtype=np.int32)
    normals = np.zeros_like(positions)
    corner = positions[triangles]
    area = np.cross(corner[:,1]-corner[:,0],corner[:,2]-corner[:,0])
    for j in range(3): np.add.at(normals,triangles[:,j],area)
    normals /= np.maximum(1e-12,np.linalg.norm(normals,axis=1,keepdims=True))
    return positions,normals,np.asarray(uv_out),np.asarray(c_out,dtype=np.uint8),triangles


def edge_finish(obj, radius, is_draped, segments):
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.00001)
    for f in bm.faces: f.smooth=True
    bevelled=0
    if radius:
        edges=[e for e in bm.edges if e.is_manifold and e.is_convex and e.calc_length()>radius*6
               and e.calc_face_angle(0)>math.radians(52)]
        if edges:
            bmesh.ops.bevel(bm,geom=edges,offset=radius,segments=segments,profile=.50,
                            affect='EDGES',clamp_overlap=True,material=-1)
            bevelled=len(edges)
    for e in bm.edges:
        e.smooth = e.is_manifold and e.calc_face_angle(0)<math.radians(64 if is_draped else 49)
    bm.to_mesh(mesh);bm.free()
    mesh.update()
    if not is_draped:
        # Broad planes keep their own reflection while the small, real bevel
        # contributes a narrow highlight along a desk, brick or sink lip.
        mod=obj.modifiers.new('Edge highlights','WEIGHTED_NORMAL')
        mod.keep_sharp=True
        mod.weight=48
    return bevelled


def finish_file(raw, destination, rows, archive, low=False):
    doc, buffer = read_glb(raw)
    if doc.get('extras',{}).get('wdfz_blender_campus'):
        raise ValueError(f'{raw.name} is already finished; rebuild its raw metric source first')
    out = new_document(doc)
    out.doc['asset']['generator']='WDFZ | Blender '+bpy.app.version_string+' | metric campus'
    out.doc.setdefault('extras',{})['wdfz_blender_campus']=1
    collection=bpy.data.collections.new(destination.stem)
    bpy.context.scene.collection.children.link(collection)
    material_bank=[preview_material(m['name'],rows,archive) for m in doc['materials']]
    edges=blades=0
    for mi, source in enumerate(doc['meshes']):
        holder=bpy.data.objects.new(source['name'],None)
        collection.objects.link(holder)
        out.doc['meshes'][mi]['primitives']=[]
        for prim in source['primitives']:
            slot=prim['material']
            name=doc['materials'][slot]['name']
            key=name.removeprefix('WDFZ_SLOT_')
            arrays=read_primitive(doc,buffer,prim)
            plant=source['name'].startswith('Planting') and key in FOLIAGE
            if plant:
                blades+=len(arrays[-1])//8
                arrays=leaf_surfaces(arrays,key,low)
            model=make_object(source['name']+' · '+name,*arrays,material_bank[slot],collection)
            model.parent=holder
            radius=0 if low else BEVELS.get(key,0)
            drape=key in DRESSED
            if plant:
                primitive=pack_object(model,out,slot)
            elif radius or drape:
                edges+=edge_finish(model,radius,drape,2 if raw.stem=='furnishings' else 1)
                primitive=pack_object(model,out,slot)
            else:
                primitive=pack_arrays(out,*arrays,slot)
            out.doc['meshes'][mi]['primitives'].append(primitive)
    out.save(destination)
    print('Blender campus',destination.name,'rounded edges',edges,'lofted leaves and petals',blades,flush=True)
    if low:
        # Keep only the full-detail meshes in the editable collection. The game
        # independently selects one finished exterior file when loading a tier.
        for obj in list(collection.objects): bpy.data.objects.remove(obj,do_unlink=True)
        bpy.data.collections.remove(collection)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('sources',type=Path)
    parser.add_argument('destination',type=Path)
    parser.add_argument('--blend',type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system='METRIC'
    args.destination.mkdir(parents=True,exist_ok=True)
    rows=blender_materials()
    for name in FAMILIES:
        finish_file(args.sources/(name+'.glb'), args.destination/(name+'.glb'), rows, bool(args.blend))
    finish_file(args.sources/'courtyard.glb',args.destination/'courtyard_low.glb',rows,bool(args.blend),True)
    if args.blend:
        args.blend.parent.mkdir(parents=True,exist_ok=True)
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.file.pack_all()
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()),compress=True)

if __name__=='__main__':main()
