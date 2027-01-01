"""Reusable vehicle exporter, generalized from export_harz_99_23_24.py.

blender -b --python tools/vehicles/export_vehicle.py -- --config CONFIG.json
Sources are appended, never saved. Component meshes/materials stay separate.
Assembly uses Blender XYZ. Rail exports use measured coupler and tread placement.
Road exports merge the approved mesh parts at an explicit model-space origin and scale.
animated_scene configs preserve explicitly named skinned meshes and their active rig action.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys
import tempfile
from collections import defaultdict
from urllib.parse import unquote
import zlib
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


def _export_rgb_image(name, pixels, directory, colorspace):
    """Pack bottom-up RGB8 pixels without applying a Blender display transform."""
    height, width, channels = pixels.shape
    assert channels == 3

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"".join(b"\0" + row.tobytes() for row in pixels[::-1])))
        + chunk(b"IEND", b"")
    )
    path = directory / (name + ".png")
    path.write_bytes(png)
    image = bpy.data.images.load(str(path))
    image.colorspace_settings.name = colorspace
    image.pack()
    image.filepath_raw = "//" + path.name
    return image


def prepare_packed_atlas_materials(config):
    """Decode opt-in RGB + 7-bit roughness/1-bit metal atlases for glTF."""
    import numpy as np

    with tempfile.TemporaryDirectory(prefix="vehicle_atlas_") as folder:
        for material_name, export_prefix in config.items():
            material = bpy.data.materials[material_name]
            nodes = material.node_tree.nodes
            links = material.node_tree.links
            textures = [node for node in nodes if node.type == "TEX_IMAGE"]
            assert len(textures) == 1, (material_name, "expected one packed source image")
            source = textures[0].image
            assert source.packed_file and source.alpha_mode == "CHANNEL_PACKED", source.name
            source.colorspace_settings.name = "Non-Color"
            width, height = source.size
            rgba = np.empty((height, width, 4), dtype=np.float32)
            source.pixels.foreach_get(rgba.ravel())
            pixels = np.rint(np.clip(rgba, 0, 1) * 255).astype(np.uint8)
            del rgba
            alpha = pixels[..., 3]
            base_color = _export_rgb_image(export_prefix + "_basecolor", pixels[..., :3], Path(folder), "sRGB")
            packed = np.full((height, width, 3), 255, dtype=np.uint8)
            packed[..., 1] = np.rint((alpha & 127).astype(np.float32) * (255.0 / 127)).astype(np.uint8)
            packed[..., 2] = (alpha >> 7) * 255
            metal_rough = _export_rgb_image(export_prefix + "_metalrough", packed, Path(folder), "Non-Color")
            del alpha, pixels, packed

            shader = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
            for name in ("Base Color", "Roughness", "Metallic", "Normal"):
                socket = shader.inputs[name]
                for link in list(socket.links):
                    links.remove(link)
            shader.inputs["Roughness"].default_value = 1.0
            shader.inputs["Metallic"].default_value = 1.0
            textures[0].image = base_color
            links.new(textures[0].outputs["Color"], shader.inputs["Base Color"])
            orm = nodes.new("ShaderNodeTexImage")
            orm.image = metal_rough
            for link in textures[0].inputs["Vector"].links:
                links.new(link.from_socket, orm.inputs["Vector"])
            split = nodes.new("ShaderNodeSeparateColor")
            split.mode = "RGB"
            links.new(orm.outputs["Color"], split.inputs["Color"])
            links.new(split.outputs["Green"], shader.inputs["Roughness"])
            links.new(split.outputs["Blue"], shader.inputs["Metallic"])


def verify_packed_atlas_bindings(doc, config):
    """A channel-packed roughness map cannot also serve as color or normals."""
    for name in config:
        material = next(material for material in doc["materials"] if material["name"] == name)
        pbr = material["pbrMetallicRoughness"]
        color, packed = pbr["baseColorTexture"], pbr["metallicRoughnessTexture"]
        assert color.get("texCoord", 0) == packed.get("texCoord", 0) == 0
        assert doc["textures"][color["index"]]["source"] != doc["textures"][packed["index"]]["source"]
        assert pbr.get("roughnessFactor", 1) == pbr.get("metallicFactor", 1) == 1
        assert "normalTexture" not in material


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


def export_animated(config_path,cfg,dest):
    source=Path(cfg['source']);source_hash=digest(source)
    bpy.ops.wm.open_mainfile(filepath=str(source),use_scripts=False)
    scene=bpy.context.scene
    scene.render.threads_mode='FIXED';scene.render.threads=2
    spec=cfg['animated_scene']
    rig=bpy.data.objects[spec['armature']]
    assert rig.type=='ARMATURE' and rig.animation_data and rig.animation_data.action
    assert rig.animation_data.action.name==spec['animation']
    meshes=[bpy.data.objects[name] for name in spec['meshes']]
    assert len(set(meshes))==len(meshes)
    components=[]
    for obj in meshes:
        assert obj.type=='MESH'
        assert any(m.type=='ARMATURE' and m.object==rig for m in obj.modifiers)
        obj.data.calc_loop_triangles()
        components.append({'object':obj.name,'triangles':len(obj.data.loop_triangles)})
        assert spec['atlas_uv'] in obj.data.uv_layers
        for layer in list(obj.data.uv_layers):
            if layer.name!=spec['atlas_uv']:obj.data.uv_layers.remove(layer)
        obj.data.uv_layers.active_index=0;obj.data.uv_layers[0].active_render=True
        triangulate=obj.modifiers.new('Export triangulation','TRIANGULATE')
        if hasattr(triangulate,'keep_custom_normals'):triangulate.keep_custom_normals=True
        obj.modifiers.move(len(obj.modifiers)-1,0)
        for material in obj.data.materials:
            for node in material.node_tree.nodes:
                if node.type=='UVMAP':assert node.uv_map==spec['atlas_uv']
    scene.frame_start=spec['frame_range'][0];scene.frame_end=spec['frame_range'][1]
    scene.frame_set(scene.frame_start)
    bpy.context.view_layer.update()
    depsgraph=bpy.context.evaluated_depsgraph_get()
    points=[]
    for obj in meshes:
        evaluated=obj.evaluated_get(depsgraph);mesh=evaluated.to_mesh()
        points.extend(evaluated.matrix_world@v.co for v in mesh.vertices)
        evaluated.to_mesh_clear()
    assembly_bounds=[[min(v[i] for v in points),max(v[i] for v in points)] for i in range(3)]
    for collection in bpy.data.collections:collection.hide_viewport=False
    def unexclude(layer):
        layer.exclude=False;layer.hide_viewport=False
        for child in layer.children:unexclude(child)
    unexclude(bpy.context.view_layer.layer_collection)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in [rig,*meshes]:
        obj.hide_viewport=False;obj.hide_render=False;obj.hide_set(False);obj.select_set(True)
    bpy.context.view_layer.objects.active=rig
    target=dest/(cfg['key']+'.gltf')
    kwargs=dict(filepath=str(target),export_format='GLTF_SEPARATE',use_selection=True,
        export_texture_dir=cfg.get('texture_directory','tex'),export_yup=True,
        export_materials='EXPORT',export_texcoords=True,export_normals=True,export_tangents=True,
        export_animations=True,export_skins=True,export_morph=False,
        export_cameras=False,export_lights=False,export_frame_range=True,
        export_force_sampling=True,export_apply=True,export_copyright=cfg.get('copyright',''))
    properties=bpy.ops.export_scene.gltf.get_rna_type().properties
    if 'export_animation_mode' in properties:
        kwargs['export_animation_mode']='ACTIVE_ACTIONS'
    if 'export_anim_slide_to_zero' in properties:kwargs['export_anim_slide_to_zero']=True
    bpy.ops.export_scene.gltf(**kwargs)
    doc=json.loads(target.read_text())
    # ACTIVE_ACTIONS merges the selected rig into one clip named Animation.
    # This config exports exactly one active action, so retain its source name.
    if len(doc.get('animations',[]))==1:
        doc['animations'][0]['name']=spec['animation']
        target.write_text(json.dumps(doc,indent=2)+'\n')
    assert len(doc['meshes'])==len(meshes)
    assert len([n for n in doc['nodes'] if 'mesh' in n and 'skin' in n])==len(meshes)
    assert {a['name'] for a in doc.get('animations',[])}=={spec['animation']}
    assert len(doc['materials'])==cfg['material_count']
    triangles=sum(doc['accessors'][p['indices']]['count']//3 for m in doc['meshes'] for p in m['primitives'])
    original_triangles=sum(c['triangles'] for c in components)
    assert 0<=original_triangles-triangles<=spec.get('allow_degenerate_triangle_removal',0)
    for mesh in doc['meshes']:
        for primitive in mesh['primitives']:
            assert 'TEXCOORD_0' in primitive['attributes'] and 'TEXCOORD_1' not in primitive['attributes']
    for resource in doc.get('buffers',[])+doc.get('images',[]):
        if 'uri' in resource:assert (dest/unquote(resource['uri'])).is_file()
    assert digest(source)==source_hash
    report={'config':str(config_path),'source':str(source),'source_sha256':source_hash,
        'sources_preserved':True,'meshes':len(meshes),'materials':len(doc['materials']),
        'triangles':triangles,'source_triangles':original_triangles,'components':components,
        'assembly_bounds_xyz':assembly_bounds,'animation':spec['animation'],
        'metres_per_loop':spec['metres_per_loop'],'atlas_uv_only':True,
        'gltf':str(target),'textures':[i.get('uri') for i in doc.get('images',[])],
        'notes':cfg.get('notes',[])}
    (dest.parent/'import_report.json').write_text(json.dumps(report,indent=2)+'\n')
    print('VEHICLE_ANIMATED_EXPORT_OK '+json.dumps(report),flush=True)


def export(config_path,destination_override=None):
    cfg=json.loads(config_path.read_text())
    if destination_override is not None:cfg['destination']=str(destination_override)
    dest=ROOT/cfg['destination'];dest.mkdir(parents=True,exist_ok=True)
    if cfg.get('animated_scene'):return export_animated(config_path,cfg,dest)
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
    packed_atlases = cfg.get("packed_atlas_materials", {})
    if packed_atlases:
        prepare_packed_atlas_materials(packed_atlases)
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
    verify_packed_atlas_bindings(doc, packed_atlases)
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
    if packed_atlases:
        report["packed_atlas_materials"] = list(packed_atlases)
    (dest.parent/'import_report.json').write_text(json.dumps(report,indent=2)+'\n')
    print('VEHICLE_EXPORT_OK '+json.dumps(report))

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--config',required=True,type=Path)
    ap.add_argument('--destination',type=Path,help='Override destination, for staging an export safely.')
    args=ap.parse_args(sys.argv[sys.argv.index('--')+1:]);export(args.config.resolve(),args.destination)
