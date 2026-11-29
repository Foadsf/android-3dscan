"""Dense stage: rolling-shutter plane-sweep SGM on keyframes (native core), texture mask (noise-relative),
multi-view consistency filter (a depth must agree with >= 2 neighbouring keyframes), TSDF fusion,
marching-tetrahedra mesh. Every view carries per-row poses from the pose pipeline."""
from __future__ import annotations

from pathlib import Path

import cv2
import numpy as np

from . import native


def write_ply(path: Path, V: np.ndarray, F: np.ndarray | None = None) -> None:
    """Binary little-endian PLY (float32 vertices, optional int32 triangles)."""
    V = np.ascontiguousarray(V, dtype="<f4")
    head = ["ply", "format binary_little_endian 1.0", f"element vertex {len(V)}",
            "property float x", "property float y", "property float z"]
    if F is not None:
        head += [f"element face {len(F)}", "property list uchar int vertex_indices"]
    with open(path, "wb") as f:
        f.write(("\n".join(head + ["end_header"]) + "\n").encode("ascii"))
        f.write(V.tobytes())
        if F is not None:
            rec = np.zeros(len(F), dtype=[("n", "u1"), ("i", "<i4", (3,))])
            rec["n"], rec["i"] = 3, F
            f.write(rec.tobytes())


def _view(pr, cap, i: int, with_image: bool = True) -> native.View:
    h = pr.timing.height
    R, C = pr.pose_at_rows(i, np.arange(h))
    fr = cap.frames[i]
    intr = pr.intr
    return native.View((intr.fx, intr.fy, intr.cx, intr.cy), R, C, fr.image if with_image else None,
                       fr.header.width, fr.header.height)


def select_keyframes(pr, depth_med: float, min_ratio: float = 0.04) -> tuple[list[int], dict[int, list[int]]]:
    """Reference frames spaced by ~min_ratio x depth of baseline; sources: neighbours with 4-25 % baseline."""
    P = pr.p_wc
    refs = [0]
    for i in range(1, len(P)):
        if np.linalg.norm(P[i] - P[refs[-1]]) > min_ratio * depth_med:
            refs.append(i)
    sources = {}
    for r in refs:
        b = np.linalg.norm(P - P[r], axis=1) / depth_med
        cand = np.flatnonzero((b > 0.04) & (b < 0.25))
        if len(cand) == 0:
            continue
        before, after = cand[cand < r], cand[cand > r]
        pick = list(before[-2:][::-1]) + list(after[:2]) if len(before) + len(after) else []
        if len(pick) >= 2:
            sources[r] = [int(k) for k in pick[:4]]
    return [r for r in refs if r in sources], sources


def image_noise(img: np.ndarray) -> float:
    """Pixel noise sigma (grey levels): std of the 3x3 mean residual (8/9 of the pixel variance for white noise)
    in 16x16 blocks, 10th percentile over blocks (texture raises a block's std, never lowers it), corrected for
    the downward bias of that percentile with 256 samples per block."""
    a = img.astype(np.float32)
    res = a - cv2.blur(a, (3, 3))
    b = 16
    hb, wb = res.shape[0] // b, res.shape[1] // b
    if hb == 0 or wb == 0:
        return float(np.std(res)) / np.sqrt(8.0 / 9.0)
    blocks = res[: hb * b, : wb * b].reshape(hb, b, wb, b).std(axis=(1, 3))
    return float(np.percentile(blocks, 10)) / np.sqrt(8.0 / 9.0) / (1.0 - 1.2816 / np.sqrt(2.0 * b * b))


def texture_mask(img: np.ndarray, k: int = 5, n_sigma: float = 3.0, grow: int = 4) -> np.ndarray:
    """Pixels whose k x k intensity std exceeds n_sigma x the image noise, dilated by `grow` px. SGM fills
    textureless areas (here the uniform background) from their surroundings; those depths are not measured."""
    a = img.astype(np.float32)
    mu = cv2.blur(a, (k, k))
    std = np.sqrt(np.maximum(cv2.blur(a * a, (k, k)) - mu * mu, 0.0))
    ok = (std >= n_sigma * max(image_noise(img), 0.5)).astype(np.uint8)
    return cv2.dilate(ok, np.ones((2 * grow + 1, 2 * grow + 1), np.uint8)) > 0 if grow else ok > 0


