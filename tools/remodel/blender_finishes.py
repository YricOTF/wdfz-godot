"""Build the editable PBR material library used to preview the campus in Blender.

blender -b --python-exit-code 1 -P tools/remodel/blender_finishes.py -- Finishes.blend
"""
import csv
from pathlib import Path
import sys

import bpy

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def blender_materials():
    with (HERE/'reference_surfaces.csv').open() as f:
        return {row['id']:row for row in csv.DictReader(f)}


def preview_material(name, rows, packs):
    m=bpy.data.materials.get(name) or bpy.data.materials.new(name=name)
    if m.use_nodes: return m
    m.use_nodes=True
    p=m.node_tree.nodes.get('Principled BSDF')
    code=name.removeprefix('WDFZ_SLOT_').removesuffix('_blade')
    row=rows.get(code)
    if row is None:
        if name.startswith('wdfz_live:'):
            p.inputs['Emission Color'].default_value=(.76,.84,.8,1)
            p.inputs['Emission Strength'].default_value=.85
        else:
            vertex=m.node_tree.nodes.new('ShaderNodeVertexColor');vertex.layer_name='COLOR_0'
            m.node_tree.links.new(vertex.outputs['Color'],p.inputs['Base Color'])
        return m
    p.inputs['Roughness'].default_value=float(row['roughness'])
    p.inputs['Metallic'].default_value=float(row['metallic'])
    p.inputs['Alpha'].default_value=float(row['opacity'])
    if packs:
        texdir=ROOT/'assets/campus/finishes/maps'
        def image_texture(suffix, noncolor=False):
            path=texdir/(code+suffix+'.png')
            if not path.is_file(): return None
            node=m.node_tree.nodes.new('ShaderNodeTexImage')
            node.image=bpy.data.images.load(str(path),check_existing=True)
            if noncolor:node.image.colorspace_settings.name='Non-Color'
            return node
        paint=image_texture('_detail') or image_texture('')
        m.node_tree.links.new(paint.outputs['Color'],p.inputs['Base Color'])
        if float(row['emission']) > 0:
            p.inputs['Emission Strength'].default_value=float(row['emission'])
            m.node_tree.links.new(paint.outputs['Color'],p.inputs['Emission Color'])
        if not name.endswith('_blade') and (float(row['opacity'])<1 or row['pattern'] in ('leaf','hedge','petals','needles')):
            mix=m.node_tree.nodes.new('ShaderNodeMath')
            mix.operation='MULTIPLY'
            mix.inputs[1].default_value=float(row['opacity'])
            m.node_tree.links.new(paint.outputs['Alpha'],mix.inputs[0])
            m.node_tree.links.new(mix.outputs[0],p.inputs['Alpha'])
        relief=image_texture('_normal', True)
        if relief:
            bump=m.node_tree.nodes.new('ShaderNodeNormalMap')
            m.node_tree.links.new(relief.outputs['Color'],bump.inputs['Color'])
            m.node_tree.links.new(bump.outputs['Normal'],p.inputs['Normal'])
        orm=image_texture('_orm',True)
        if orm:
            channels=m.node_tree.nodes.new('ShaderNodeSeparateColor')
            m.node_tree.links.new(orm.outputs['Color'],channels.inputs['Color'])
            m.node_tree.links.new(channels.outputs['Green'],p.inputs['Roughness'])
            if float(row['metallic'])>0:
                m.node_tree.links.new(channels.outputs['Blue'],p.inputs['Metallic'])
            shaded=m.node_tree.nodes.new('ShaderNodeMixRGB')
            shaded.blend_type='MULTIPLY'
            shaded.inputs[0].default_value=.44
            m.node_tree.links.new(paint.outputs['Color'],shaded.inputs[1])
            m.node_tree.links.new(channels.outputs['Red'],shaded.inputs[2])
            m.node_tree.links.new(shaded.outputs[0],p.inputs['Base Color'])
    return m


def save_library(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system='METRIC'
    rows=blender_materials()
    sheets={}
    for code,data in rows.items():
        group=code[0]
        if group not in sheets:
            shelf=bpy.data.collections.new(group)
            bpy.context.scene.collection.children.link(shelf)
            sheets[group]=shelf
        mat=preview_material('WDFZ_SLOT_'+code,rows,True)
        mat.asset_mark()
        mat.asset_data.description=data['name']
        mat.asset_data.tags.new(group)
        mat['review_id']=code
        mat['repeat_metres']=float(data['span_m'])
        mat['relief_mm']=float(data['relief_mm'])
        name=code+' '+data['name']
        # Bevelled boards are large enough to see the height field grazing the
        # edge and the transmission of the glass stock from either side.
        bpy.ops.mesh.primitive_cube_add(size=1)
        obj=bpy.context.object
        obj.name=name
        obj.dimensions=(.72,.71,.065)
        bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
        bevel=obj.modifiers.new('Specimen edges','BEVEL')
        bevel.width=.017
        bevel.segments=3
        obj.modifiers.new('Face normals','WEIGHTED_NORMAL')
        obj.data.materials.append(mat)
        i=int(code[1:])-1; n=ord(group)-ord('A')
        obj.location=((n%5)*3.2+(i%3)*.80,-(n//5)*3.1-(i//3)*.80,0)
        for col in list(obj.users_collection):col.objects.unlink(obj)
        sheets[group].objects.link(obj)
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active=None
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.file.pack_all()
    path.parent.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(path.resolve()),compress=True)
    print('Packed',len(rows),'editable Blender materials in',path)


if __name__=='__main__':
    save_library(Path(sys.argv[sys.argv.index('--')+1]))
