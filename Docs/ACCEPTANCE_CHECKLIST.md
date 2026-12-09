# Physical-device acceptance checklist

Two different kinds of verification exist, and they must not be confused:

| Kind | Proves | Where |
|---|---|---|
| **Compilation verification** | The code builds for iOS devices and the unit tests pass on the Simulator | GitHub Actions run (green tick, IPA artifact, test summary) |
| **Hardware testing** | The camera, LiDAR, Object Capture, on-device reconstruction, preview and export actually work | Your iPhone 16 Pro Max, using this checklist |

A green build does **not** prove that scanning works. Only this checklist does. Note the result (✅ / ❌ + what happened) for each line and bring failures back to the Claude thread.

## A. Install and launch

- [ ] A1. The Actions run is green; the IPA artifact downloads and extracts.
- [ ] A2. Sideloadly installs the IPA without errors.
- [ ] A3. After Developer Mode + trust, IRL Export opens to the Home screen (translucent violet casing, circuit board, green LCD panels and the IRL EXPORT wordmark).
- [ ] A4. Home shows "On-device scanning and reconstruction available" and a storage figure close to *Settings › General › iPhone Storage*.
- [ ] A5. Settings › Hardware diagnostics: ObjectCaptureSession **Supported**, PhotogrammetrySession **Supported**, LiDAR scene depth **Supported**; a maximum image count is shown.

## B. Camera permission

- [ ] B1. First **Start Scan** shows the iOS camera prompt with IRL Export's explanation.
- [ ] B2. Choose **Don't Allow** → the flow shows *Camera access needed* with **Open Settings**, which opens IRL Export's settings page.
- [ ] B3. Allow camera there, return, start a new scan → the camera view appears.

## C. Native scanning

- [ ] C1. The live camera view appears inside the native Object Capture interface (not a custom mock).
- [ ] C2. **Detect** (big centre key) shows a bounding box around the object; it can be resized by dragging; **Reset** (left key) works.
- [ ] C3. **Start** (centre key): photos are taken automatically; the counter increases; the native dial fills.
- [ ] C4. Moving fast / covering the camera / dim light produce the matching guidance lines at the top.
- [ ] C5. **Pause** (right key) stops automatic capture (counter stops); **Resume** continues; **Shot** (left key) adds a photo.
- [ ] C6. Auto-lock does not trigger during the scan (with *Keep screen awake* on).

## D. Multiple passes

- [ ] D1. Completing the dial shows **Pass 1 complete** with a point cloud and camera positions.
- [ ] D2. **Start Pass 2** resumes scanning; the top bar shows *PASS 2 / 2* (Game Prop) or *PASS 2 / 3* (Detailed).
- [ ] D3. Detailed Asset offers **Flip Object & Scan Underside**; after flipping, scanning continues (the native view may ask you to frame the object again; use Detect / Start on the centre key if shown).
- [ ] D4. **Keep scanning this pass** returns to scanning without starting a new pass.

## E. Offline reconstruction

- [ ] E1. Turn on **Airplane Mode** before finishing a scan.
- [ ] E2. **Finish & Reconstruct** → "Saving images…" → Reconstruction screen. Percentage and stage change over time; elapsed time counts; an estimate appears when RealityKit provides one.
- [ ] E3. Reconstruction completes in Airplane Mode (proves on-device processing).
- [ ] E4. The model screen opens automatically.

## F. Textured USDZ and preview

- [ ] F1. The preview shows the **textured** model (colours from the photos, not grey).
- [ ] F2. Drag rotates, pinch zooms, double-tap resets.
- [ ] F3. **View 3D** opens the system viewer; *AR* mode places the model at real-world size.
- [ ] F4. Statistics show file size, plausible dimensions (compare with a tape measure, ±10 %), vertex and triangle counts (or "—" if unreadable).

## G. Export

