# Deviations from the source design

android-3dscan started from two inputs: a design conversation ("Android Smartphone 3D Scanning Algorithms") and an MVP archive targeting one phone (`holoscan-core-mvp-sm-n970f.zip`, Samsung Galaxy Note10, Exynos 9825, arm64 only, API 31). This file lists where the implementation differs from them and why. Items marked **open** are known gaps.

## Scope and naming

| Source | Here | Why |
|---|---|---|
| Name "HoloScan" | android-3dscan | "Holoscan" is NVIDIA's sensor-processing SDK; a FLOSS project should not collide with it |
| One phone (SM-N970F), arm64-v8a, API 31 | minSdk 21 (Android 5.0) to targetSdk 35, ABIs arm64-v8a, armeabi-v7a, x86, x86_64, 16 KB page aligned | The goal is as many Android versions and devices as possible, vendor and architecture agnostic |
| `rig_profile.toml` | `profiles/*.json` | No TOML parser in the Python standard library before 3.11 and none in the NDK; JSON needs no dependency on either side |
| Kotlin + WebView HUD + touch overlay | Java with a status line and one button (scans are normally driven by intents), no WebView | No Kotlin runtime or AndroidX dependency; no WebView keeps the app free of the INTERNET permission and of a large attack surface |
| Signed APK in CI | Debug and release-unsigned APKs | A FLOSS repository cannot hold a release key; users sign their own builds |

## Capture path

| Source | Here | Why |
|---|---|---|
| "3-ring" access: Ring 0/1 kernel IIO and vendor HALs, Ring 2 public APIs | Public SDK/NDK only (Camera2, `ASensorManager`) | Kernel IIO nodes and vendor HALs need root or a vendor signature and differ per device; they defeat vendor agnosticism. Nothing in the pipeline depends on them |
| Sensor direct channel (`ASensorDirectChannel`, shared memory) | `ASensorEventQueue` on a dedicated looper thread at the sensor's minimum delay (the manifest declares `HIGH_SAMPLING_RATE_SENSORS`, which API 31+ requires above 200 Hz) | The direct channel is optional and unsupported on many devices; the queue works on every API level. **Open**: optional direct channel where available |
| Simultaneous multi-camera (logical camera, wide + ultrawide stereo) | One camera per scan | Concurrent physical streams are vendor-specific (`LOGICAL_MULTI_CAMERA` support varies) and the extrinsic calibration they need is not available generically. **Open**: multi-camera capture where `getConcurrentCameraIds` allows it |
| Zero-copy `AHardwareBuffer` frames | The Y plane is copied once into a bounded native queue (12 slots) | `AImageReader` with hardware buffers needs API 26; one copy of the luma plane is cheap and keeps API 21 support. A full queue drops and counts frames; the camera callback never blocks |
| Gyro blur gate (drop frames above a rate threshold) | Every frame is recorded with `gyro_norm_rad_s`; the host decides | Dropping on the phone loses data irrecoverably; the threshold depends on exposure and resolution |
| OIS compensation | OIS shifts are recorded (API 33+) but not used | Units and sign of `OisSample` shifts vary across devices; using them without per-device validation would add error. **Open** |
| Frames before AE/AF convergence | Not recorded: recording starts after the lock settles. The report's `duration_ms` is the requested value; `recorded_ms` is measured | Exposure changes break photometric consistency for dense matching |
| Intrinsics | `LENS_INTRINSIC_CALIBRATION` (API 23+) rescaled to the payload assuming a centred crop of the pre-correction active array, else a rig profile, else a spec-sheet estimate | Many phones (including the SM-N950F) publish no calibration |

## Reconstruction

