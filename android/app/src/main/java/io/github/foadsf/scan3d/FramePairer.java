package io.github.foadsf.scan3d;

import android.graphics.Rect;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CaptureResult;
import android.hardware.camera2.TotalCaptureResult;
import android.media.Image;
import android.media.ImageReader;
import android.os.Build;

import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Pairs each YUV image with its capture result by SENSOR_TIMESTAMP (they arrive in either order), builds the
 * FrameV1 header and hands the Y plane to the native writer queue. Runs on the camera handler thread and never
 * blocks on the writer.
 */
final class FramePairer implements ImageReader.OnImageAvailableListener {
    private static final int MAX_PENDING_IMAGES = 4;
    private static final int MAX_PENDING_RESULTS = 16;

    private final int width, height, timestampSource;
    private final float preW, preH;
    private final boolean hasIntrinsics;
    private final boolean oisCapable;
    private final Map<Long, Image> images = new LinkedHashMap<>();
    private final Map<Long, TotalCaptureResult> results = new LinkedHashMap<>();
    private volatile boolean recording;
    private volatile int unpairedFrames;
    private volatile int offered;

    FramePairer(CameraCharacteristics chars, int width, int height) {
        this.width = width;
        this.height = height;
        Integer ts = chars.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE);
        timestampSource = ts != null && ts == CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME ? 1 : 0;
        Rect pre = Build.VERSION.SDK_INT >= 23
                ? chars.get(CameraCharacteristics.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE) : null;
        if (pre == null) pre = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE);
        preW = pre == null ? 0 : pre.width();
        preH = pre == null ? 0 : pre.height();
        hasIntrinsics = Build.VERSION.SDK_INT >= 23 && chars.get(CameraCharacteristics.LENS_INTRINSIC_CALIBRATION) != null;
        oisCapable = Build.VERSION.SDK_INT >= 33;
    }

    void setRecording(boolean on) {
        recording = on;
    }

    int unpairedFrames() {
        return unpairedFrames;
    }

    int offered() {
        return offered;
    }

    @Override
    public synchronized void onImageAvailable(ImageReader reader) {
        Image img;
        while ((img = reader.acquireNextImage()) != null) {
            long ts = img.getTimestamp();
            TotalCaptureResult r = results.remove(ts);
            if (r != null) {
                emit(img, r);
            } else if (!recording) {
                img.close();
            } else {
                images.put(ts, img);
                trimImages();
            }
        }
    }

    synchronized void onResult(TotalCaptureResult r) {
        Long ts = r.get(CaptureResult.SENSOR_TIMESTAMP);
        if (ts == null || !recording) return;
        Image img = images.remove(ts);
        if (img != null) {
            emit(img, r);
        } else {
            results.put(ts, r);
            while (results.size() > MAX_PENDING_RESULTS) {
                Iterator<Long> it = results.keySet().iterator();
                it.next();
                it.remove();
            }
        }
    }

    synchronized void release() {
        recording = false;
        for (Image i : images.values()) i.close();
        images.clear();
        results.clear();
    }

    private void trimImages() {
        while (images.size() > MAX_PENDING_IMAGES) {
            Iterator<Map.Entry<Long, Image>> it = images.entrySet().iterator();
            it.next().getValue().close();
            it.remove();
            unpairedFrames++;
        }
    }

    private void emit(Image img, TotalCaptureResult r) {
        try {
            if (!recording) return;
            Image.Plane y = img.getPlanes()[0];
            FrameHeader h = header(r, img.getTimestamp());
            offered++;
            NativeCapture.offerFrame(h.encode(), y.getBuffer(), width, height, y.getRowStride(),
                    y.getPixelStride(), h.tArrivalNs);
        } finally {
            img.close();
        }
    }

    private FrameHeader header(TotalCaptureResult r, long imageTs) {
        FrameHeader h = new FrameHeader();
        h.tArrivalNs = NativeCapture.nowNs();
        h.tSensorNs = imageTs;
        h.exposureNs = orZero(r.get(CaptureResult.SENSOR_EXPOSURE_TIME));
        h.frameDurationNs = orZero(r.get(CaptureResult.SENSOR_FRAME_DURATION));
        h.frameNumber = r.getFrameNumber();
        Integer iso = r.get(CaptureResult.SENSOR_SENSITIVITY);
        h.iso = iso == null ? 0 : iso;
        h.focusDistanceDiopters = orZero(r.get(CaptureResult.LENS_FOCUS_DISTANCE));
        h.focalLengthMm = orZero(r.get(CaptureResult.LENS_FOCAL_LENGTH));
        h.width = width;
        h.height = height;
        h.rowStride = width; // payload is stored compact: the native copy drops the plane's row padding
        h.payloadBytes = width * height;
        h.timestampSource = timestampSource;
        if (Build.VERSION.SDK_INT >= 23) {
            h.rollingShutterSkewNs = orZero(r.get(CaptureResult.SENSOR_ROLLING_SHUTTER_SKEW));
            intrinsics(h, r);
        }
        if (oisCapable) ois(h, r);
        h.flags |= flags(r);
        return h;
    }

    /** LENS_INTRINSIC_CALIBRATION is in pre-correction active-array pixels: rescale to the payload (centre crop). */
    private void intrinsics(FrameHeader h, TotalCaptureResult r) {
        float[] k = hasIntrinsics ? r.get(CaptureResult.LENS_INTRINSIC_CALIBRATION) : null;
        if (k == null || k.length < 4 || preW <= 0 || preH <= 0) return;
        float s = Math.max(width / preW, height / preH);
        h.fx = k[0] * s;
        h.fy = k[1] * s;
        h.cx = k[2] * s - (preW * s - width) / 2f;
        h.cy = k[3] * s - (preH * s - height) / 2f;
        h.flags |= FrameHeader.FLAG_INTRINSICS_CALIBRATED;
    }

    /** Mean of the OIS samples of the frame, as the platform reports them (API 33+). */
    private static void ois(FrameHeader h, TotalCaptureResult r) {
        android.hardware.camera2.params.OisSample[] s = r.get(CaptureResult.STATISTICS_OIS_SAMPLES);
        if (s == null || s.length == 0) return;
        double x = 0, y = 0;
        for (android.hardware.camera2.params.OisSample o : s) {
            x += o.getXshift();
            y += o.getYshift();
        }
        h.oisShiftXPx = (float) (x / s.length);
        h.oisShiftYPx = (float) (y / s.length);
    }

    private static int flags(TotalCaptureResult r) {
        int f = 0;
        if (Boolean.TRUE.equals(r.get(CaptureResult.CONTROL_AE_LOCK))) f |= FrameHeader.FLAG_AE_LOCKED;
        Integer af = r.get(CaptureResult.CONTROL_AF_STATE);
        if (af != null && (af == CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED
                || af == CaptureResult.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED)) f |= FrameHeader.FLAG_AF_LOCKED;
        Integer ois = r.get(CaptureResult.LENS_OPTICAL_STABILIZATION_MODE);
        if (ois != null && ois == CaptureResult.LENS_OPTICAL_STABILIZATION_MODE_ON) f |= FrameHeader.FLAG_OIS_ON;
        Integer fl = r.get(CaptureResult.FLASH_STATE);
        if (fl != null && fl == CaptureResult.FLASH_STATE_FIRED) f |= FrameHeader.FLAG_FLASH_FIRED;
        return f;
    }

    private static long orZero(Long v) {
        return v == null ? 0L : v;
    }

    private static float orZero(Float v) {
        return v == null ? 0f : v;
    }
}
