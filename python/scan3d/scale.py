"""Metric scale, gravity and accelerometer bias from visual positions and accelerometer preintegration.

The visual positions P_i (world = first camera frame, arbitrary scale) are treated as noisy measurements of a
free metric trajectory x_i, not as exact regressors:

    s P_i - x_i = e_vis                                     (visual position noise, sigma_vis)
    x_b - x_a - v_a dt - 0.5 g dt^2 - alpha + A b_a = e_p    (accelerometer, sigma_p ~ dt^1.5)
    v_b - v_a - g dt - beta + B b_a = e_v                   (accelerometer, sigma_v ~ dt^0.5)

Using P directly as the regressor (s dP = alpha + ...) is an errors-in-variables problem: visual jitter,
double-differenced over a frame period, is comparable to the handheld acceleration signal and attenuates s by
1/(1 + noise/signal), 15-20 % on the twin. The joint form is a Deming-type estimator; the ratio of visual to
inertial noise is estimated by variance-component estimation. Everything but |g| = 9.80665 is linear.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from scipy.optimize import least_squares

from .imu import GyroIntegrator, preintegrate

G = 9.80665


@dataclass
class ScaleResult:
    s: float
    g_w: np.ndarray       # gravity in the first-camera world frame (m/s^2)
    b_a: np.ndarray       # accelerometer bias (camera frame)
    v: np.ndarray         # (n, 3) velocities at anchors
    residual_rms_m: float  # RMS of the visual position residual s P - x (metres)
    linear_s: float
    g_norm_linear: float
    sigma_vis_m: float = 0.0
    sigma_acc: float = 0.0  # accelerometer white-noise level implied by the inertial residuals (m/s^2 sqrt(s))


def _system(P, pre, sig_vis, sig_acc, sigma_ba=0.2):
    """Weighted design matrix for y = [s, x (3n), v (3n), g (3), b_a (3)] and the row groups (vis, imu)."""
    n = len(P)
    nx = 1 + 6 * n + 6
    ix, iv, ig, ib = 1, 1 + 3 * n, 1 + 6 * n, 4 + 6 * n
    I3 = np.eye(3)
    rows = 3 * n + 6 * (n - 1) + 3
    A = np.zeros((rows, nx))
    b = np.zeros(rows)
    for i in range(n):
        r = slice(3 * i, 3 * i + 3)
        A[r, 0] = P[i] / sig_vis
        A[r, ix + 3 * i:ix + 3 * i + 3] = -I3 / sig_vis
    r0 = 3 * n
    for i, (dt, alpha, beta, Am, Bm) in enumerate(pre):
        sp = sig_acc * dt ** 1.5 / np.sqrt(3.0)
        sv = sig_acc * np.sqrt(dt)
        r = slice(r0 + 6 * i, r0 + 6 * i + 3)
        A[r, ix + 3 * (i + 1):ix + 3 * (i + 2)] = I3 / sp
        A[r, ix + 3 * i:ix + 3 * i + 3] = -I3 / sp
        A[r, iv + 3 * i:iv + 3 * i + 3] = -dt * I3 / sp
        A[r, ig:ig + 3] = -0.5 * dt * dt * I3 / sp
        A[r, ib:ib + 3] = Am / sp
        b[r] = alpha / sp
        r = slice(r0 + 6 * i + 3, r0 + 6 * i + 6)
        A[r, iv + 3 * (i + 1):iv + 3 * (i + 2)] = I3 / sv
        A[r, iv + 3 * i:iv + 3 * i + 3] = -I3 / sv
        A[r, ig:ig + 3] = -dt * I3 / sv
        A[r, ib:ib + 3] = Bm / sv
        b[r] = beta / sv
    A[-3:, ib:ib + 3] = I3 / sigma_ba
    groups = (np.arange(3 * n), np.arange(3 * n, rows - 3))
    return A, b, groups


def subsample_anchors(anchor_ns: np.ndarray, spacing_s: float, min_count: int = 6) -> np.ndarray:
    """Indices of anchors about spacing_s apart (all anchors when spacing_s <= 0)."""
    if spacing_s <= 0:
        return np.arange(len(anchor_ns))
    t = (anchor_ns - anchor_ns[0]) * 1e-9
    if t[-1] / spacing_s < min_count - 1:
        spacing_s = t[-1] / (min_count - 1)
    idx = [0]
    for i in range(1, len(t)):
        if t[i] - t[idx[-1]] >= spacing_s - 1e-9:
            idx.append(i)
    if idx[-1] != len(t) - 1 and t[-1] - t[idx[-1]] > 0.5 * spacing_s:
        idx.append(len(t) - 1)
    return np.asarray(idx)


def _vce(A, b, groups, iters=8):
    """Helmert variance-component estimation for the two row groups. Returns (solution, factors)."""
    f = np.ones(len(groups))
    w = np.ones(len(b))
    for _ in range(iters):
        Aw, bw = A * w[:, None], b * w
        N = Aw.T @ Aw
        Ni = np.linalg.pinv(N)
        y = Ni @ (Aw.T @ bw)
        r = Aw @ y - bw
        H = np.einsum("ij,jk,ik->i", Aw, Ni, Aw)  # leverage per row
        new = np.array([(r[g] ** 2).sum() / max(len(g) - H[g].sum(), 1.0) for g in groups])
        f *= new
        for g, fk in zip(groups, f):
            w[g] = 1.0 / np.sqrt(fk)
        if np.all(np.abs(new - 1.0) < 0.02):
            break
    return y, f, w


class _ML:
    """Bilinear maximum-likelihood problem in z = [s, q (3n), v (3n), el, az, b_a (3)]: q is the trajectory in
    visual units, so the visual noise sits on P (P - q) where it belongs, and the inertial terms see s q."""

    def __init__(self, P, pre, sig_p, sig_acc, sigma_ba=0.2):
        self.P, self.pre, self.n = P, pre, len(P)
        self.wp = 1.0 / sig_p
        self.sp = np.array([sig_acc * dt ** 1.5 / np.sqrt(3.0) for dt, *_ in pre])
        self.sv = np.array([sig_acc * np.sqrt(dt) for dt, *_ in pre])
        self.sba = sigma_ba
        n = self.n
        self.iq, self.iv, self.ig, self.ib = 1, 1 + 3 * n, 1 + 6 * n, 3 + 6 * n
        self.nz = 6 + 6 * n
        self.nr = 3 * n + 6 * (n - 1) + 3

    @staticmethod
    def gravity(el, az):
        g = G * np.array([np.cos(el) * np.cos(az), np.cos(el) * np.sin(az), np.sin(el)])
        dg = G * np.array([[-np.sin(el) * np.cos(az), -np.cos(el) * np.sin(az)],
                           [-np.sin(el) * np.sin(az), np.cos(el) * np.cos(az)],
                           [np.cos(el), 0.0]])
        return g, dg

    def split(self, z):
        n = self.n
        return (z[0], z[1:1 + 3 * n].reshape(n, 3), z[1 + 3 * n:1 + 6 * n].reshape(n, 3),
                *self.gravity(*z[self.ig:self.ig + 2]), z[self.ib:])

    def resid(self, z):
        s, q, v, g, _, ba = self.split(z)
        r = [((self.P - q) * self.wp).ravel()]
        for i, (dt, alpha, beta, Am, Bm) in enumerate(self.pre):
            rp = s * (q[i + 1] - q[i]) - v[i] * dt - 0.5 * g * dt * dt - alpha + Am @ ba
            rv = v[i + 1] - v[i] - g * dt - beta + Bm @ ba
            r += [rp / self.sp[i], rv / self.sv[i]]
        r.append(ba / self.sba)
        return np.concatenate(r)

    def jac(self, z):
        from scipy.sparse import lil_matrix
        s, q, v, g, dg, ba = self.split(z)
        n, I3 = self.n, np.eye(3)
        J = lil_matrix((self.nr, self.nz))
        for i in range(n):
            J[3 * i:3 * i + 3, self.iq + 3 * i:self.iq + 3 * i + 3] = -I3 * self.wp
        r0 = 3 * n
        for i, (dt, alpha, beta, Am, Bm) in enumerate(self.pre):
            a, w = r0 + 6 * i, 1.0 / self.sp[i]
            J[a:a + 3, 0] = ((q[i + 1] - q[i]) * w)[:, None]
            J[a:a + 3, self.iq + 3 * (i + 1):self.iq + 3 * (i + 2)] = s * w * I3
            J[a:a + 3, self.iq + 3 * i:self.iq + 3 * i + 3] = -s * w * I3
            J[a:a + 3, self.iv + 3 * i:self.iv + 3 * i + 3] = -dt * w * I3
            J[a:a + 3, self.ig:self.ig + 2] = -0.5 * dt * dt * w * dg
            J[a:a + 3, self.ib:self.ib + 3] = Am * w
            a, w = a + 3, 1.0 / self.sv[i]
            J[a:a + 3, self.iv + 3 * (i + 1):self.iv + 3 * (i + 2)] = w * I3
            J[a:a + 3, self.iv + 3 * i:self.iv + 3 * i + 3] = -w * I3
            J[a:a + 3, self.ig:self.ig + 2] = -dt * w * dg
            J[a:a + 3, self.ib:self.ib + 3] = Bm * w
        J[self.nr - 3:, self.ib:] = I3 / self.sba
        return J.tocsr()

    def groups(self):
        n = self.n
        return np.arange(3 * n), np.arange(3 * n, self.nr - 3)


def estimate_scale(P: np.ndarray, anchor_ns: np.ndarray, gyro: GyroIntegrator, t_acc_ns: np.ndarray,
                   acc_c: np.ndarray, b_g: np.ndarray, spacing_s: float = 0.0,
                   sig_acc0: float = 0.05, vce_iters: int = 6) -> ScaleResult:
    sel = subsample_anchors(anchor_ns, spacing_s)
    P, anchor_ns = P[sel], anchor_ns[sel]
    n = len(P)
    pre = [preintegrate(gyro, t_acc_ns, acc_c, int(anchor_ns[i]), int(anchor_ns[i + 1]), b_g) for i in range(n - 1)]
    # Linear errors-in-variables solution (P as exact regressor): biased low, used only as the starting point
    y = np.linalg.lstsq(*_ev_rows(P, pre, sig_acc0), rcond=None)[0]
    s_lin, v0, g_lin, ba0 = float(y[0]), y[1:1 + 3 * n], y[1 + 3 * n:4 + 3 * n], y[4 + 3 * n:]
    gdir = g_lin / max(np.linalg.norm(g_lin), 1e-9)
    z = np.r_[s_lin, P.ravel(), v0, np.arcsin(np.clip(gdir[2], -1, 1)), np.arctan2(gdir[1], gdir[0]), ba0]
    sig_p = max(1e-3 * np.median(np.linalg.norm(np.diff(P, axis=0), axis=1)), 1e-12)  # visual units
    sig_acc = sig_acc0
    for _ in range(max(vce_iters, 1)):
        ml = _ML(P, pre, sig_p, sig_acc)
        res = least_squares(ml.resid, z, jac=ml.jac, method="trf", x_scale="jac", max_nfev=100)
        z = res.x
        J = res.jac.toarray()
        Ni = np.linalg.pinv(J.T @ J)
        H = np.einsum("ij,jk,ik->i", J, Ni, J)
        f = [(res.fun[g] ** 2).sum() / max(len(g) - H[g].sum(), 1.0) for g in ml.groups()]
        sig_p *= np.sqrt(f[0])
        sig_acc *= np.sqrt(f[1])
        if abs(f[0] - 1) < 0.02 and abs(f[1] - 1) < 0.02:
            break
    s, q, v, g, _, ba = ml.split(z)
    return ScaleResult(float(s), g, ba, v, float(s * np.sqrt(np.mean(((P - q) ** 2).sum(1)))), s_lin,
                       float(np.linalg.norm(g_lin)), float(s * sig_p), float(sig_acc))


def _ev_rows(P, pre, sig_acc, sigma_ba=0.2):
    """Errors-in-variables linear system for x = [s, v (3n), g (3), b_a (3)] (P as exact regressor)."""
    n = len(P)
    nx = 1 + 3 * n + 6
    I3 = np.eye(3)
    A_rows, b_rows = [], []
    for i, (dt, alpha, beta, Am, Bm) in enumerate(pre):
        sp, sv = sig_acc * dt ** 1.5 / np.sqrt(3.0), sig_acc * np.sqrt(dt)
        Ap = np.zeros((3, nx))
        Ap[:, 0] = P[i + 1] - P[i]
        Ap[:, 1 + 3 * i:4 + 3 * i] = -dt * I3
        Ap[:, 1 + 3 * n:4 + 3 * n] = -0.5 * dt * dt * I3
        Ap[:, 4 + 3 * n:] = Am
        Av = np.zeros((3, nx))
        Av[:, 1 + 3 * (i + 1):4 + 3 * (i + 1)] = I3
        Av[:, 1 + 3 * i:4 + 3 * i] = -I3
        Av[:, 1 + 3 * n:4 + 3 * n] = -dt * I3
        Av[:, 4 + 3 * n:] = Bm
        A_rows += [Ap / sp, Av / sv]
        b_rows += [alpha / sp, beta / sv]
    Ab = np.zeros((3, nx))
    Ab[:, 4 + 3 * n:] = I3 / sigma_ba
    A_rows.append(Ab)
    b_rows.append(np.zeros(3))
    return np.vstack(A_rows), np.concatenate(b_rows)


def gravity_alignment(g_w: np.ndarray) -> np.ndarray:
    """Rotation R_aw taking the first-camera world frame to a frame with gravity along -z."""
    a = g_w / np.linalg.norm(g_w)
    b = np.array([0.0, 0.0, -1.0])
    v = np.cross(a, b)
    c = float(a @ b)
    if np.linalg.norm(v) < 1e-12:
        return np.eye(3) if c > 0 else np.diag([1.0, -1.0, -1.0])
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + K + K @ K * (1.0 / (1.0 + c))
