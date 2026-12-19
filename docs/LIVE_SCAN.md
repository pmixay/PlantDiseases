# Live scan: design and the admin-only closed test

**Status (2026-12-19): design only, nothing is built.** The first release target is a
closed test inside the normal Android app, visible only to accounts that hold the
community `admin` role. The roadmap item is in `ROADMAP.md`, P4.

Live scan points the camera at a plant and works on the video, not on one photo:

- boxes on every leaf it finds, kept on the leaf while the camera moves;
- the species above each plant;
- guidance: where to move the camera, what to show next;
- after a full pass, red boxes on the diseased leaves, each opening the help the app
  already has (disease guide, species card, AI Doctor, care plan).

Not part of the closed test: boxes on individual spots inside a leaf (phase 4), the
iPhone app, a public release, and training on anything live scan collects.

---

## 1. The safety rule carries over

The harm to avoid is the same as for photos: a **confident wrong diagnosis**. Video
makes it easier to commit, for two reasons, and the design answers both.

**Frames are not independent.** Ninety frames of one leaf from one spot are one
observation, not ninety. Averaging them makes the model look far more sure than it
is, the same mistake as a random split instead of a split by plant. Section 3.3
counts only views that are really new.

**A plant has many leaves.** If each leaf has a 3% chance of a false alarm, a 20-leaf
plant shows at least one false red box 46% of the time (1 - 0.97^20). The rule for
turning red is therefore set and measured per **plant**, not per leaf, and a box turns
red only after the server confirms it (section 3.4).

Every box has one of these states, and the colour changes only with hysteresis, so a
box never flickers:

| State | Look | When |
|---|---|---|
| Scanning | grey outline | found, not judged yet |
| Seen | white | judged, nothing worrying |
| Not sure | amber, pulsing | uncertain: the guide asks to look closer |
| Healthy | green | firm healthy verdict from enough independent views |
| Diseased | red | confirmed by the server, or (later, once measured) by enough independent confident views on the phone |

Before the track-level calibration in section 3.3 exists, the phone alone never shows
red.

---

## 2. Why most of the work runs on the phone

