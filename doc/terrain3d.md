# Terrain3D

The maps' terrain uses the [Terrain3D](https://github.com/TokisanGames/Terrain3D) addon in
`addons/terrain_3d`, version 1.1.0 since 2026-12-23. The folder is a copy of the release with **our own debug
libraries**, see below. Keep other changes of our own out of it, because an update replaces it completely.

## Our patched libraries

We build the 64-bit debug library of 1.1.0 ourselves, for Linux (`libterrain.linux.debug.x86_64.so`) and Windows
(`libterrain.windows.debug.x86_64.dll`), both in `addons/terrain_3d/bin/`. The debug library is the one the
editor uses, and the bugs we fix only matter there. Each fix is its own patch in `tools/terrain/patches/`:

| Patch | What it fixes | Linux | Windows |
|---|---|---|---|
| `terrain3d-material-reload.patch` | Terrain materials lose their settings when Godot reloads them | since 2026-12-23 | since 2026-12-24 |
| `terrain3d-hidden-tab-save.patch` | Saving a map whose tab was never shown removes its material's settings | since 2026-12-24 | since 2026-12-24 |
| `terrain3d-single-click.patch` | One click with a sparse mesh (a bush, a tree) places nothing | since 2026-12-24 | since 2026-12-24 |

- **macOS, Windows on ARM:** still the official libraries, so the editor there still has all of these bugs.
- **Linux:** the build needs glibc 2.38 or newer (Ubuntu 24.04, Mint 22). On older systems, use the official
  library from the release and be careful with terrain materials.

**To build them again,** close Godot and run this from the project folder. For a newer Terrain3D, use its tag:

```sh
HTC=$PWD
git clone --branch v1.1.0-stable --recurse-submodules https://github.com/TokisanGames/Terrain3D ../terrain3d-build
cd ../terrain3d-build
git apply "$HTC"/tools/terrain/patches/*.patch
scons platform=linux arch=x86_64 target=template_debug
scons platform=windows arch=x86_64 target=template_debug
for LIB in linux.debug.x86_64.so windows.debug.x86_64.dll; do
	cat "project/addons/terrain_3d/bin/libterrain.$LIB" > "$HTC/addons/terrain_3d/bin/libterrain.$LIB"
done
```

The Windows library is built on Linux too, with the MinGW compiler. Install it once with
`sudo apt install g++-mingw-w64-x86-64-posix`.

If a patch does not apply to a newer version, the code around it has changed. Check first whether the bug is
fixed there; if not, make the same small change by hand (the sections below say what and why) and save it as
the new patch with `git diff -- <file>`.

## One click places one mesh

This section is about the official 1.1.0 library. The single-click patch fixes it.

**What happens:** with a small brush and a sparse mesh, a click places nothing. An object only appears after
dragging for a while, wherever the brush is by then, so a single bush cannot be put at an exact place.

**Why:** brush size, strength and the mesh's density say how many objects one brush step places. Below one,
Terrain3D places one object every N steps and counts the steps. Every click restarts the count, which is meant
to make the first click place one, but `_update_density_count()` in `src/terrain_3d_instancer.h` raises the
counter before checking it. So the first step only counts as "step 1 of N".

**The fix:** `++counter % interval` becomes `counter++ % interval`. The first step of a click places one object,
and dragging places the next one after N more steps, as before.

**How to test it:** pick `bush2`, set the brush size to 1 and the strength to 33 %, and click without moving
the mouse. Every click must place exactly one bush.

**Exact placement:** the object lands at a random point inside the brush circle, up to 50 cm away at size 1.
Set the size to 0.1 for 5 cm.

## Terrain materials can lose their settings in the editor

This section is about the official 1.1.0 library. With the material-reload patch, the experiment below no longer loses
anything, neither in memory nor in the saved file.

Every map has a terrain material (`world/<map>/mapscenes/terrain/terrain_mat_<map>.tres` or `.res`; the
default map keeps it inside `terrain_default.tscn`). It holds our macro variation colours and noise scales.

**What happens:** when a material file changes on disk while the editor is open, Godot reloads it silently
(it only asks about scenes), and Terrain3D 1.1.0 then loses these settings in memory. Reproduced on 2026-12-23
with `terrain_mat_tumauzd.tres`: writing the file again with the same content was enough.

There is a second way, with its own patch and section: "Saving a map that was never shown" below.

**Why:** Godot loads the file into a temporary material and hands its settings to the open one. Terrain3D
keeps a reference to that dictionary instead of a copy, and empties it when the temporary material is freed.
Terrain3D then fills in its defaults. The patch stores a copy (`_set_shader_parameters()` in
`src/terrain_3d_material.cpp`).

**How to spot it:** the ground suddenly looks brighter and flatter. Without our settings both variation
colours are white, so the variation is gone. There is no error message.

**Why it matters:** the next save writes the loss to disk. In the experiment, all settings in the file were
overwritten with Terrain3D's defaults. On the same day, saving Tumauzd's terrain removed all settings from
Franzburger's material. That was probably the second bug, described in the next section.