| Source | Here | Why |
|---|---|---|
| Tightly coupled VIO (filter or sliding window) | Offline batch: gyro attitude, rolling-shutter SfM with gyro rotations, a loosely coupled accelerometer scale as the initial value, then one tightly coupled visual-inertial bundle adjustment (pixels and preintegrated accelerometer rows share the camera centres) | The capture is processed after the scan, so a batch solution is both simpler and more accurate than a real-time filter |
| SGM on rectified stereo pairs | SGM (Census 5×5 cost, 8 paths) over the depth labels of a multi-view plane sweep that projects with per-row rolling-shutter poses, then a noise-relative texture mask and a multi-view consistency filter (agreement with ≥ 2 neighbouring keyframes) | Rectification assumes global-shutter pinhole pairs; a phone moving during readout breaks that assumption |
| Marching cubes | Marching tetrahedra on a voxel-hash TSDF | No case tables (which are a common source of transcription bugs), watertight by construction |
| Camera-IMU lever arm | Assumed zero | 1–2 cm on a phone; it biases the accelerometer by ω²r, negligible at handheld rates ([UNITS.md](UNITS.md)) |
| Front cameras | `R_dc` derived for `LENS_FACING_FRONT` | **Open**: not verified on hardware |
| Camera centre of a rolling-shutter row | Visual-only BA: linear interpolation between frame anchors. VI-BA: the row's frame anchor plus the accelerometer-integrated displacement within the frame | Hand tremor (6–12 Hz) is sampled at ~3 points per period by 30 fps anchors, so no interpolation follows it; BA then inflates the anchors' high-frequency motion and a scale fitted to those positions comes out 9–11 % low on synthetic data and 10–30 % low on the twin, worse the better BA converges. The accelerometer measures that motion directly |
| Scale from accelerometer | Initial value: maximum-likelihood fit with the visual positions as noisy measurements of a free trajectory (variance-component estimation). Final: the VI-BA, with its posterior standard deviation reported | Regressing the accelerometer on visual displacements is an errors-in-variables problem that attenuates the scale |
| Camera-IMU offset `t_d` | Estimated inside the VI-BA (preintegrated terms linearised in `t_d`), with a weak 50 ms prior | From images alone `t_d` is nearly unobservable: per-frame positions absorb it, and under constant attitude it is exactly unobservable. The accelerometer rows make it observable |
| Bundle adjustment solver | Levenberg–Marquardt with analytic Jacobians (forward differences only for `b_g`, `t_d`), Huber IRLS on 2-D pixel errors, points eliminated by Schur complement, track-level outlier rejection (σ-relative thresholds, a track goes when > 10 % of its observations are outliers) | A generic trust-region solver with finite-difference sparse Jacobians reported convergence while barely moving from its start |

## Verification

| Source | Here |
|---|---|
| "Verified" C++ invariants compiled in the sandbox | Core unit tests in CI on Linux x86_64 and arm64, Windows and macOS |
| Lean 4 skeleton (never run by its author, imported Mathlib) | Core Lean only, no Mathlib; every theorem builds, a grep gate rejects `sorry`/`admit`/`axiom`/`native_decide`, and an axiom audit allows only `propext`, `Quot.sound`, `Classical.choice` ([lean/README.md](../lean/README.md)) |
| Vulkan probe on a Mali-G76 | Vulkan 1.1 compute loaded at run time; bit-exact parity of the GPU and CPU Census 5×5 on Mesa lavapipe in CI, with a negative control that must fail |
| Tests on the phone | The sim3d SM-N950F digital twin over real adb (install, intents, files, pull), plus Android emulators API 21–35 in CI |

## The twin is kinder than a phone

A twin pass shows that the software, file formats and app flows work end to end. It does not show the accuracy of a physical phone. In particular:

- **Resolution**: `scan3d twin-e2e` renders 640×480 (CPU ray tracer); the app records 1280×720. At 320×240 the per-frame hand tremor (~0.9 px) falls below the tracking noise (~1.2 px), and the accelerometer scale comes out 12–17 % low.
- **Scene**: a textured synthetic object with ideal Lambertian shading; no specular highlights, no auto-exposure drift, no lens distortion.
- **Motion**: a helical orbit (one loop in 20 s) with multi-sine tremor at 5.9–11.3 Hz; real hands are broadband and less regular.
- **IMU**: modelled bias, noise, misalignment and scale; no temperature drift, no sensor-hub batching jitter.
- **Timing**: an injected 3 ms camera-IMU offset; real offsets can be larger and drift.
