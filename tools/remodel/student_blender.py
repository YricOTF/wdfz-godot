"""Edit the character source mesh with Blender and retain its rigged authoring project."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

import numpy as np


TAGS={'lin':'R01','shen':'R02','qiao':'R03','xu':'R04','class_boy':'R05-boy','class_girl':'R05-girl','teacher':'R06'}


def invoke(action, work, *args):
    executable=os.environ.get('WDFZ_BLENDER') or shutil.which('blender')
    if not executable:
        raise RuntimeError('The student modelling generator requires Blender with its glTF importer')
    command=[executable,'--background','--factory-startup','-t','1','--python-exit-code','2',
             '--python',str(Path(__file__).resolve()),'--',action,str(work),*map(str,args)]
    result=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,
                          env={**os.environ,'OPENBLAS_NUM_THREADS':'1','OMP_NUM_THREADS':'1'})
    if result.returncode:
        raise RuntimeError(result.stdout[-5000:])


def sculpt(base, role, frontal_basis, current, face_height, editable=False):
    root=os.environ.get('WDFZ_SCULPT_TMP')
    workspace=TemporaryDirectory(prefix='wdfz-'+role+'-',dir=root)
    work=Path(workspace.name)
    triangles=np.array([[f[0][0],f[i][0],f[i+1][0]] for f in base.groups['body'] for i in range(1,len(f)-1)])
    eye_ids=sorted({v for poly in base.groups['joint-l-eye'] for v,_ in poly})
    np.savez(work/'shape.npz',basis=frontal_basis,front=current,tri=triangles,eye=eye_ids,height=face_height)
    invoke('sculpt',work,role,int(editable))
    return workspace,np.load(work/'evaluated.npy')


def save_actor_project(student, glb, destination):
    work=Path(student.sculpt_workspace.name)
    before,_,_=student.bind(student.pre_profile,student.influences)
    np.savez(work/'skin.npz',before=before,after=student.skin_world)
    destination.mkdir(parents=True,exist_ok=True)
    invoke('rigged',work,student.role,glb.resolve(),(destination/(TAGS[student.role]+'.blend')).resolve())


def source_to_blender(points):
    return np.ascontiguousarray(points[:,[0,2,1]]*[-.1,.1,.1],dtype=np.float32)


def blender_to_source(points):
    return points[:,[0,2,1]]*[-10.,10.,10.]


def model_to_blender(points):
    return points[:,[0,2,1]]*[1.,-1.,1.]


def sculpt_in_blender(work,role,editable):
    import bpy
    from student_side import fit_side_vertices
    data=np.load(work/'shape.npz')
    bpy.ops.wm.read_factory_settings(use_empty=True)
    collection=bpy.data.collections.new('Anatomy and reference shape keys')
    bpy.context.scene.collection.children.link(collection)
    mesh=bpy.data.meshes.new(role+' source topology')
    mesh.from_pydata(source_to_blender(data['basis']).tolist(),[],data['tri'].tolist())
    mesh.update()
    obj=bpy.data.objects.new(role+' | measured anatomy',mesh)
    collection.objects.link(obj)
    for polygon in mesh.polygons:
        polygon.use_smooth=True
    obj.shape_key_add(name='Basis')
    front=obj.shape_key_add(name='Frontal landmarks and expression')
    front.data.foreach_set('co',source_to_blender(data['front']).ravel())
    front.value=1.
    # Read and alter the real Blender key block, then evaluate its live controls and smoothing.
    co=np.empty((len(mesh.vertices),3),np.float32)
    front.data.foreach_get('co',co.ravel())
    fitted=blender_to_source(co)
    fit_side_vertices(fitted,data['tri'],data['eye'],role,float(data['height']))
    profile=obj.shape_key_add(name='Profile, cheekbone and mandibular transition')
    profile.relative_key=front
    profile.data.foreach_set('co',source_to_blender(fitted).ravel())
    profile.value=1.
    group=obj.vertex_groups.new(name='Cheek and jaw transition')
    eyed=fitted[data['eye']].mean(0)
    x,y,z=(fitted-eyed*[0,1,1]).T
    amount=np.exp(-((abs(x)-.50)/.20)**2-((y+.54)/.43)**2)*np.clip((z+.22)*2.5,0,1)
    tragal_depth=fitted[:,2]-fitted[12224,2]
    anterior=np.exp(-((abs(x)-.60)/.24)**2-((y+.42)/.39)**2-((tragal_depth-.31)/.32)**4)
    amount=np.maximum(.76*amount,anterior)
    for i in np.flatnonzero(amount>.025):
        group.add([int(i)],float(amount[i]),'REPLACE')
    smooth=obj.modifiers.new('Continuous cheek transition','SMOOTH')
    smooth.factor=.23
    smooth.iterations=2
    smooth.vertex_group=group.name
    if role=='qiao':
        # Round the lobule and the paired alar rims without affecting the closed eye or lips.
        group=obj.vertex_groups.new(name='Qiao | lobule and nasal wings')
        eyecenter=fitted[data['eye']].mean(0)
        x,y,z=(fitted-eyecenter*[0,1,1]).T
        lateral=np.abs(x)
        nasal=np.exp(-((lateral-.099)/.065)**2-((y+.382)/.100)**2)*np.clip((z+.05)*8,0,1)
        earheight=fitted[:,1]-fitted[12224,1]
        pinna=np.exp(-((earheight+.235)/.130)**2-(tragal_depth/.155)**2)*np.clip((lateral-.54)*5.6,0,1)
        mask=np.maximum(nasal,pinna)
        for i in np.flatnonzero(mask>.018):
            group.add([int(i)],float(mask[i]),'REPLACE')
        smooth=obj.modifiers.new('Soft lobule and fleshy alar rims','SMOOTH')
        smooth.factor=.31
        smooth.iterations=3
        smooth.vertex_group=group.name
    bpy.context.view_layer.update()
    evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    posed=evaluated.to_mesh()
    posed.vertices.foreach_get('co',co.ravel())
    np.save(work/'evaluated.npy',blender_to_source(co))
    evaluated.to_mesh_clear()
    if editable:
        bpy.context.scene['asset_id']=TAGS[role]
        bpy.context.scene['game_units']='metres'
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.wm.save_as_mainfile(filepath=str(work/'source.blend'),compress=True)


def complete_in_blender(work,role,glb,destination):
    import bpy
    from mathutils import Vector,kdtree
    bpy.ops.wm.open_mainfile(filepath=str(work/'source.blend'))
    scene=bpy.context.scene
    source=bpy.data.collections['Anatomy and reference shape keys']
    root=bpy.data.collections.new(TAGS[role]+'_Character')
    scene.collection.children.link(root)
    scene.collection.children.unlink(source)
    root.children.link(source)
    if (work/'groom.blend').is_file():
        from student_strands import append_guides
        append_guides(work/'groom.blend',root)
    source.hide_viewport=True
    source.hide_render=True
    rig=bpy.data.collections.new(TAGS[role]+' Rigged actor')
    root.children.link(rig)
    old=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(glb),import_pack_images=True)
    objects=[obj for obj in bpy.data.objects if obj not in old]
    for obj in objects:
        for collection in list(obj.users_collection):
            collection.objects.unlink(obj)
        rig.objects.link(obj)
    bpy.context.view_layer.update()
    data=np.load(work/'skin.npz')
    final=model_to_blender(data['after'])
    initial=model_to_blender(data['before'])
    tree=kdtree.KDTree(len(final))
    for i,v in enumerate(final):
        tree.insert(Vector(v),i)
    tree.balance()
    matched=0
    for obj in objects:
        if obj.type!='MESH':
            continue
        skin_slots={i for i,slot in enumerate(obj.material_slots) if slot.material and
                    slot.material.name.split('.')[0] in ('Skin','OralLining','eyelashes01','high-poly','teeth_base')}
        target={j for poly in obj.data.polygons if poly.material_index in skin_slots for j in poly.vertices}
        if not target:
            continue
        basis=obj.shape_key_add(name='Basis | before reference profile')
        shape=obj.shape_key_add(name='Measured reference | cheek, lips and jaw')
        inv=obj.matrix_world.inverted().to_3x3()
        for j in target:
            vertex=obj.data.vertices[j].co
            _,i,distance=tree.find(obj.matrix_world@vertex)
            if distance>.018:
                continue
            basis.data[j].co=vertex+inv@Vector(initial[i]-final[i])
            matched+=1
        shape.value=1.
        obj.active_shape_key_index=1
    if matched<1000:
        raise RuntimeError(f'Only {matched} facial vertices bound to the editable actor')
    scene['editable_facial_vertices']=matched
    scene['original_godot_glb']=glb.name
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(destination),compress=True)


if __name__=='__main__':
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    mode,folder,role,*args=sys.argv[sys.argv.index('--')+1:]
    if mode=='sculpt':
        sculpt_in_blender(Path(folder),role,bool(int(args[0])))
    else:
        complete_in_blender(Path(folder),role,Path(args[0]),Path(args[1]))
