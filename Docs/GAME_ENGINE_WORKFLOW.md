# Getting models onto Windows and into your game

AirDrop does not exist on Windows. Use one of these.

## 1. Move the file to the PC

### Option A: USB with the Apple Devices app (no cloud)

1. In IRL Export, open a model › **Save USDZ** (Options) (or **OBJ (Beta)**).
2. On Windows 10/11 install **Apple Devices** from the Microsoft Store (or use iTunes from Apple's site; it has the same *File Sharing* feature).
3. Connect the iPhone by USB, unlock it, open Apple Devices › your iPhone › **Files** › **IRL Export**.
4. Open the `Exports` folder, select the files, click **Save** and choose a folder on your PC.

Reference: Apple, *Use Apple Devices to share files between your Windows computer and your iPhone or iPad* (support.apple.com/120402).

### Option B: Share Sheet to a cloud drive you already use

Model screen › **Export** › choose **OneDrive**, **Google Drive** or **Dropbox** (their iPhone apps must be installed) › download on the PC. IRL Export itself never uploads anything; this is your choice per file.

### Option C: Email to yourself

**Export** › **Mail/Outlook/Gmail**. Fine for typical models (roughly 5–30 MB).

### Option D: Files app + USB stick

iPhone 16 Pro Max has USB-C: plug in a USB-C stick, **Export** › **Save to Files** › the stick.

## 2. Blender (USDZ → GLB/glTF)

1. **File › Import › Universal Scene Description (.usd\*)** and choose the `.usdz` file.
2. In the import options, set **Import Textures** to **Packed** (textures stored inside the .blend) or **Copy** (requires saving the .blend first; textures go to `//textures`). With *None*, textures may not resolve.
3. Check the material in the *Shading* workspace: base colour, normal and (if present) roughness/occlusion maps connected to the Principled BSDF.
4. Scale: Object Capture models are in real-world metres, the same as Blender's default unit.
5. Clean-up for games (optional):
   - Select the object › *Object › Set Origin › Origin to Geometry*, then move it so it rests on the ground plane (Z = 0).
   - *Object › Apply › All Transforms*.
   - For lower-poly LODs add a **Decimate** modifier (Collapse, ratio 0.5 or 0.25) and apply it. UVs and textures are preserved.
6. **File › Export › glTF 2.0 (.glb/.gltf)**: Format **glTF Binary (.glb)**, *Include › Selected Objects*, *Materials › Export*, *Images › Automatic*. Export.

### OBJ instead of USDZ

**File › Import › Wavefront (.obj)** and pick the `.obj` in the `<name>_OBJ` folder. Keep the `.obj`, `.mtl` and texture images together. If IRL Export labelled the export *geometry-only*, assign the texture manually or use the USDZ.

## 3. Godot 4

1. Copy the `.glb` into your Godot project folder (e.g. `res://assets/props/`).
2. Godot imports it automatically. Double-click it to open the **Advanced Import Settings**:
   - Select the mesh › **Physics** › *Generate* › choose *Static* and a collision shape (*Simplified Convex* for props, *Trimesh* for static level geometry).
   - **Generate LODs** is on by default.
3. Drag the `.glb` into a scene, or instance it from code.
4. The textures come across as a `StandardMaterial3D` (albedo, normal map, and ORM if present).

## 4. Unity

- Recommended: export **FBX** from Blender (*File › Export › FBX*, *Path Mode: Copy* and click the embed-textures toggle next to it) and drag it into the Unity *Project* window.
- Or export GLB and install Unity's **glTFast** package (*Window › Package Manager*) to import `.glb` directly.
- Units: 1 Unity unit = 1 m, matching the model.

## 5. Unreal Engine 5

- *Content Browser › Import* accepts **glTF/GLB** (Interchange) and **FBX** from Blender. Unreal uses centimetres; the importers convert from metres automatically.
- Turn on *Generate Lightmap UVs* if you use static lighting, and *Nanite* for dense scans if you prefer to skip manual decimation.

## Texture notes

Object Capture's reduced level bakes a colour (diffuse) map plus normal and ambient-occlusion maps (Apple documents 2048 × 2048 for the reduced level). Keep the normal map connected: it carries much of the surface detail.
