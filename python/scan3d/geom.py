"""SO(3) helpers (vectorised) and rig conventions: intrinsics resolution and the camera-to-device rotation."""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np


def hat(v: np.ndarray) -> np.ndarray:
    v = np.asarray(v, dtype=np.float64)
    z = np.zeros(v.shape[:-1])
    return np.stack([np.stack([z, -v[..., 2], v[..., 1]], -1), np.stack([v[..., 2], z, -v[..., 0]], -1),
                     np.stack([-v[..., 1], v[..., 0], z], -1)], -2)


def so3_exp(w: np.ndarray) -> np.ndarray:
    w = np.asarray(w, dtype=np.float64)
    th = np.linalg.norm(w, axis=-1)[..., None, None]
    K = hat(w)
    small = th < 1e-8
    ths = np.where(small, 1.0, th)
    a = np.where(small, 1.0 - th**2 / 6.0, np.sin(ths) / ths)
    b = np.where(small, 0.5 - th**2 / 24.0, (1.0 - np.cos(ths)) / ths**2)
    return np.eye(3) + a * K + b * (K @ K)


def so3_log(R: np.ndarray) -> np.ndarray:
    R = np.asarray(R, dtype=np.float64)
    c = np.clip((np.trace(R, axis1=-2, axis2=-1) - 1.0) / 2.0, -1.0, 1.0)
    th = np.arccos(c)
    v = np.stack([R[..., 2, 1] - R[..., 1, 2], R[..., 0, 2] - R[..., 2, 0], R[..., 1, 0] - R[..., 0, 1]], -1)
    s = np.sin(th)
    f = np.where(th < 1e-6, 0.5 + th**2 / 12.0, th / (2.0 * np.where(th < 1e-6, 1.0, s)))
    return v * f[..., None]


def rot_angle_deg(Ra: np.ndarray, Rb: np.ndarray) -> np.ndarray:
    return np.degrees(np.linalg.norm(so3_log(np.swapaxes(Ra, -1, -2) @ Rb), axis=-1))


def device_from_camera(facing: str, sensor_orientation: int) -> np.ndarray:
    """R_dc: Android device (sensor) frame <- camera frame (x right, y down, z forward in the image).

    Back camera: optical axis -z_dev; the image "down" direction is device -y rotated by SENSOR_ORIENTATION.
    Front camera: optical axis +z_dev, same rule for "down" (the front case is not verified on hardware).
    """
    th = np.radians(sensor_orientation)
    y = np.array([-np.sin(th), -np.cos(th), 0.0])
    z = np.array([0.0, 0.0, -1.0 if facing != "front" else 1.0])
    x = np.cross(y, z)
    return np.round(np.stack([x, y, z], axis=1), 12)


@dataclass
class Intrinsics:
    fx: float
    fy: float
    cx: float
    cy: float
    source: str

    @property
    def K(self) -> np.ndarray:
        return np.array([[self.fx, 0, self.cx], [0, self.fy, self.cy], [0, 0, 1.0]])


def load_profile(path: str | Path | None) -> dict:
    if not path:
        return {}
    return json.loads(Path(path).read_text(encoding="utf-8"))


def resolve_intrinsics(header, device: dict, camera_id: str, profile: dict) -> Intrinsics:
    """Per-frame header (if calibrated) > rig profile > spec-sheet estimate from device.json.

    All values use the OpenCV convention (pixel centres at integer coordinates)."""
    w, h = header.width, header.height
    if header.fx > 0 and header.fy > 0:
        return Intrinsics(header.fx, header.fy, header.cx, header.cy, "frame header")
    cam = profile.get("cameras", {}).get(camera_id)
    if cam:
        s = w / float(cam["width"])
        if abs(h / float(cam["height"]) - s) > 1e-3:
            raise ValueError(f"profile aspect {cam['width']}x{cam['height']} differs from capture {w}x{h}")
        return Intrinsics(cam["fx"] * s, cam["fy"] * s, (cam["cx"] + 0.5) * s - 0.5, (cam["cy"] + 0.5) * s - 0.5,
                          f"profile {profile.get('name', '?')}")
    c = device.get("cameras", {}).get(camera_id, {})
    f_mm = (c.get("focal_lengths_mm") or [header.focal_length_mm or 0.0])[0]
    size = c.get("physical_size_mm")
    if f_mm and size:
        fx = f_mm / size[0] * w
        return Intrinsics(fx, fx, w / 2.0 - 0.5, h / 2.0 - 0.5, "spec-sheet estimate (focal length / sensor width)")
    raise ValueError("no intrinsics: capture has no calibration, no profile given, no focal length/sensor size")


def camera_rotation(device: dict, camera_id: str, profile: dict) -> np.ndarray:
    cam = profile.get("cameras", {}).get(camera_id, {})
    if "R_dc" in cam:
        return np.asarray(cam["R_dc"], dtype=np.float64)
    c = device.get("cameras", {}).get(camera_id, {})
    return device_from_camera(c.get("facing", "back"), int(c.get("sensor_orientation", 90)))
