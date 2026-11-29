# android-3dscan host tools (`scan3d`)

Python tools for [android-3dscan](https://github.com/Foadsf/android-3dscan): read `scan3d` MCAP captures, estimate rolling-shutter visual-inertial poses, fuse dense depth into a mesh through the C++ core, evaluate against ground truth, and run the app's behaviour model on the sim3d digital twin.

```sh
pip install -e "./python[test]"      # from a checkout; build core/ first for dense reconstruction
scan3d inspect scan.mcap
scan3d recon scan.mcap -o out --profile profiles/sm-n950f.json
```

See the repository README and `docs/` for the capture format, units and gates.
