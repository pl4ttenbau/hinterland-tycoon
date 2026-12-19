import json,pathlib
p=pathlib.Path(__file__).with_name('cowshed_opening_wear_v17.gltf');g=json.loads(p.read_text())
for mesh in g['meshes']:
 for prim in mesh['primitives']:
  attrs=prim['attributes'];atlas=attrs['TEXCOORD_2']
  for k in list(attrs):
   if k.startswith('TEXCOORD_'):del attrs[k]
  attrs['TEXCOORD_0']=atlas
for m in g['materials']:
 for obj in [m.get('normalTexture'),m.get('occlusionTexture'),m.get('emissiveTexture'),m.get('pbrMetallicRoughness',{}).get('baseColorTexture'),m.get('pbrMetallicRoughness',{}).get('metallicRoughnessTexture')]:
  if obj is not None:assert obj.get('texCoord',0)==2;obj['texCoord']=0
(p.parent/'cowshed_game.gltf').write_text(json.dumps(g,indent=2)+'\n')
