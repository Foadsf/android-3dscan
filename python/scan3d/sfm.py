"""Rolling-shutter structure from motion with gyro rotations.

Each observation (frame i, track j, pixel u,v) is taken at row time t = t_sensor_i + t_d + exposure_i/2 +
skew_i * v/(h-1). Rotations come from the gyro, R(t; b_g); camera positions are cubic (Lagrange) between
per-frame anchors at mid-readout. Stage 1 solves positions and points linearly ([d]x (X - p(t)) = 0); stage 2 is a
robust bundle adjustment over positions, points, gyro bias b_g and the camera-IMU offset t_d.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import scipy.sparse as sp
from scipy.optimize import least_squares

from .imu import GyroIntegrator
from .tracks import Tracks


@dataclass
class FrameTiming:
    t_sensor_ns: np.ndarray  # (n,)
    exposure_s: np.ndarray
    skew_s: np.ndarray
    height: int

    def anchors(self, gyro: GyroIntegrator, t_d: float) -> np.ndarray:
        return (self.t_sensor_ns - gyro.t0_ns) * 1e-9 + t_d + self.exposure_s / 2 + self.skew_s / 2

    def row_times(self, gyro: GyroIntegrator, frame: np.ndarray, v: np.ndarray, t_d: float) -> np.ndarray:
        return ((self.t_sensor_ns[frame] - gyro.t0_ns) * 1e-9 + t_d + self.exposure_s[frame] / 2
                + self.skew_s[frame] * v / (self.height - 1))


@dataclass
class SfmResult:
    positions: np.ndarray      # (n, 3) camera centres at frame anchors (arbitrary scale)
    points: np.ndarray         # (m, 3)
    b_g: np.ndarray            # extra gyro bias (camera frame), rad/s
    t_d: float                 # camera-IMU offset, s (true start of exposure = t_sensor + t_d)
    tracks: Tracks
    rms_px: float
    inlier_ratio: float
    info: dict = field(default_factory=dict)


def interp_weights(anchor_t: np.ndarray, t: np.ndarray, frame: np.ndarray, order: int = 4
                   ) -> tuple[np.ndarray, np.ndarray]:
    """Position interpolation p(t) = sum_k w_k p[idx_k]: Lagrange polynomial through `order` consecutive
    anchors around t (4 = cubic; windows shift inwards at the ends, so the first/last frames extrapolate).

    Linear interpolation is not enough: under 6-12 Hz hand tremor the chord between anchors sags below the
    true path by a h^2/8 (~0.5 mm at 30 fps), BA pushes the anchors outwards to compensate, and the visual
    trajectory gains spurious high-frequency acceleration that biases the accelerometer scale low."""
    n = len(anchor_t)
    k = min(order, n)
    ia = np.where(t >= anchor_t[frame], frame, frame - 1)  # left anchor of the bracketing interval
    k0 = np.clip(ia - (k // 2 - 1), 0, n - k)
    idx = k0[:, None] + np.arange(k)[None, :]
    T = anchor_t[idx]
    w = np.ones((len(t), k))
    for j in range(k):
        for i in range(k):
            if i != j:
                w[:, j] *= (t - T[:, i]) / (T[:, j] - T[:, i])
    return idx, w


def interp_pos(P: np.ndarray, idx: np.ndarray, w: np.ndarray) -> np.ndarray:
    return np.einsum("nk,nkc->nc", w, P[idx])


def bearings(K: np.ndarray, uv: np.ndarray) -> np.ndarray:
    x = np.c_[(uv[:, 0] - K[0, 2]) / K[0, 0], (uv[:, 1] - K[1, 2]) / K[1, 1], np.ones(len(uv))]
    return x / np.linalg.norm(x, axis=1, keepdims=True)


def triangulate(K, gyro: GyroIntegrator, timing: FrameTiming, tr: Tracks, P: np.ndarray, t_d: float,
                b_g: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Least-squares ray intersection per track for given positions; returns points and per-obs pixel error."""
    t = timing.row_times(gyro, tr.frame, tr.uv[:, 1], t_d)
    R = gyro.rotation_s(t, b_g)
    d = np.einsum("nij,nj->ni", R, bearings(K, tr.uv))
    p = interp_pos(P, *interp_weights(timing.anchors(gyro, t_d), t, tr.frame))
    M = np.eye(3)[None] - d[:, :, None] * d[:, None, :]
    A = np.zeros((tr.n_tracks, 3, 3))
    b = np.zeros((tr.n_tracks, 3))
    np.add.at(A, tr.track, M)
    np.add.at(b, tr.track, np.einsum("nij,nj->ni", M, p))
    X = np.linalg.solve(A + 1e-12 * np.eye(3), b[..., None])[..., 0]
    pc = np.einsum("nji,nj->ni", R, X[tr.track] - p)
    z = np.where(pc[:, 2] > 1e-9, pc[:, 2], 1e-9)
    uv = np.c_[K[0, 0] * pc[:, 0] / z + K[0, 2], K[1, 1] * pc[:, 1] / z + K[1, 2]]
    err = np.where(pc[:, 2] > 1e-9, np.linalg.norm(uv - tr.uv, axis=1), 1e3)
    return X, err


