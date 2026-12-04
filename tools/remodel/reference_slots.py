"""Recover the named source prototype of each shipped campus instance.

Usage: python tools/remodel/reference_slots.py /path/to/web/game3d/assets
The old exporter retained instanced geometry verbatim but discarded its names.
Bounds plus vertex/index counts identify each source group without guessing colours.
"""
import argparse
import base64
from collections import defaultdict
import json
from pathlib import Path
import struct
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
GROUPS = {
    'door_frame*': {'stone':'B04','wood':'C06'}, 'door_leaf*':{'wood':'C06','glass':'C03'},
    'door_plate':{'plastic':'J06'}, 'exit_door':{'glass':'C01','metal':'C05','stone':'B04'},
    'door_small*':{'metal':'C07'}, 'window_in*':{'glass':'C01','metal':'C05','stone':'B04'},
    'window_high':{'glass':'C02','metal':'C05'}, 'fwin*':{'glass':'C04','metal':'C05','plaster':'A07'},
    'fsash*':{'metal':'C05','glass':'C04'}, 'tower_window*':{'glass':'C03','metal':'C05'},
    'entrance_col*':{'stone':'A03','plaster':'A07'}, 'entrance_*':{'stone':'A03','metal':'C05'},
    'stair_step':{'terrazzo':'B01','stone':'B01'}, 'stair_baluster':{'metal':'Q01','wood':'Q01'},
    'locker_bank_4':{'metal':'F08'}, 'hydrant_box':{'metal':'Q06','glass':'C01'},
    'blackboard':{'board':'J04'}, 'board_bulletin':{'glass':'C01'}, 'board_news':{'board':'J05'},
    'desk_student':{'wood':'F01','metal':'F04'}, 'chair_student*':{'metal':'F04','wood':'F01'},
    'bunk_frame*':{'metal':'F04'}, 'bed_mattress':{'fabric':'G01'},'quilt*':{'fabric':'G02'},
    'flagpole':{'fabric':'J09'}, 'street_lamp':{'lamp':'L03'},'flowerbed':{'stone':'D02','grass':'E06','leaf':'E09'},
    'bench_park':{'metal':'F04'},'board_outdoor':{'glass':'C01','metal':'J06'},
    'desk_office':{'wood':'F01','metal':'F08'}, 'cubicle_admin':{'wood':'F03','metal':'F08','plastic':'F05'},
    'podium':{'wood':'F02'},'terminal_data':{'plastic':'F05'},'desk_computer':{'plastic':'F05','wood':'F01'},
    'bench_demo':{'stone':'F06','wood':'F02'}, 'bench_chem':{'stone':'F06','tile':'F07','glass':'F09'},
    'bench_physics':{'stone':'F06'}, 'fume_hood':{'metal':'F08','stone':'F06','glass':'F09'},
    'server_console':{'plastic':'F05'},'server_rack':{'metal':'F08'}, 'eyewash':{'tile':'F07'},
    'canteen_table':{'metal':'F04','fabric':'G06'},'counter_serving':{'metal':'G04'},
    'food_pan_fill':{'metal':'G04'},'shelf_metal':{'metal':'F08'},'washbasin':{'tile':'F07','stone':'F07'},
    'cabinet_tall':{'metal':'F08'},'toilet_stall':{'tile':'F07','metal':'C07'},'curtains*':{'fabric':'G09'},
    'water_dispenser':{'glass':'Q05'},'cleaning_corner':{'fabric':'Q09'},
    'wheel_stop':{'concrete':'D09'},'barrier_cabinet':{'metal':'N08'},'exhaust_hood':{'metal':'Q04'},
    'fence*':{'metal':'Q02','stone':'D02'},'fgrille*':{'metal':'Q02'},'gate_leaf*':{'metal':'Q02'},
    'shed_roof*':{'metal':'C09'},'bell_roof':{'brick':'C08'},'plant_*':{'leaf':'E03','bark':'E02'},
    'ac_cabinet':{'plastic':'Q04'},'light_emergency':{'dark':'L04'},
    'tree*':{'bark':'E02','leaf':'E03'},'shrub*':{'leaf':'E04'},'hedge*':{'leaf':'E04'},
}


