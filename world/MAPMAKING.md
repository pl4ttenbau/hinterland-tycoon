

### Re-Generate Vegetation Billboards

```bash
python3 /home/cornelinux/.godotproj/hinterland-tycoon/tools/billboards/tree_billboard.py \
  /home/cornelinux/.godotproj/hinterland-tycoon/assets/meshes/nature/tree2_oak/tree2_oak.tscn \
  --blender /home/cornelinux/Apps/Blender5/blender \
  --output /home/cornelinux/.godotproj/hinterland-tycoon/assets/meshes/nature/tree2_oak/billboard_oak.png \
  --size 512 --force
```

```bash```
/home/cornelinux/Apps/Godot_v4.7.2-stable_linux.x86_64 \
  --headless \
  --path /home/cornelinux/.godotproj/hinterland-tycoon \
  --script res://tools/billboards/configure_tree_billboards.gd \
  -- --no-mcp --rebuild-scenes
```

### Regenerate Mineral Maps

Open a world scene and select **EditorObjects → EditorResourceTraces** in the
scene tree. Set **Metres Per Pixel** if needed (default **4**) and click
**Regenerate Mineral Maps**. The editor uses the terrain and paint currently
loaded in the open scene.

The command-line tool reads the saved map. Run it from the project root with
the world key.

```bash
tools/minerals/generate-minerals.sh mpsb
```

Both write the mineral PNGs and `minerals.json` to
`.godot/mineral-maps/<world>` by default. The JSON records the world X/Z
origin, image size, sampling resolution, and richness counts. The images are
previews of the same seeded geology sampled during gameplay.

### Place And Move Residences

The houses of a map are saved in `world/<map>/mapscenes/residences_<map>.tscn`,
which the world scene shows as **Residences**. That scene has no terrain, so
houses are placed and moved in the world scene's **EditorCache**:

- **New house:** drag an `editor_<house>.tscn` into **EditorCache**, move it into place
  and press **Assign Nearest Town** in its Inspector. The house gets the town of the
  nearest other house; **Placed Town Num** can still be changed by hand.
- **Height:** **Place On Ground** in the house's Inspector sets it onto the terrain
  below or above it. On a slope you may want to lower it a little afterwards.
- **Move a saved house:** choose **Select Object** in the HinterlandTycoon panel and
  double-click the house (or click it and press **Edit In Cache** in its
  Inspector). Its copy appears in the cache and the saved house is hidden. Deleting the copy
  brings the saved house back.
- **Save:** press **Save Residences** on the **EditorCache**, then save the world
  scene with Ctrl+S. Houses still in the cache do not appear in the game.
- **Folders for new towns:** open the residences scene, select its root and press
  **Generate Town Folders**. It reads the saved `towns_<map>.tscn` and only adds
  missing folders. **Save Residences** also creates the folders it needs.
- **Remove a saved house:** delete it in the residences scene itself, and close
  that scene's tab before saving from the cache again.
