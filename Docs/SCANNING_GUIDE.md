# Scanning guide

## Pick the right object

Works well: matte, textured, rigid objects between roughly 10 cm and 2 m: rocks, shoes, statues, food, tools, furniture, toys, wood, fabric.

Works poorly: shiny metal, glass, mirrors, glossy plastic, plain white or black featureless surfaces, very thin parts (wires, leaves, fur), objects that move.

## Set up

- Light: bright and **even**. Overcast daylight or several lamps. Avoid hard shadows, direct sun and a single spotlight.
- Surface: matte and non-reflective, with some texture (a newspaper or patterned cloth under the object helps tracking).
- Space: you must be able to walk all the way around the object.
- Battery: start above 50 % or plug in. Reconstruction is heavy.
- Storage: IRL Export checks before scanning. With the default *Standard* profile it needs 4.5 GB free to start a scan and 1.5 GB to reconstruct. Apple's scanner itself refuses to start below about 4 GB, so no profile goes lower (Compact uses exactly 4 GB). Below 6 GB the app warns that space is low.

## In the app

1. **New Scan** › enter a name › choose a preset:
   - **Game Prop**: 2 guided passes. Less storage, faster. Good for props seen at normal game distances.
   - **Detailed Asset**: 3 guided passes plus an optional flip pass for the underside, and more sensitive feature matching during reconstruction. More storage and time.
   Both reconstruct at Apple's on-device *reduced* detail level. Polygon count depends on the object; it is not fixed.
2. **Detect** (big centre key): aim at the object, centred. A box appears around it.
3. Adjust the box by dragging its edges so it encloses the whole object and nothing else. **Reset Box** starts detection again.
4. **Start** (centre key): walk slowly around the object. Photos are taken automatically; the PHOTOS counter on the status strip shows the real number taken. The dial around the object fills as coverage improves.
5. When the dial completes, IRL Export shows **Pass complete** with a point cloud of what has been captured and where photos were taken. Choose:
   - **Start Pass 2 / 3**: raise (or lower) the camera as instructed and circle again.
   - **Flip Object & Scan Underside** (Detailed Asset): only for rigid, textured objects. Skip it if the scanner says the object is not flippable.
   - **Finish & Reconstruct** when you have done the recommended passes.
6. Watch the guidance lines at the top. They come straight from the scanner: too dark, too fast, too close, too far, object out of view, tracking limited.
7. **Pause** (right key) stops automatic capture (e.g. to reposition). **Shot** (left key) takes a manual photo.
8. Reconstruction starts automatically after all images are saved. Keep IRL Export open; progress, stage, elapsed time and estimated time remaining are real values reported by RealityKit.

## When something goes wrong

- **Cancel during scanning** discards the capture.
- **Cancel during reconstruction** lets you keep the capture (to reconstruct later from the Library, no rescanning) or delete it.
- **App closed, crashed or iPhone too hot during reconstruction:** on next launch the capture appears in **Library › Captures awaiting reconstruction**. Tap **Reconstruct**.
- **Interrupted scan:** if at least 10 images were saved, it is also offered for reconstruction; otherwise it is cleaned up.
- **Low storage during a scan:** if free space drops below the critical level, IRL Export finishes the scan early so the images already taken are kept.

## Previewing and exporting

- The model screen shows an interactive textured preview (drag to rotate, pinch to zoom, double-tap to reset) and a **View 3D** button for Apple's full-screen viewer with AR mode.
- Statistics: file size, approximate dimensions in metres, vertex/triangle/mesh/texture counts where readable.
- **Export**: native Share Sheet (Save to Files, Mail, OneDrive, Google Drive, etc.).
- **Save USDZ** (Options): puts a copy where Windows can fetch it over USB (see the game-engine workflow).
- **OBJ (Beta)** (Options): OBJ + MTL + extracted textures in `Exports/<name>_OBJ/`. The app tells you whether the result is textured or geometry-only.
