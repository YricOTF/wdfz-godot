"""Fit the student computer geometry to the teacher's bench and access kiosk.

The instruments, tabletop and collision of the existing bench remain its own
geometry. This prop contains only the original monitor, stand, keyboard, mouse
and the final Workstation keycaps. A second GLB shares the individual keycaps
and USB rim with both access kiosks, in the local coordinates of terminal_data.

  blender -b --python-exit-code 1 -P tools/remodel/blender_teacher_computer.py -- [editable.blend]
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy

ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/'assets/campus/props/desk_computer.glb'
FURNITURE=ROOT/'assets/campus/architecture/furnishings.glb'
OUTPUT=ROOT/'assets/campus/props/teacher_computer.glb'


def take(source, detail=''):
    before=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(source))
    imported=set(bpy.data.objects)-before
    keep=[]
    for obj in imported:
        if obj.type!='MESH' or (detail and obj.name!='Workstation'): continue
        mesh=obj.data.copy()
        mesh.transform(obj.matrix_world)
        bm=bmesh.new();bm.from_mesh(mesh)
        # Blender world Z is game height and -Y is game depth. No polygon
        # from the pre-existing wide wooden desk, tower or felt dividers fits.
        def included(vertex):
            x,by,height=vertex.co; z=-by
            if detail=='slot': return .237<x<.255 and .354<height<.369 and .16<z<.17
            if detail: return abs(x)<.213 and .774<height<.785 and .01<z<.15
            return -.31<x<.31 and -.245<z<.17 and .747<height<1.24
        remove=[face for face in bm.faces if not all(included(v) for v in face.verts)]
        bmesh.ops.delete(bm,geom=remove,context='FACES')
        if bm.faces:
            for v in bm.verts:
                if detail=='kiosk':
                    x,by,height=v.co
                    depth=(-by-.075)*1.22
                    rise=.016+height-.7761
                    v.co=(x*1.13,-(.12-math.sin(.12)*rise+math.cos(.12)*depth),1.045+math.cos(.12)*rise+math.sin(.12)*depth)
                elif detail=='slot':
                    v.co.x+=.024
                    v.co.y-=.144
                    v.co.z+=.439
                else: v.co.z-=.75
            bm.to_mesh(mesh);mesh.update()
            part=bpy.data.objects.new(detail or 'Teacher '+obj.name,mesh)
            bpy.context.scene.collection.objects.link(part)
            keep.append(part)
        bm.free()
    for obj in imported: bpy.data.objects.remove(obj,do_unlink=True)
    return keep

def export(pieces,name,path):
    if not pieces: raise ValueError('Missing '+name+' components')
    bpy.ops.object.select_all(action='DESELECT')
    for obj in pieces: obj.select_set(True)
    bpy.context.view_layer.objects.active=pieces[0]
    bpy.ops.object.join()
    assembled=bpy.context.object
    assembled.name=name
    bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,export_animations=False,export_materials='EXPORT',export_yup=True)
    return assembled

if __name__=='__main__':
    bpy.ops.wm.read_factory_settings(use_empty=True)
    export(take(SOURCE)+take(FURNITURE,'Teacher keyboard caps'),'TeacherComputer',OUTPUT)
    controls=export(take(FURNITURE,'kiosk')+take(FURNITURE,'slot'),'TerminalControls',OUTPUT.with_name('terminal_controls.glb'))
    controls.location.x=.59
    if '--' in sys.argv and sys.argv.index('--')+1<len(sys.argv):
        bpy.ops.file.pack_all()
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.wm.save_as_mainfile(filepath=str(Path(sys.argv[sys.argv.index('--')+1]).resolve()),compress=True)