def _linear_system(d, idx, w, track, n, m):
    """Sparse A for [d]x (X_track - sum_k w_k p_idx_k) = 0 over all 3(n+m) unknowns."""
    D = np.zeros((len(d), 3, 3))  # [d]x
    D[:, 0, 1], D[:, 0, 2], D[:, 1, 0] = -d[:, 2], d[:, 1], d[:, 2]
    D[:, 1, 2], D[:, 2, 0], D[:, 2, 1] = -d[:, 0], -d[:, 1], d[:, 0]
    obs = np.arange(len(d))
    rows, cols, vals = [], [], []
    terms = [(3 * n + 3 * track, np.ones(len(d)))] + [(3 * idx[:, k], -w[:, k]) for k in range(idx.shape[1])]
    for col0, coef in terms:
        for r in range(3):
            for c in range(3):
                rows.append(3 * obs + r)
                cols.append(col0 + c)
                vals.append(coef * D[:, r, c])
    return sp.csr_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))),
                         shape=(3 * len(d), 3 * (n + m)))


def _solve_positions(A, n: int, m: int):
    """Minimise |A [P; X]| with sum(P) = 0, |P| = 1. Points are eliminated (Schur complement of the
    block-diagonal point block), so the norm constraint acts on positions only and cannot collapse onto a few
    far points. Pinning p_0 = 0 instead would bias the Rayleigh quotient towards shifting all other positions
    away from the origin (a larger |P| for the price of frame 0's rows only)."""
    npos = 3 * n
    N = (A.T @ A).tocsr()
    Npp, Npx = N[:npos, :npos].toarray(), N[:npos, npos:]
    C = N[npos:, npos:].tocoo()
    B = np.zeros((m, 3, 3))
    np.add.at(B, (C.row // 3, C.row % 3, C.col % 3), C.data)
    scale = max(float(np.trace(B, axis1=1, axis2=2).max()), 1e-300)
    Binv = np.linalg.inv(B + 1e-9 * scale * np.eye(3))
    r = (3 * np.arange(m)[:, None, None] + np.arange(3)[None, :, None]).repeat(3, 2)
    c = (3 * np.arange(m)[:, None, None] + np.arange(3)[None, None, :]).repeat(3, 1)
    Bi = sp.csr_matrix((Binv.ravel(), (r.ravel(), c.ravel())), shape=(3 * m, 3 * m))
    S = Npp - (Npx @ Bi @ Npx.T).toarray()
    T = np.tile(np.eye(3), (n, 1)) / np.sqrt(n)  # translation directions: lift them out of the spectrum
    S = 0.5 * (S + S.T) + (np.trace(S) + 1.0) * (T @ T.T)
    ev, V = np.linalg.eigh(S)
    Pv = V[:, 0]
    X = -(Bi @ (Npx.T @ Pv)).reshape(m, 3)
    return ev, Pv, X


def linear_init(K, gyro: GyroIntegrator, timing: FrameTiming, tr: Tracks, t_d0: float = 0.0, iters: int = 5,
                huber_px: float = 1.5, reject_px: float = 8.0):
    """Known-rotation linear SfM (points eliminated, |P| = 1), made robust by IRLS with bounded Huber weights
    on the pixel error of the previous iterate; gross outliers get zero. Depth-normalised weights are NOT used:
    they reward points at infinity and the homogeneous problem collapses. The best iterate is returned."""
    n, m = len(timing.t_sensor_ns), tr.n_tracks
    t = timing.row_times(gyro, tr.frame, tr.uv[:, 1], t_d0)
    d = np.einsum("nij,nj->ni", gyro.rotation_s(t), bearings(K, tr.uv))
    idx, wi = interp_weights(timing.anchors(gyro, t_d0), t, tr.frame)
    A0 = _linear_system(d, idx, wi, tr.track, n, m)
    w = np.ones(len(d))
    best = None
    for it in range(iters):
        ev, Pv, X = _solve_positions(sp.diags(np.repeat(w, 3)) @ A0, n, m)
        P = Pv.reshape(n, 3)
        X, P = X - P[0], P - P[0]  # origin at the first camera
        pt = interp_pos(P, idx, wi)
        depth = np.einsum("ni,ni->n", d, X[tr.track] - pt)
        if np.median(depth[w > 0]) < 0:
            P, X, depth = -P, -X, -depth
        s = 1.0 / np.median(depth[w > 0])
        P, X, depth = P * s, X * s, depth * s
        X, err = triangulate(K, gyro, timing, tr, P, t_d0)
        score = float(np.mean(np.minimum(err, reject_px) ** 2))
        info = {"eig_ratio": float(ev[1] / max(ev[0], 1e-300)), "positive_depth": float(np.mean(depth > 0)),
                "median_err_px": float(np.median(err)), "iterations": it + 1}
        if best is None or score < best[0]:
            best = (score, P, X, info)
        hub = np.minimum(1.0, huber_px / np.maximum(err, 1e-9))
        w = np.where((err < reject_px) & (depth > 0), np.sqrt(hub), 0.0)
    return best[1], best[2], best[3]


class _Problem:
    def __init__(self, K, gyro, timing, tr, scale_ref: float):
        self.K, self.gyro, self.timing, self.tr = K, gyro, timing, tr
        self.n, self.m = len(timing.t_sensor_ns), tr.n_tracks
        self.scale_ref = scale_ref

    def unpack(self, x):
        n, m = self.n, self.m
        P = np.r_[np.zeros(3), x[:3 * (n - 1)]].reshape(n, 3)
        X = x[3 * (n - 1):3 * (n - 1) + 3 * m].reshape(m, 3)
        return P, X, x[-4:-1], x[-1]

    def project(self, x):
        P, X, bg, td = self.unpack(x)
        tr = self.tr
        t = self.timing.row_times(self.gyro, tr.frame, tr.uv[:, 1], td)
        p = interp_pos(P, *interp_weights(self.timing.anchors(self.gyro, td), t, tr.frame))
        R = self.gyro.rotation_s(t, bg)
        pc = np.einsum("nji,nj->ni", R, X[tr.track] - p)
        z = pc[:, 2]
        u = self.K[0, 0] * pc[:, 0] / z + self.K[0, 2]
        v = self.K[1, 1] * pc[:, 1] / z + self.K[1, 2]
        return np.c_[u, v], z

    def residuals(self, x):
        uv, z = self.project(x)
        r = (uv - self.tr.uv).ravel()
        r = np.where(np.repeat(z, 2) > 1e-6, r, 50.0)
        P = self.unpack(x)[0]
        gauge = 10.0 * (np.linalg.norm(P[-1]) - self.scale_ref)  # scale gauge: keep |p_last| fixed
        return np.r_[r, gauge]

    def sparsity(self):
        n, m, tr = self.n, self.m, self.tr
        nobs = len(tr.frame)
        nx = 3 * (n - 1) + 3 * m + 4
        S = sp.lil_matrix((2 * nobs + 1, nx), dtype=np.int8)
        f = tr.frame
        rows = np.arange(nobs)
        for fr in [f + o for o in range(-3, 4)]:  # the cubic stencil (shifted at the ends) touches f-3..f+3
            ok = (fr >= 1) & (fr < n)
            for c in range(3):
                for k in (0, 1):
                    S[2 * rows[ok] + k, 3 * (fr[ok] - 1) + c] = 1
        for c in range(3):
            for k in (0, 1):
                S[2 * rows + k, 3 * (n - 1) + 3 * tr.track + c] = 1
        S[:, nx - 4:] = 1
        S[2 * nobs, 3 * (n - 2):3 * (n - 1)] = 1
        return S.tocsr()


def bundle_adjust(K, gyro, timing, tr: Tracks, P0, X0, t_d0=0.0, max_nfev=60, huber_px=1.5, outlier_px=4.0,
                  rounds=2) -> SfmResult:
    x = np.r_[P0[1:].ravel(), X0.ravel(), np.zeros(3), t_d0]
    info = {}
    for rnd in range(rounds):
        prob = _Problem(K, gyro, timing, tr, float(np.linalg.norm(P0[-1])))
        res = least_squares(prob.residuals, x, jac_sparsity=prob.sparsity(), method="trf", loss="huber",
                            f_scale=huber_px, x_scale="jac", max_nfev=max_nfev, verbose=0)
        x = res.x
        uv, z = prob.project(x)
        err = np.linalg.norm(uv - tr.uv, axis=1)
        inl = (err < outlier_px) & (z > 0)
        info[f"round{rnd}"] = {"nfev": int(res.nfev), "cost": float(res.cost), "inliers": float(inl.mean())}
        if rnd == rounds - 1:
            break
        # drop outlier observations and tracks left with < 3 observations
        P, X, bg, td = prob.unpack(x)
        tr_in = Tracks(tr.frame[inl], tr.track[inl], tr.uv[inl], tr.n_tracks)
        keep = tr_in.lengths() >= 3
        tr = tr_in.keep(keep)
        X0 = X[keep]
        P0 = P
        x = np.r_[P[1:].ravel(), X0.ravel(), bg, td]
    P, X, bg, td = prob.unpack(x)
    return SfmResult(P, X, bg, float(td), tr, float(np.sqrt(np.mean(err[inl] ** 2))), float(inl.mean()), info)