**What to do:**

1. Do not save. Close the editor, choose "Don't save" and open it again.
2. If it was saved already, close the editor and restore the material from git.

**How to avoid it:**

- Close the editor before anything else changes terrain files: switching branches, pulling, restoring
  files, or scripts.
- After saving terrain, run `git status --short world`. Only the map you edited should be listed.
- `sh tests/run-tests.sh terrain_material` checks that every map's material still has its settings.

## Saving a map that was never shown

This section is about the official 1.1.0 library. The hidden-tab-save patch fixes it.

**What happens:** a map is open in a tab that was not shown since the editor started, and Godot saves all open
scenes, for example after a file was moved or renamed. The map's material file then loses all its settings.
Most likely this emptied Sachalin's material on 2026-12-24, when a script was moved.

**Why:** when saving a material, Terrain3D removes the settings its shader does not have. The shader is only
built when the map is first shown. Before that there is none, so every setting counts as unknown.

**The fix:** `Terrain3DMaterial::save()` in `src/terrain_3d_material.cpp` only removes settings while a terrain
uses the material.

**How to test it:** `sh tests/run-tests.sh terrain_material` saves a material without a terrain.

**Without the patch:** close the map tabs before moving or renaming files and before "Save All Scenes".

## Saving converts a whole map

A map's terrain is split into square regions, one file each (`world/<map>/heightdata/terrain3d_*.res`), with
the heights, painted textures and colours. Each file has a format version. Terrain3D 1.1.0 reads the older
formats, but always writes format 1.10; its log says "will be upgraded to v1.100 upon save". The new format
mainly adds an empty slot for a compressed colour map.

The first save with 1.1.0 rewrites **all** terrain files of that map, even if nothing was edited (Tumauzd:
all 25). In that test the terrain itself stayed the same, and the files grew by about 0.1 %.

Git stores every rewritten file again, and the terrain files of all maps are about 217 MB. So do not convert
maps on purpose; each one converts when it is edited anyway. If you only looked at a map, do not save it.

Leave **Regions > Advanced > Color Compress Mode** off. It is experimental, and it stores a second copy of
the colours in every terrain file.

## Normal maps of the ground textures

Every ground texture needs a colour texture (`<name>_dh`, height in the alpha channel) and a normal map
(`<name>_nr`, roughness in the alpha channel), both in `assets/textures/terrain_new/packed/<name>/`. All normal
maps of a map must have the same size, format and mipmap setting: 1024 px, VRAM compressed, with mipmaps.

**If the normal map is missing,** Terrain3D generates a flat one and saves it inside the texture list, with new
IDs on every save. Until 2026-12-23 that was the case for 10 or 11 textures per map: the lists changed in git
with every save, and most of the ground had no relief.

**The texture lists are text files** (`world/<map>/mapscenes/terrain/terrain_assets_<map>.tres`), so git shows
what changed. If one suddenly has megabytes, a generated image is in it again: a normal map is missing.

**Where the `_nr_1024` files come from** (the older 512 px versions are still beside most of them):

- Grass, dry grass, forest, gravel, wheat: calculated from the height in the colour texture, because the old
  normal maps did not match the picture. Their roughness is our own estimate.
- Sandstone, sand, dirt, plowed field, pavement: the old normal maps, scaled up. Pavement had its green channel
  the wrong way round, and so did coal, which was 1024 px already; both are flipped. The plowed field's roughness looked inverted (shiny soil), so it was turned around.

**Adding a texture:** put both files in place, link the colour texture in the editor, save and close it. Then
run `sh tools/terrain/normals.sh` (report) and again with `--write`. `sh tests/run-tests.sh terrain_textures`
checks all maps. If the relief is too strong or too weak, change **Normal Depth** of that texture in the editor.

## Ground height in code

Use `terrain.data.get_surface_height(position)`, or `WorldMapScene.get_height_at()`. It blends the terrain
points around the position, so it matches the visible ground. Since 1.1.0 `get_height()` only returns the
raw value of a single point, so on slopes things would float or sink. Off the terrain the height is NaN:
check it with `is_finite()`.

## Water

All maps use planes with our own shader, `assets/packed/shaders/water_lite/water_lite.gdshader`. We do not
use the ocean that comes with Terrain3D.

## Updating the addon

1. Compare the new release with `addons/terrain_3d` and read its list of API changes.
2. Close Godot, delete the old folder and copy the new one in. Copying over the old one would leave files
   behind that the new version no longer has.
3. Check for each patch in `tools/terrain/patches/` whether the new version has the fix. If so, delete the patch
   and its section here. If any patch is left, build the libraries again (see "Our patched libraries"); otherwise
   keep the official ones.
4. Run the tests, then look at the ground, grass, water and parked vehicles on a few maps.
5. Place a single bush with one click (see "One click places one mesh").
