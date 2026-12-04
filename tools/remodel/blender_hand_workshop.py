"""Create an editable, self-contained reference hand project from the final rigs.

  godot --headless --path . --script tools/remodel/first_person_motion_samples.gd -- /tmp/hand_motion.json
  blender -b --python-exit-code 1 -P tools/remodel/blender_hand_workshop.py -- /tmp/hand_motion.json /path/to/first_person_hands.blend

The finger poses stay available as individual actions. Full wrist, elbow and finger
performances are sampled from the actual Godot animation and converted into the
imported Blender armature's native bone axes for the Action Editor.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

RIG_ROOT = Path(__file__).resolve().parents[2] / 'assets/campus/hands/articulated'
CHARACTERS = {'lin':'林澈', 'shen':'沈墨', 'qiao':'乔禾', 'xu':'许棠'}
CONVERT = Matrix.Rotation(math.pi/2,4,'X')
FPS = 24


def blender_space(values):
    source = Matrix((values[:4],values[4:8],values[8:12],(0,0,0,1)))
    return CONVERT @ source @ CONVERT.inverted()


def detail_material(skin, role):
    nodes = skin.node_tree.nodes
    links = skin.node_tree.links
    shader = next(n for n in nodes if n.type=='BSDF_PRINCIPLED')
    for kind, label in [('normal','Palm folds and knuckles'),('roughness','Skin roughness')]:
        image = bpy.data.images.load(str(RIG_ROOT/'skin_detail'/f'{role}_{kind}.png'),check_existing=True)
        image.colorspace_settings.name = 'Non-Color'
        node = nodes.new('ShaderNodeTexImage')
        node.label = label
        node.image = image
        node.location = (-600,-220 if kind=='normal' else -480)
        if kind=='normal':
            normal = nodes.new('ShaderNodeNormalMap')
            normal.location = (-290,-220)
            normal.inputs['Strength'].default_value = .8
            links.new(node.outputs['Color'],normal.inputs['Color'])
            links.new(normal.outputs['Normal'],shader.inputs['Normal'])
        else:
            links.new(node.outputs['Color'],shader.inputs['Roughness'])
    # Solid/texture viewport mode opens on the character's actual skin pigment.
    socket = shader.inputs['Base Color']
    if socket.is_linked: nodes.active = socket.links[0].from_node


def add_motion(arm, prefix, side, rest_data, performance):
    source = performance['frames'].get(side)
    if not source: return
    source_names = list(rest_data)
    bones = [arm.data.bones[name] for name in source_names]
    indices = {bone.name:i for i,bone in enumerate(bones)}
    world = arm.matrix_world.copy()
    inverse_world = world.inverted()
    correction = [blender_space(rest_data[b.name]).inverted() @ world @ b.matrix_local for b in bones]
    rest_inverse, parent_ids = [],[]
    for b in bones:
        parent = b.parent
        parent_ids.append(indices[parent.name] if parent else -1)
        local = parent.matrix_local.inverted() @ b.matrix_local if parent else b.matrix_local
        rest_inverse.append(local.inverted())
    action = bpy.data.actions.new(prefix+' / '+performance['name'])
    action.use_fake_user = True
    action['reference'] = performance['name'][:3]
    curves = {}
    previous = {}
    times = [1+i*FPS*performance['seconds']/(len(source)-1) for i in range(len(source))]
    for i,pose in enumerate(source):
        target = [inverse_world @ blender_space(pose[j]) @ corr for j,corr in enumerate(correction)]
        for j,b in enumerate(bones):
            parent = parent_ids[j]
            delta = rest_inverse[j] @ (target[parent].inverted() @ target[j] if parent>=0 else target[j])
            location,rotation,scale = delta.decompose()
            if j in previous and rotation.dot(previous[j])<0: rotation.negate()
            previous[j] = rotation.copy()
            # Translation and uniform camera scaling are applied only at the wrist.
            values = {'rotation_quaternion': rotation}
            if parent<0: values.update(location=location,scale=scale)
            for channel,vector in values.items():
                for axis,value in enumerate(vector):
                    key = (b.name,channel,axis)
                    curves.setdefault(key,[]).append(float(value))
    for (bone,channel,axis),values in curves.items():
        # Keep still channels at their first and last value so editing remains easy.
        frames = (0,len(times)-1) if max(values)-min(values)<1e-5 else range(len(times))
        points = [(times[k],values[k]) for k in frames]
        path = f'pose.bones["{bone}"].{channel}'
        curve = action.fcurves.new(path,index=axis,action_group=bone)
        curve.keyframe_points.add(len(points))
        curve.keyframe_points.foreach_set('co',[v for point in points for v in point])
        for keyframe in curve.keyframe_points: keyframe.interpolation = 'LINEAR'
        curve.update()
    track = arm.animation_data.nla_tracks.new()
    track.name = performance['name']
    track.strips.new(performance['name'],1,action)
    track.mute = True


def build(samples, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = 'V01–V08 · 第一人称手部'
    scene.render.fps = FPS
    scene.unit_settings.system = 'METRIC'
    scene.frame_end = 42
    palette = bpy.data.collections.new('四位主角 · 可编辑手部')
    scene.collection.children.link(palette)
    last = None
    for column,(role,label) in enumerate(CHARACTERS.items()):
        for row,side in enumerate(('L','R')):
            prefix = role+'.'+side
            collection = bpy.data.collections.new(prefix+' · '+label+' · '+('左手' if side=='L' else '右手'))
            palette.children.link(collection)
            before = set(bpy.data.objects)
            before_materials = set(bpy.data.materials)
            bpy.ops.import_scene.gltf(filepath=str(RIG_ROOT/f'{role}_{side}.glb'))
            imported = set(bpy.data.objects)-before
            arm = next(obj for obj in imported if obj.type=='ARMATURE')
            if len(arm.data.bones)!=18: raise ValueError(f'{prefix}: incomplete armature')
            for obj in imported:
                for group in list(obj.users_collection): group.objects.unlink(obj)
                collection.objects.link(obj)
                if obj.type=='MESH': obj.name = prefix+' · 皮肤 / 指甲 / 服装'
            for material in set(bpy.data.materials)-before_materials:
                if material.name.startswith('Hand skin'): detail_material(material,role)
                material.name = prefix+' / '+material.name.split('.')[0]
            arm.name = prefix+' · 骨架'
            arm.data.name = prefix+' · 腕 / 肘 / 手指'
            arm.data.display_type = 'STICK'
            arm['角色'] = label
            arm['侧别'] = '左手' if side=='L' else '右手'
            tracks = arm.animation_data.nla_tracks
            for track in tracks:
                clip = track.name
                track.name = 'Pose / '+clip
                for strip in track.strips:
                    strip.action.name = prefix+' / pose / '+clip
                    strip.action.use_fake_user = True
                track.mute = True
            arm.animation_data.action = None
            for pose_bone in arm.pose.bones:
                pose_bone.rotation_mode = 'QUATERNION'
                pose_bone.matrix_basis = Matrix.Identity(4)
            for perf in samples[role]['motion']:
                add_motion(arm,prefix,side,samples[role]['rest'][side],perf)
            # An independent parent lays out the eight rigs; the motions themselves
            # stay in the first-person camera's original metric coordinate frame.
            origin = bpy.data.objects.new(prefix+' · 展示位置',None)
            collection.objects.link(origin)
            origin.empty_display_size = .014
            for obj in imported:
                if not obj.parent: obj.parent = origin
            origin.location = ((column-1.5)*.275,0.,.37 if row==0 else -.28)
            last = arm
    guide = bpy.data.texts.new('手部工程 · 编辑说明')
    guide.write('V01–V08 第一人称手部\n\n每个人物有两套独立的 18 骨骨架。选中骨架，在动作编辑器选择同一角色和左右侧的动作。Pose 是可单独编辑的手指握姿；V01–V08 对应游戏内的腕部、肘部与手指动作。各套动作也保存在非线性动画编辑器的静音轨道中，可逐条启用。\n\n乔禾的运动表在左腕。皮肤、指甲、袖口与表带使用独立材质。法线、粗糙度、肤色与织物图像均内嵌。\n')
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = last
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type!='VIEW_3D': continue
            space = area.spaces.active
            space.overlay.show_overlays = False
            space.shading.color_type = 'TEXTURE'
            space.shading.show_shadows = True
            space.region_3d.view_location = (0,0,-.07)
            space.region_3d.view_rotation = Vector((0,1,-.06)).to_track_quat('-Z','Y')
            space.region_3d.view_distance = 1.68
            space.region_3d.view_perspective = 'ORTHO'
            space.clip_start = .003
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    output.parent.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(output),compress=True)
    print('EDITABLE',output,'rigs',len(bpy.data.armatures),'actions',len(bpy.data.actions),'packed_images',sum(bool(i.packed_file) for i in bpy.data.images))

if __name__=='__main__':
    arg = sys.argv[sys.argv.index('--')+1:]
    build(json.loads(Path(arg[0]).read_text()),Path(arg[1]).resolve())