def depth_range(pr, i: int) -> tuple[float, float, float]:
    """Depth bounds from the sparse points in front of frame i (2nd-98th percentile, with margins)."""
    R, p = pr.R_wc[i], pr.p_wc[i]
    z = (pr.points_w - p) @ R[:, 2]
    z = z[z > 0.02]
    if len(z) < 10:
        z = np.array([0.2, 1.0])
    lo, med, hi = np.percentile(z, [2, 50, 98])
    return 0.8 * lo, med, 1.25 * hi


def reconstruct(cap, pr, out: Path, voxel: float | None = None, num_depths: int = 96, min_agree: int = 2,
                log=print) -> dict:
    if not native.available():
        raise native.NativeUnavailable("dense stage needs the scan3d core library (set SCAN3D_LIB)")
    meds = [depth_range(pr, i)[1] for i in range(len(pr.p_wc))]
    depth_med = float(np.median(meds))
    refs, sources = select_keyframes(pr, depth_med)
    log(f"dense: {len(refs)} keyframes, median depth {depth_med:.3f} m")
    views, depths = {}, {}
    for r in refs:
        lo, _, hi = depth_range(pr, r)
        views[r] = _view(pr, cap, r)
        srcs = [_view(pr, cap, k) for k in sources[r]]
        depths[r] = native.plane_sweep(views[r], srcs, num_depths=num_depths, depth_min=lo, depth_max=hi)
        depths[r][~texture_mask(cap.frames[r].image)] = 0.0
    # every map is checked against its neighbours' unfiltered depths, so the result does not depend on order
    raw = {r: depths[r].copy() for r in refs}
    kept_total = 0
    for j, r in enumerate(refs):
        nb = [refs[k] for k in range(max(0, j - 2), min(len(refs), j + 3)) if k != j]
        if nb:
            kept_total += native.filter_consistency(views[r], depths[r], [views[k] for k in nb],
                                                    [raw[k] for k in nb], rel_tol=0.01,
                                                    min_agree=min(min_agree, len(nb)))
    vox = voxel or float(np.clip(2.0 * depth_med / pr.intr.fx, 0.0015, 0.01))
    tsdf = native.Tsdf(vox, 4.0 * vox)
    pts = []
    for r in refs:
        tsdf.integrate(views[r], depths[r], pixel_step=1, max_depth=3.0 * depth_med)
        pts.append(_backproject(views[r], depths[r], step=2))
    V, F = tsdf.extract(min_weight=2.0)
    points = np.concatenate(pts) if pts else np.zeros((0, 3))
    write_ply(out / "mesh.ply", V, F)
    write_ply(out / "points.ply", points)
    log(f"dense: {kept_total} consistent depths, {len(points)} points, mesh {len(V)} vertices / {len(F)} faces, "
        f"voxel {vox * 1e3:.1f} mm")
    return {"keyframes": refs, "voxel_m": vox, "n_points": int(len(points)), "mesh_vertices": int(len(V)),
            "mesh_faces": int(len(F)), "consistent_depths": int(kept_total), "median_depth_m": depth_med}


def _backproject(view: native.View, depth: np.ndarray, step: int = 2) -> np.ndarray:
    fx, fy, cx, cy = view.K
    vv, uu = np.mgrid[0:view.height:step, 0:view.width:step]
    d = depth[vv, uu]
    ok = np.isfinite(d) & (d > 0)
    rows = vv[ok]
    xc = np.stack([(uu[ok] - cx) / fx * d[ok], (rows - cy) / fy * d[ok], d[ok]], 1)
    R = view.R.reshape(-1, 3, 3)[rows]
    return np.einsum("nij,nj->ni", R, xc) + view.C[rows]
