# android-3dscan

Vendor-agnostic 3D scanning with Android phones. A thin capture app records Camera2 frames and IMU samples into a standard [MCAP](https://mcap.dev) file. A portable C++ core and Python tools turn that file into rolling-shutter visual-inertial poses, dense depth and a metric mesh.

- **Any Android phone from 5.0 (API 21) to 15 (API 35)**, on arm64-v8a, armeabi-v7a, x86 and x86_64. The APK is 16 KB page aligned. It uses only public SDK/NDK APIs: no root, no vendor SDK, no Google Play Services, no AndroidX and no INTERNET permission.
- **Portable core**: C++17 with a C ABI and no dependencies. It builds on Linux (x86_64, arm64), Windows, macOS and the Android NDK. An optional Vulkan 1.1 compute backend is loaded at run time and is bit-exact with the CPU path.
- **Open formats**: captures are MCAP (profile `scan3d`, [docs/FORMAT.md](docs/FORMAT.md)); outputs are TUM trajectories, JSON and PLY.
- **Verified**: core unit tests run on four platforms, Vulkan parity is checked on Mesa lavapipe, the APK runs on emulators from API 21 to 35, and the scanner maths is proved in Lean 4 with an axiom audit. The full chain (APK install, scan intent, capture, reconstruction, gates) runs end to end against the [sim3d](https://github.com/Foadsf/sim3d) Galaxy Note8 digital twin over real adb.

Status: early. The pipeline works end to end on the twin; it has not yet been validated on physical phones. See [docs/SPEC_DEVIATIONS.md](docs/SPEC_DEVIATIONS.md) for what is open.

## Quick start

Install the APK from [Releases](https://github.com/Foadsf/android-3dscan/releases/latest): download `scan3d-<version>.apk` on the phone and open it (allow "install unknown apps"), or `adb install -r -g scan3d-<version>.apk`. One universal APK covers all four ABIs. It is signed with a debug key, so it installs directly but is not a Play Store build.

Or build the app yourself (JDK 17 and an Android SDK with NDK 26.1.10909125):

```sh
cd android && ./gradlew assembleDebug
adb install -r -g app/build/outputs/apk/debug/app-debug.apk
```

Scan from the shell (or press the button in the app):

```sh
adb shell am start -n io.github.foadsf.scan3d/.ScanActivity --es action scan --es run_id demo --ei duration_ms 6000
adb pull /sdcard/Android/data/io.github.foadsf.scan3d/files/scan_demo.mcap
```

Reconstruct on a computer (Python 3.10 or newer, CMake, a C++17 compiler):

```sh
cmake -S core -B build/core -DSCAN3D_VULKAN=OFF && cmake --build build/core --config Release
pip install -e "./python[test]"
scan3d inspect scan_demo.mcap
scan3d recon scan_demo.mcap -o out            # add --profile profiles/<phone>.json if the phone has no intrinsics
```

`out/` then holds `trajectory.tum`, `recon.json`, `points.ply`, `mesh.ply` and `mesh.glb`.

In the app, the scanner HUD (a WebView over the camera preview) shows live gyro rate, predicted motion blur, exposure, ISO and frame count, waits for the phone to be held steady before recording, and shows a result card (gates, blurry frames, thermal state) when the scan ends. On devices whose WebView is missing or older than Chromium 49 the app falls back to a plain native screen.

The app also understands `--es action probe` (cameras and sensors) and `--es action selftest` (native core, MCAP writer). Every action writes `report_<run_id>.json` (schema `scan3d.report/1`) next to the capture.

## How it works

The phone only records; reconstruction runs offline. Rotations come from the gyroscope. Camera positions and 3D points come from rolling-shutter structure from motion with those rotations held fixed. Metric scale and gravity come from the accelerometer. Dense depth comes from a rolling-shutter-aware plane sweep with Census cost and semi-global aggregation, fused into a TSDF. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) describes the components and [docs/UNITS.md](docs/UNITS.md) the conventions and acceptance gates.

## Testing against the digital twin

[sim3d](https://github.com/Foadsf/sim3d) is a model of a Samsung Galaxy Note8 (SM-N950F) served over the real adb protocol. It renders physically modelled camera frames, with rolling shutter, noise and hand tremor, and IMU samples with bias, noise and misalignment. It also exports ground truth. It does not run Android and does not execute the APK: this package's twin model (`python/scan3d/twin_app.py`) writes the capture and report the app would write, so that you can test the reconstruction and host flows without doing experiments by hand. The APK's own code is tested on Android emulators in CI. Install sim3d into the same environment, so that this package's twin model (entry point `sim3d.twin.apps`) is picked up, then run:

```sh
sim3d twin up
scan3d twin-e2e --serial 127.0.0.1:5600 --apk android/app/build/outputs/apk/debug/app-debug.apk
```

This installs the APK on the twin, scans over adb, pulls the capture and the ground truth, reconstructs, and checks the gates in [docs/UNITS.md](docs/UNITS.md). The result goes to `results-twin/<run_id>/e2e.json`. A twin pass shows that the software works end to end. It is not a measurement of a physical phone.

## Repository layout

| Path | Content |
|---|---|
| `android/` | Capture app (Java + NDK C++), Gradle build, emulator test script |
| `core/` | C++ core, unit tests, optional Vulkan backend |
| `python/` | `scan3d` package: capture I/O, poses, scale, dense driver, evaluation, CLI, twin model |
| `lean/` | Lean 4 proofs of the scanner maths |
| `profiles/` | Rig profiles (intrinsics) for phones that publish none |
| `docs/` | Format, units and gates, architecture, deviations |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Agents working on this repository should read [AGENTS.md](AGENTS.md).

## License

Apache-2.0. See [LICENSE](LICENSE).
