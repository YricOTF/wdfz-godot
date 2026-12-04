"""Blender finish for the eight V01 wrist rigs. Called by first_person_hands.py.

The single continuous palm/finger surface is smoothed before splitting copies at
UV seams. glTF skeletons, weights, actions, nails and sewn cuffs stay in their
original index order. Run independently with blender -b --python-exit-code 1
-P tools/remodel/blender_hand_surface.py -- <generated glb> ...
"""
import json
import struct
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

import bmesh
import bpy
import numpy as np

TAG = 'WDFZ-Blender-hand-surface-v1'

def finish(path):
    original=path.read_bytes()
    n=struct.unpack_from('<I',original,12)[0]
    doc=json.loads(original[20:20+n]); data=bytearray(original[28+n:])
    if doc['asset'].get('extras',{}).get('surfaceFinish')==TAG: return
    skin=next(p for p in doc['meshes'][0]['primitives'] if doc['materials'][p['material']]['name']=='Hand skin')
    def array(index):
        a=doc['accessors'][index]; v=doc['bufferViews'][a['bufferView']]
        dim={'SCALAR':1,'VEC3':3}[a['type']]
        dtype={5126:'<f4',5123:'<u2'}[a['componentType']]
        return np.frombuffer(data,dtype=dtype,count=a['count']*dim,offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,dim)
    positions=array(skin['attributes']['POSITION'])
    faces=array(skin['indices']).reshape(-1,3)
    _,indices,mapping=np.unique(np.round(positions,7),axis=0,return_index=True,return_inverse=True)
    vertices=positions[indices].copy()
    mesh=bpy.data.meshes.new(path.stem+'_skin')
    mesh.from_pydata(vertices.tolist(),[],mapping[faces].tolist())
    mesh.update()
    bm=bmesh.new();bm.from_mesh(mesh);bm.verts.ensure_lookup_table()
    # Preserve the cuff boundary and the thin outer edge of every fingertip.
    # A submillimetre smoothing pass eases the residual triangulation of the
    # knuckles without rounding off the nail plate or changing finger length.
    moving=[v for v in bm.verts if not v.is_boundary and v.co.y>-.035]
    bmesh.ops.smooth_vert(bm,verts=moving,factor=.20,use_axis_x=True,use_axis_y=True,use_axis_z=True)
    for v in moving:
        delta=np.asarray(v.co)-vertices[v.index]
        length=np.linalg.norm(delta)
        cap=.000095 if v.co.y>.14 else .00028
        if length>cap: v.co=vertices[v.index]+delta*(cap/length)
    bm.to_mesh(mesh);bm.free()
    mesh.polygons.foreach_set('use_smooth',np.ones(len(mesh.polygons),dtype=bool))
    mesh.update()
    joints=doc['skins'][0]['joints']
    new_points=np.empty(len(mesh.vertices)*3,dtype=np.float32)
    normals=np.empty_like(new_points)
    mesh.vertices.foreach_get('co',new_points)
    mesh.vertices.foreach_get('normal',normals)
    new_points=new_points.reshape(-1,3)
    displacement=np.linalg.norm(new_points-vertices,axis=1)
    positions[:]=new_points[mapping]
    array(skin['attributes']['NORMAL'])[:]=normals.reshape(-1,3)[mapping]
    acc=doc['accessors'][skin['attributes']['POSITION']]
    acc['min']=positions.min(0).tolist();acc['max']=positions.max(0).tolist()
    doc['asset']['extras']={'surfaceFinish':TAG,'blenderVersion':bpy.app.version_string,
        'palmVertices':len(mesh.vertices),'skinTriangles':len(faces),'joints':len(joints),
        'smoothedVertices':int(np.count_nonzero(displacement>1e-7)),
        'maxDisplacementMm':round(float(displacement.max()*1000),4)}
    encoded=json.dumps(doc,separators=(',',':')).encode();encoded+=b' '*(-len(encoded)%4)
    out=(struct.pack('<4sIII4s',b'glTF',2,28+len(encoded)+len(data),len(encoded),b'JSON')
         +encoded+struct.pack('<I4s',len(data),b'BIN\0')+data)
    with NamedTemporaryFile(dir=path.parent,delete=False) as temp:
        temp.write(out)
    Path(temp.name).replace(path)
    print(path.name,json.dumps(doc['asset']['extras'],separators=(',',':')))
    bpy.data.meshes.remove(mesh)

if __name__=='__main__':
    for name in sys.argv[sys.argv.index('--')+1:]:
        finish(Path(name))