def signatures(directory):
    from fnmatch import fnmatchcase
    signatures = defaultdict(set)
    face_codes = defaultdict(set)
    families={"glass","wood","metal","plastic","fabric","board","leaf","stone","concrete","brick","bark","dark","paper","tile","terrazzo","grass","plaster","lamp","emit","sky"}
    for source in sorted(directory.glob('models_l*.js')):
        data = source.read_text()
        text = data[data.index('{'):]
        meta, end = json.JSONDecoder().raw_decode(text)
        packed = base64.b64decode(text[end:].split('"',2)[1])
        raw = np.frombuffer(zlib.decompress(packed, -15), np.uint8)
        nv = meta['nv']
        planes = raw[:nv*6].reshape(3,2,nv).astype(np.uint16)
        delta = (planes[:,0] | planes[:,1] << 8).T
        start=nv*16
        index_delta=raw[start:start+meta['ni']].astype(np.uint16) | raw[start+meta['ni']:].astype(np.uint16)<<8
        for name, record in meta['assets'].items():
            marks = next((g for pattern,g in GROUPS.items() if fnmatchcase(name,pattern)), {})
            lo,hi=np.array(record['b']).reshape(2,3)
            for family,_,start,n,i0,ni,*_other in record['g']:
                if family not in families: continue
                points=lo+np.cumsum(delta[start:start+n],axis=0,dtype=np.uint16)/65535*(hi-lo)
                code=marks.get(family,'')
                if record.get('i'):
                    key=(n,ni,*np.round(np.r_[points.min(0),points.max(0)],3))
                    signatures[key].add(code)
                triangles=points[np.cumsum(index_delta[i0:i0+ni],dtype=np.uint16).reshape(-1,3)]
                lengths=np.sort(np.rint(np.linalg.norm(triangles-np.roll(triangles,1,1),axis=2)*250).astype('int64'),axis=1)
                good=lengths[(lengths[:,0]>0)&(lengths[:,2]<4096)]
                token=(good[:,0]<<24)|(good[:,1]<<12)|good[:,2]
                for value in np.unique(token): face_codes[family,int(value)].add(code)
    encoded=defaultdict(lambda:defaultdict(list))
    for (family,token),codes in sorted(face_codes.items()):
        if len(codes)==1 and '' not in codes: encoded[family][next(iter(codes))].append(token)
    return {k:next(iter(ids)) for k,ids in signatures.items() if len(ids)==1 and '' not in ids}, encoded


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('library',type=Path)
    keys,faces=signatures(parser.parse_args().library)
    # Node ordinals only have meaning within a particular exported scene and model tier.
    banks,indices=[],{}
    for directory in sorted(ROOT.glob('assets/campus*/scenes')):
        tier=directory.parent.name.removeprefix('campus_q') if '_q' in directory.parent.name else '2'
        for f in sorted(directory.glob('*.glb')):
            with f.open('rb') as fd:
                fd.seek(12); n,kind=struct.unpack('<II',fd.read(8)); doc=json.loads(fd.read(n))
            slots={}
            for node in doc['nodes']:
                name=node.get('name','')
                if not name.startswith('inst') or 'wdfz_instances' not in node.get('extras',{}): continue
                prim=doc['meshes'][node['mesh']]['primitives'][0]
                pos=doc['accessors'][prim['attributes']['POSITION']]
                key=(pos['count'],doc['accessors'][prim['indices']]['count'],*np.round(pos['min']+pos['max'],3))
                if key in keys: slots[name]=keys[key]
            if not slots: continue
            if slots not in banks: banks.append(slots)
            indices[f'{tier}/{f.stem}']=banks.index(slots)
    dest=ROOT/'assets/campus/layout/instance_finishes.json'
    dest.write_text(json.dumps({'scenes':indices,'slots':banks,'faces':faces},separators=(',',':'))+'\n')
    print(len(keys),'source groups,',sum(len(v) for family in faces.values() for v in family.values()),'distinct primitive face profiles,',len(indices),'scenes,',len(banks),'distinct tables,',dest.stat().st_size,'bytes')


if __name__=='__main__':
    main()