Timed on 4 CPU cores with ONNX Runtime and the 2.7.6 bundle (ledger #32), 2026-12-18:

| Model | Input | Time per run |
|---|---|---|
| Leaf detector (`detector.onnx`, YOLOv8n) | 640 x 640 | 48 ms |
| gamma classifier (`classifier_int8.onnx`, ViT-S/14) | 336 x 336, one view | 54 ms |
| Aqua student (`aqua_student.onnx`, MobileNetV3-Small) | 224 x 224 | 1.4 ms |

Streaming 10 frames a second to the server, each with a detector pass and four leaf
crops with flip TTA, needs about 5 s of compute per second of video: one 4-core host
could not keep up with a single user. So the phone tracks, finds and judges, and the
server only checks a few chosen frames.

---

## 3. Architecture: four loops at different speeds

| Loop | Speed | Where | Job |
|---|---|---|---|
| Tracking | every frame | phone | Camera pose and depth (ARCore / ARKit, phase 3); in 2D, plain frame-to-frame box matching |
| Finding | 5 to 10 per second | phone | Leaf detector, tracker (stable leaf IDs), blur check |
| Judging | each leaf, in turn | phone | Aqua on the leaf's crop, a per-leaf verdict built from independent views |
| Confirming | a few frames per scan | server | The served gamma pipeline on the best frame of each leaf that needs it |

### 3.1 Finding: the leaf detector on the phone

- **Model.** Today's detector (YOLOv8n, one class, `models/detector.onnx`) exported to
  TFLite by the notebook. The notebook already has an onnx2tf export environment for
  Aqua (`aqua_onnx_to_tflite`, `aqua_verify_tflite` in §1); the detector export reuses
  it, at 320 px (every phone) and 640 px (phones with a neural chip), with a parity check
  of boxes and scores against the ONNX graph. The export runs on the GPU machine like
  every other export.
- **Preprocessing parity.** The server letterboxes with Pillow's bilinear resize and
  grey 114 padding (`server/detector.py: letterbox`). The phone does the same with
  `util/PilResize.kt`, which already matches Pillow byte for byte, and gets its own
  parity test (as `PilResizeTest` does for Aqua). The Aqua audit of 2026-12-18 showed
  what a near-miss resize costs: top-1 changed on 3 to 4 of 20 photos.
- **Camera frames.** CameraX `ImageAnalysis` with `OUTPUT_IMAGE_FORMAT_RGBA_8888` and
  `STRATEGY_KEEP_ONLY_LATEST`, rotated by `imageInfo.rotationDegrees`, bound next to
  `Preview`. The analysis resolution is chosen so the detector's input is a downscale.
- **Later.** Retrain the detector on video frames (motion blur, half-visible leaves) as
  its own run, one knob, once the closed test has shown where it fails.

### 3.2 Tracker

- **2D (phases 1 and 2).** IoU matching with a constant-velocity box model, in the
  spirit of ByteTrack: high-score boxes first, low-score boxes only to keep existing
  tracks alive, a track dies after about 1 s unseen. A track is one leaf.
- **AR (phase 3).** Each track gets a world point from an ARCore hit test or the depth
  image. Matching then uses reprojection of that point, so a leaf keeps its ID when it
  leaves the frame and comes back.

### 3.3 Judging: one verdict per leaf from independent views

- Aqua runs on two or three track crops per frame, round robin, with the same
  preprocessing as today (`AquaClassifier`, now Pillow-exact).
- **Evidence ledger.** Each track keeps its best crop and a list of *independent*
  views. A new view counts only if the viewpoint really changed: in AR, the camera
  turned by about 15 degrees or more around the leaf, or its distance changed by about
  25%; in 2D, the crop's embedding moved past a threshold and the box size changed.
  Frames in between update the best crop and nothing else.
- **Quality weights.** Blur statistic (the same as `util/BlurGate.kt`), crop size
  (at least 160 px on the short side), exposure. A view below the floors is ignored.
- **Fusion and calibration.** The verdict is the mean of the independent views'
  probabilities, with a track-level temperature fitted on the closed test's labelled
  scans. Until that fit exists, phone verdicts can show grey, white, amber or green,
  never red.

### 3.4 Confirming: the server checks the best frames

- **What is sent.** For each leaf that needs it, the frame where that leaf is
  sharpest and largest, downscaled to a 1024 px long side like the photo upload
  (`util/UploadImageSanitizer.kt`). The guide has brought the camera close, so this
  frame is mostly that leaf.
- **What runs.** The served pipeline (`pipeline.analyze`), unchanged: the statistic
  notebook §6 measured. Running the classifier on cut-out crops instead would be a new,
  unmeasured statistic: on `val_realworld` (#32) crops alone scored 0.758 disease
  macro-F1 against 0.876 for the served vote.
- **Which leaves.** Every leaf that is amber or leans diseased on the phone, plus two
  random leaves the phone called healthy as an audit of on-device misses. At most 8
  frames per scan.
- **Species.** One whole-plant frame per plant through the existing identification
  path (`POST /api/identify`, PlantNet, the `plant_identification` quota). The species
  shows above the plant and on the result, through `SpeciesInfoCardView` (one species
  surface).
- **Cost.** One frame costs about one photo analysis (about 0.6 s on the 4-core host
  above), so a scan costs at most 8. During the closed test each confirm call uses one
  `gamma_analysis` unit, the cost of one scan; pricing for a public release is decided
  later.

### 3.5 Guidance

- **2D hints (phase 1).** From quality only: "closer" (crop under 160 px), "hold
  still" (blur), "more light" (exposure), "found N leaves, keep going".
- **Question-driven hints (phase 2).** When a leaf's top two classes are a known
  confusion, the guide asks for the view that separates them:
  - `pests` in the top two: "show the underside of this leaf";
  - `leaf_scorch_underwatering` against `nutrient_deficiency`: "show the lower, older
    leaves" (deficiency tends to start on old leaves);
  - `viral_disease`: "show the newest leaves".
- **Coverage (phase 3).** With AR, the space around the plant's anchor is split into
  sectors (12 around, 2 heights). The arrow points to the nearest sector that holds
  leaves not yet judged.
- **Stop rule.** Every leaf has a firm verdict or an honest "not sure" after 4
  independent views, and (in AR) at least 70% of sectors are covered; or 45 s have
  passed. People will not walk around a plant much longer than that.

### 3.6 Result and help

- The best whole-plant frame with every leaf's box in its final state, then one card
  per finding: the disease, how many leaves, the evidence crops.
- Tapping a red box opens the disease guide that already exists; the species card,
  AI Doctor (seeded with the findings) and the care plan are reused.
- In the closed test a live scan is **not** saved into the garden history, so it
  cannot move `PlantHealth` before its numbers are trusted.

### 3.7 Later: plant-level reasoning and rescans

- Where the damage sits says a lot: "3 of 14 leaves, all low, brown edges" points to a
  different cause than "clustered on new growth". This is the "from leaf classifier to
  plant doctor" step in `ROADMAP.md` (Later, 2.8).
- The classifier's embeddings can recognise the same leaf next week, so a rescan can
  say "2 new spots since last scan".

---

## 4. The closed test

### 4.1 Who gets it

Accounts that hold the community **`admin`** role (role grants live in the account
service and are managed from the staff panel). Moderators and experts do not get it.

### 4.2 The hidden button on the scan screen

- **View.** In `fragment_camera.xml`, a 48 dp `ImageButton` `btn_live_scan` at the top
  end of the preview, styled like `close_scan` (`bg_camera_pill`, white tint), with a
  new vector `ic_live_scan` and the content description `live_scan_open`
  ("Live scan (test)" / "Живой скан (тест)"). `android:visibility="gone"` by default.
- **When it shows.** Only on the scan tab (not `identifyMode`, not a plant-targeted
  scan with `targetPlantId`), for a signed-in account whose `GET
  /api/community/admin/me` answered `available: true` with `isAdmin`
  (`ForumRepository.staffMe()`, `StaffMe.isAdmin`). Anything else keeps it gone:
  a guest, a failed or offline request, `available: false`, any other role. No
  placeholder, no toast, no hint that something is hidden.
- **When it is checked.** In `CameraFragment.onResume`, the same way
  `ProfileFragment.refreshModerationRow` shows the Moderation row today.
  `CameraFragment` gets `ForumRepository` injected. A positive answer is kept in
  memory for 5 minutes so every tab switch does not cost a request; it is never
  written to disk.
- **The screen.** The button opens `ui/live/LiveScanActivity` (`exported="false"`).
  The activity asks `staffMe()` again on start and finishes if the answer is not admin.

### 4.3 The server decides, the button only hides

- Every live route depends on `deps.admin_required(m)`: 401 without a session,
  403 `admin_required` for any other role, 503 when roles cannot be read (it fails
  closed). The server caches roles for 60 s (`account_roles.ROLE_CACHE_SECONDS`), so a
  revoked admin loses access within a minute.
- Someone who unpacks the APK could at most open an empty screen: without the role
  there is no model to download and no confirmation.

| Route | Phase | Answer |
|---|---|---|
| `GET /api/live/manifest` | 1 | Like `/api/aqua/manifest`: `available`, `sha256`, the sidecar (input size, letterbox, thresholds) |
| `GET /api/live/model` | 1 | The detector TFLite bytes |
| `POST /api/live/confirm` | 2 | Up to 8 frames, each answered like `/api/analyze`; uses one `gamma_analysis` unit |

### 4.4 Model files

- The detector TFLite and its sidecar go into the bundle as a new artefact group
  (`live/detector_320.tflite`, `live/detector_640.tflite`, `live/classes.json`), bound
  by `bundle_manifest.json` like every artefact, all or none, as `bundle.py` already
  does for the Aqua group. `tools/verify_bundle.py` grades it.
- The server serves the files from `LIVE_STATIC_DIR`, in production the bundle's own
  `live/` folder (a new setting in `deploy/compose.yml`, the same pattern as
  `AQUA_STATIC_DIR`). Never committed, never in the APK.
- The app downloads them into `filesDir/live/` with the SHA-256 check that
  `AquaModelManager` uses. Aqua itself is reused as installed; live scan needs it.

### 4.5 What ships in the build

- The code ships in the normal release build: there is no staging variant and no
  separate flavour. The gate is the role.
- Strings are bilingual like every other string, and follow the typography rules.
- iPhone: not part of the closed test. When the Android button ships, `ios/README.md`
  gets a line in its list of differences.

### 4.6 Privacy

- **Phase 1** sends nothing but the model download: frames stay on the phone.
- **Phase 2** sends up to 8 frames per scan, the same kind of data as a photo scan,
  never video. They follow the same consent as scans for the training store.
- **Before any public release** the data disclosure is reviewed and, if it changes,
  `android/app/src/main/assets/privacy_policy.html` and the hosted `privacy.html` are
  updated together.
- **Test measurements stay local.** The live screen has a debug overlay (frames per
  second, milliseconds per stage, TFLite delegate, thermal status) and can export a
  session report as JSON through the share sheet: device model, timings, track counts,
  verdicts, no images. Nothing new is sent to the server's telemetry.

### 4.7 What the closed test has to answer

Fix the target numbers before the test starts, not after.

| Question | Measured by |
|---|---|
| Does it run? | Per device: detector ms at 320 and 640 px, sustained fps over a 45 s scan, thermal status, memory |
| Does tracking hold? | Tracks per real leaf (ID switches) in the session reports |
| Is the phone honest? | Agreement of phone verdicts with server confirmation; the miss rate on the audit leaves |
| Are red boxes safe? | False red rate per plant on at least 50 plants that testers label (healthy or the true disease), with an interval |
| Is it usable? | Median time to finish a pass, share of scans finished |

---

## 5. Phases

| Phase | What it delivers | Rough size |
|---|---|---|
| 0. Gate and skeleton | The hidden button, `LiveScanActivity` with Preview + ImageAnalysis, the debug overlay, the live routes returning `available: false` | about 1 week |
| 1. Live leaf finder (2D) | Detector TFLite export (one GPU run), tracker, boxes, quality hints, session report | 4 to 6 weeks |
| 2. Per-leaf verdicts | Evidence ledger, question-driven hints, `/api/live/confirm`, the result screen with leaf boxes, a labelled set of 300 to 500 scans for track-level calibration | 6 to 8 weeks, mostly data |
| 3. AR | ARCore on Android, boxes anchored in 3D, coverage arrows, rescans | 2 to 3 months |
| 4. Spot-level boxes | A spot detector and thousands of hand-drawn spot boxes; a soft heatmap first, labelled as approximate | 3 to 4 months, mostly labelling |

Phase 3 on Android needs its own camera path: ARCore and CameraX cannot share the
camera. The app must declare ARCore as **optional** (`com.google.ar.core` set to
`optional` in the manifest), so it still installs everywhere. Phones without Google
Play Services for AR, which includes many RuStore phones, keep the 2D mode.

---

## 6. Hardware

**Server.** The closed test (a few admins) fits the current host, with the inference
slot held for up to about 5 s per scan. A public release needs about 8 CPU cores and
8 to 16 GB of RAM; frontier confirmation costs about 4 times gamma per frame. A GPU
only makes sense for streaming video, which this design avoids.

**Phone** (the phone timings are estimates; the closed test measures them):

| Tier | Phones | Runs |
|---|---|---|
| 2D live (phases 0 to 2) | Every phone the app supports: Android 12+ with 4 GB RAM | Detector at 320 px, 5 to 10 fps, on CPU or GPU delegate; Aqua a few ms per leaf |
| AR (phase 3), Android | Android 12+ with Google Play Services for AR, 6 GB RAM, an upper-mid chip from 2021 or later (Snapdragon 778G or 7 Gen 1, Dimensity 1080, Tensor class) | Detector at 640 px on the neural chip or GPU |
| AR (phase 3), iPhone | Every iPhone on iOS 18 (XS / XR and newer): all have ARKit and a Neural Engine; LiDAR on Pro models helps, not required | Same, through Core ML |

The whole live session (camera buffers, AR session, models) should stay within 300 to
500 MB; 45 s scans are short enough for thermals.

---

## 7. Where the code goes

Screens are activity + controller + repository (no ViewModel). Everything that is not
a view is plain Kotlin and tested on the JVM.

**Android**

| File | What |
|---|---|
| `ui/camera/CameraFragment.kt`, `res/layout/fragment_camera.xml` | The hidden button and the admin check |
| `ui/live/LiveScanActivity.kt`, `LiveScanController.kt`, `res/layout/activity_live_scan.xml` | The live screen |
| `ui/live/LiveOverlayView.kt` | Boxes, states, arrows, debug overlay |
| `util/live/LeafDetector.kt` | LiteRT detector, letterbox through `PilResize` |
| `util/live/LeafTracker.kt`, `EvidenceLedger.kt`, `Guidance.kt` | Tracking, fusion, hints (pure Kotlin) |
| `util/live/LiveModelManager.kt` | Download and SHA-256 check, like `AquaModelManager` |
| `data/repository/LiveScanRepository.kt` | Manifest, model, confirm |
| `res/values/strings.xml`, `values-ru/strings.xml` | EN and RU strings |
| Tests | `LiveScanGateTest` (Robolectric, `@Config(sdk = [33])`: gone for a guest, an error, `available: false` and non-admins, shown for an admin), `LeafTrackerTest`, `EvidenceLedgerTest`, `GuidanceTest`, a letterbox parity test against Pillow digests |

**Server**

| File | What |
|---|---|
| `routes_live.py` | `register(router, m)`, the three routes, each behind `deps.admin_required(m)` |
| `bundle.py`, `tools/verify_bundle.py` | The `live` artefact group |
| `tests/test_live_routes.py` | 401, 403, 503 (roles unavailable) and 200 for each route |
| `tests/app_contract.py` | A `ROUTES` entry per route the app calls |
| `openapi.json` | Regenerated with `tools/export_openapi.py` in the same commit |
| `pyproject.toml` | `routes_live` in both mypy override lists |
| `deploy/compose.yml` | `LIVE_STATIC_DIR` |

**Notebook.** The detector TFLite export and its parity check, edited with `nbtool.py`
and run on the GPU machine (never locally).
