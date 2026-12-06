# Hohen Sprenz church — decorative exterior

Instance `hohen_sprenz.tscn` under a map's Deco node, like church1. No gameplay service, construction logic or scripted interaction is attached. The existing church1 and its map instances are retained.

7,836 triangles; one mesh, two native materials (building and opaque glazing), three 4096px mipmapped textures. Metres, Y up, ground-centred pivot; X 26.55m, Y 26.055m, Z 13.72m. Render layer 32; visibility end 250m, margin 25m; simple full-bounds box collider, physics layer/mask 1. The merged mesh shares one visibility range across both material surfaces.

Source photographs by GFreihalter, CC BY-SA 4.0. Photo-derived texture portions and adaptations retain that license: https://creativecommons.org/licenses/by-sa/4.0/ . Attribution, photograph URLs and reconstruction notes are in SOURCE.json and stone_provenance.json. Texture atlasing, colour/weathering edits and photo-guided stone reconstruction modify the source images.

The surface texture is custom R roughness / G metallic / B Blender specular IOR level; native Godot materials use R/G and scalar specularity. Normal map is tangent +Y, without green inversion. Glazing remains opaque with baked backing artwork.