- [ ] G1. **Export** (green key on the model screen) opens the Share Sheet; *Save to Files* saves a file named after the object (e.g. `Mossy_Rock.usdz`).
- [ ] G2. **Save USDZ** (Options) → the file appears in *Files › On My iPhone › IRL Export › Exports*.
- [ ] G3. Apple Devices on Windows › Files › IRL Export shows `Exports` and can save the file to the PC.
- [ ] G4. Blender imports the USDZ with textures (Import Textures: Packed) at correct scale.
- [ ] G5. Blender → GLB → Godot shows the textured model.
- [ ] G6. **OBJ (Beta)** (Options): note the label IRL Export reports (*textured* or *geometry-only*). Import the OBJ in Blender and record whether the texture appears.

## H. Cancellation

- [ ] H1. Cancel during scanning → confirm → returns Home; the capture does not appear in the Library; *Settings › Unfinished captures* does not grow.
- [ ] H2. Cancel during reconstruction → **Stop and Keep Capture** → Library shows it under *Captures awaiting reconstruction*; **Reconstruct** completes it.
- [ ] H3. Cancel during reconstruction → **Stop and Delete Capture** → nothing remains.

## I. Interruptions and recovery

- [ ] I1. During reconstruction press the Home button / swipe home for 1–2 minutes, then return. Either it continued, or it reports *Interrupted* with **Retry Reconstruction** that works.
- [ ] I2. During reconstruction force-quit IRL Export. Relaunch: Home shows a recovery notice; Library offers **Reconstruct**; it completes.
- [ ] I3. Receive a call or lock the phone during scanning; return; scanning resumes or fails with a clear message.

## J. Persistence and cleanup

- [ ] J1. Force-quit and relaunch: all models are still in the Library with names, previews and statistics.
- [ ] J2. After a successful reconstruction, *Settings › Unfinished captures* returns to (near) zero: temporary images and checkpoints were deleted.
- [ ] J3. With *Keep original capture images* **on**, a new model shows *Kept source images* in Settings and **Delete Kept Source Images** on its model screen; deleting it keeps the model.
- [ ] J4. Rename a model; the new name persists after relaunch and is used for the exported file name.
- [ ] J5. Delete a model: a destructive confirmation appears first; after confirming it is gone and storage is freed.

## K. Consecutive scans and limits

- [ ] K1. Three scans in a row without restarting the app all reconstruct successfully.
- [ ] K2. **New Scan** is disabled while a scan or reconstruction is running (no duplicate sessions).
- [ ] K3. Settings › Low-storage profile *Cautious* on a phone with less free space than its 2.5 GB minimum: **Start Scan** is disabled with an explanation.
- [ ] K4. After a long reconstruction, Settings › Thermal state; if it reached *Serious*, the warning appeared during reconstruction.

## L. Design (compare with the kit's approved references)

- [ ] L1. Home matches reference 04: wordmark header with status LED, menu LCD with cube illustration and real free space, NEW SCAN key, RECENT MODELS LCD with your real models, speaker grille and D-pad.
- [ ] L2. D-pad: up/down move the highlighted entry on Home and in the Library; the centre key opens it.
- [ ] L3. Scanner matches reference 01: SETUP / SCAN / PROCESS pills, status strip (LED, pass, photos), live camera inside the viewport in true colour, big centre key that changes Detect → Start → Finish.
- [ ] L4. Reconstruction matches reference 03: RECONSTRUCTING… with 2/3, cube in brackets, segmented bar (indeterminate until RealityKit reports progress), CAPTURE / PROCESS / EXPORT lights, stop key, CANCEL key with confirmation, session LCD.
- [ ] L5. Model screen matches reference 06: SCAN COMPLETE only straight after a successful scan, full-colour 3D viewport, real stats ("Unavailable" where unknown), VIEW 3D and green EXPORT keys, Library / New Scan / Settings keys.
- [ ] L6. Library matches reference 02: MODEL LIBRARY with item count and free space, highlighted row, storage segments, Scan and Export keys.
- [ ] L7. With Settings › Accessibility › Larger Text turned up, text stays readable and screens scroll rather than clip.
