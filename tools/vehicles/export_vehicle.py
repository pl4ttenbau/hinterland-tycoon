"""Reusable static vehicle exporter, generalized from export_harz_99_23_24.py.

blender -b --python tools/vehicles/export_vehicle.py -- --config CONFIG.json
Sources are appended, never saved. Component meshes/materials stay separate.
Assembly uses Blender XYZ. Rail exports use measured coupler and tread placement.
Road exports merge the approved mesh parts at an explicit model-space origin and scale.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import sys
from collections import defaultdict
from urllib.parse import unquote
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def bounds(objects):
    points=[o.matrix_world @ v.co for o in objects for v in o.data.vertices]
    return [[min(v[i] for v in points),max(v[i] for v in points)] for i in range(3)]

def geometry(obj):
    m=obj.data
    return digest_bytes(repr(([tuple(v.co) for v in m.vertices], [tuple(p.vertices) for p in m.polygons],
             [p.use_smooth for p in m.polygons],[tuple(n.vector) for n in m.corner_normals],
             {uv.name:[tuple(p.uv) for p in uv.data] for uv in m.uv_layers})).encode())

def digest_bytes(data):
    return hashlib.sha256(data).hexdigest()

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    scene.render.threads_mode='FIXED'
    scene.render.threads=2
    return scene


def load_components(config):
    requested=defaultdict(set)
    for row in config:
        requested[Path(row['source'])].add(row['object'])
    loaded={}
    hashes={}
    for path,names in requested.items():
        hashes[path]=digest(path)
        with bpy.data.libraries.load(str(path),link=False) as (available,linked):
            assert names.issubset(available.objects), (path, names-set(available.objects))
            linked.objects=sorted(names)
        loaded.update({(path,name):obj for name,obj in zip(sorted(names),linked.objects)})
    return loaded,hashes


def merged_road_mesh(objects,name,placement):
    origin=Vector(placement['origin_xyz'])
    scale=float(placement['scale'])
    assert len(origin)==3 and math.isfinite(scale) and scale>0
    assert all(math.isfinite(axis) for axis in origin)
    vertices=[]
    faces=[]
    normals=[]
    uv_values=[]
    face_materials=[]
    materials=[]
    sharp=set()
    uv_name=placement['atlas_uv']
    for obj in objects:
        mesh=obj.data
        mesh.calc_loop_triangles()
        offset=len(vertices)
        transform=obj.matrix_world
        normal_matrix=transform.to_3x3().inverted().transposed()
        reverse=transform.to_3x3().determinant()<0
        vertices.extend((transform@v.co-origin)*scale for v in mesh.vertices)
        uv=mesh.uv_layers[uv_name]
        for material in mesh.materials:
            if material not in materials:
                materials.append(material)
        for tri in mesh.loop_triangles:
            corners=tuple(reversed(tri.loops)) if reverse else tri.loops
            faces.append(tuple(mesh.loops[i].vertex_index+offset for i in corners))
            face_materials.append(materials.index(mesh.materials[tri.material_index]))
            normals.extend((normal_matrix@mesh.corner_normals[i].vector).normalized() for i in corners)
            uv_values.extend(uv.uv[i].vector.copy() for i in corners)
        sharp.update(tuple(sorted(v+offset for v in e.vertices)) for e in mesh.edges if e.use_edge_sharp)

    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(vertices,[],faces)
    mesh.update()
    assert not mesh.validate(verbose=True,clean_customdata=False)
    for material in materials:
        mesh.materials.append(material)
    uv=mesh.uv_layers.new(name=uv_name,do_init=False)
    uv.active_render=True
    for polygon,material_index in zip(mesh.polygons,face_materials):
        polygon.use_smooth=True
        polygon.material_index=material_index
    for i,coords in enumerate(uv_values):
        uv.uv[i].vector=coords
    # Preserve the source shading splits, including flat faces carried as
    # authored loop normals after triangulation.
    seen={}
    split=math.cos(math.radians(2.0))
    for poly in mesh.polygons:
        loops=tuple(poly.loop_indices)
        for a,b in zip(loops,loops[1:]+loops[:1]):
            va,vb=mesh.loops[a].vertex_index,mesh.loops[b].vertex_index
            key,values=((va,vb),(normals[a],normals[b])) if va<vb else ((vb,va),(normals[b],normals[a]))
            previous=seen.setdefault(key,values)
            if any(x.dot(y)<split for x,y in zip(previous,values)):
                sharp.add(key)
    for e in mesh.edges:
        e.use_edge_sharp=tuple(sorted(e.vertices)) in sharp
    mesh.normals_split_custom_set(normals)
    mesh.update()
    difference=math.degrees(max(a.vector.angle(b,0.) for a,b in zip(mesh.corner_normals,normals)))
    assert difference<0.9, difference
    carrier=bpy.data.objects.new(name,mesh)
    bpy.context.scene.collection.objects.link(carrier)
    for obj in objects:
        bpy.data.objects.remove(obj,do_unlink=True)
    return carrier,difference


def export(config_path):
    cfg=json.loads(config_path.read_text())
    dest=ROOT/cfg['destination'];dest.mkdir(parents=True,exist_ok=True)
    scene=reset_scene()
    scene.unit_settings.system='METRIC';scene.unit_settings.scale_length=1
    configured=[dict(c,source=c.get('source',cfg.get('source'))) for c in cfg['components']]
    loaded,hashes=load_components(configured)
    components=[];objects=[]
    for c in configured:
        path=Path(c['source'])
        obj=loaded[path,c['object']]
        if obj.users_collection:
            obj=obj.copy()
            obj.data=obj.data.copy()
        scene.collection.objects.link(obj)
        assert obj.type=='MESH' and obj.parent is None and not obj.modifiers
        obj.name=c['name'];obj.location+=Vector(c.get('offset_xyz',[0,0,0]))
        obj.hide_render=False;obj.hide_set(False)
        bpy.context.view_layer.update()
        mesh=obj.data;mesh.calc_loop_triangles()
        assert len(mesh.loop_triangles)==c['triangles']
        assert len(mesh.materials)==c.get('material_count',1)
        atlas=c['atlas_uv'];assert atlas in mesh.uv_layers
        # Explicit UV nodes must reference the same atlas as the export channel.
        for material in mesh.materials:
            for n in material.node_tree.nodes:
                if n.type=='UVMAP':assert n.uv_map==atlas
                if n.type=='TEX_IMAGE':assert n.image and n.image.packed_file
        components.append(dict(c,sha256=hashes[path],geometry_uv_normals_sha256=geometry(obj),bounds_xyz=bounds([obj])))
        objects.append(obj)
    assert len({m for o in objects for m in o.data.materials})==cfg['material_count']
    assembly_bounds=bounds(objects)
    assembly=Path(cfg['assembly_blend']);assembly.parent.mkdir(parents=True,exist_ok=True)
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.file.pack_all();bpy.ops.wm.save_as_mainfile(filepath=str(assembly))
    bpy.ops.wm.open_mainfile(filepath=str(assembly),use_scripts=False)
    objects=[bpy.data.objects[c['name']] for c in cfg['components']]
    for obj,c in zip(objects,components):assert geometry(obj)==c['geometry_uv_normals_sha256']
    # Runtime geometry is adapted only after saving the editable assembly.
    road=cfg.get('road_placement')
    if road:
        assert {c['atlas_uv'] for c in components}=={road['atlas_uv']}
        carrier,normal_error=merged_road_mesh(objects,cfg['merged_mesh_name'],road)
        objects=[carrier]
        placement={'road_placement':road,'max_corner_normal_error_degrees':normal_error,
                   'godot_forward':'+Z (Blender -Y)'}
    else:
        center_y=sum(cfg['coupler_y_metres'])/2
        tread=cfg['tread_z_metres']
        for obj,c in zip(objects,components):
            obj.location.y-=center_y;obj.location.z-=tread
            if obj.data.users>1:
                obj.data=obj.data.copy()
            for layer in list(obj.data.uv_layers):
                if layer.name!=c['atlas_uv']:obj.data.uv_layers.remove(layer)
            obj.data.uv_layers.active_index=0;obj.data.uv_layers[0].active_render=True
            triangulate=obj.modifiers.new('Export triangulation','TRIANGULATE')
            if hasattr(triangulate,'keep_custom_normals'):triangulate.keep_custom_normals=True
        placement={
            'coupler_envelope_length_metres':abs(cfg['coupler_y_metres'][1]-cfg['coupler_y_metres'][0]),
            'centering_blender_y':-center_y,'tread_correction_blender_z':-tread,
            'godot_forward':'-Z (Blender +Y)',
        }
    bpy.context.view_layer.update()
    runtime_bounds=bounds(objects)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects:obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    target=dest/(cfg['key']+'.gltf')
    bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLTF_SEPARATE',use_selection=True,
        export_copyright=cfg.get('copyright',''),
        export_texture_dir=cfg.get('texture_directory','tex'),
        export_yup=True,export_apply=True,export_materials='EXPORT',export_texcoords=True,export_normals=True,
        export_tangents=True,export_animations=False,export_cameras=False,export_lights=False,
        export_skins=False,export_morph=False)
    doc=json.loads(target.read_text())
    assert len(doc['meshes'])==len(objects) and len(doc['materials'])==cfg['material_count']
    total=sum(c['triangles'] for c in components)
    assert sum(doc['accessors'][p['indices']]['count']//3 for m in doc['meshes'] for p in m['primitives'])==total
    for mesh in doc['meshes']:
        for p in mesh['primitives']:
            assert 'TEXCOORD_0' in p['attributes'] and 'TEXCOORD_1' not in p['attributes']
            assert 'NORMAL' in p['attributes'] and 'TANGENT' in p['attributes']
    for resource in doc.get('buffers',[])+doc.get('images',[]):
        if 'uri' in resource:assert (dest/unquote(resource['uri'])).is_file()
    # Re-import the actual staged glTF, then verify mesh/material/UV counts.
    reset_scene()
    bpy.ops.import_scene.gltf(filepath=str(target))
    imported=[o for o in bpy.context.scene.objects if o.type=='MESH']
    assert len(imported)==len(objects)
    tris=0
    for o in imported:
        o.data.calc_loop_triangles();tris+=len(o.data.loop_triangles)
        assert len(o.data.uv_layers)==1
    assert tris==total
    # glTF import converts Y-up back to Blender Z-up.
    for expected,actual in zip(runtime_bounds,bounds(imported)):
        assert all(abs(a-b)<.0001 for a,b in zip(expected,actual)),(expected,actual)
    for path,sha in hashes.items():assert digest(path)==sha
    report={'config':str(config_path),'assembly_blend':str(assembly),'components':components,
        'meshes':len(imported),'materials':len(doc['materials']),'triangles':tris,
        'assembly_bounds_xyz':assembly_bounds,'runtime_bounds_xyz':runtime_bounds,
        **placement,'sources_preserved':True,'assembly_saved_reopened':True,
        'gltf_reimport_verified':True,'atlas_uv_only':True,'gltf':str(target),
        'textures':[i.get('uri') for i in doc.get('images',[])], 'notes':cfg.get('notes',[])}
    (dest.parent/'import_report.json').write_text(json.dumps(report,indent=2)+'\n')
    print('VEHICLE_EXPORT_OK '+json.dumps(report))

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--config',required=True,type=Path)
    args=ap.parse_args(sys.argv[sys.argv.index('--')+1:]);export(args.config.resolve())
