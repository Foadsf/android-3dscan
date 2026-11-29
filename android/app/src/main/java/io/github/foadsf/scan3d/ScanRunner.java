package io.github.foadsf.scan3d;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import android.os.Process;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** The scan3d actions probe, selftest and scan: each ends by writing report_<run>.json atomically. */
final class ScanRunner {
    private static final int FRAME_SLOTS = 12;
    private static final int SENSOR_QUEUE = 16384;
    private static final byte[] MCAP_MAGIC = {(byte) 0x89, 'M', 'C', 'A', 'P', '0', '\r', '\n'};

    private final Context ctx;
    private final File dir;

    ScanRunner(Context ctx, File dir) {
        this.ctx = ctx;
        this.dir = dir;
    }

    /** Runs the action and always writes the report. Returns the finished report. */
    JSONObject run(ScanParams p) {
        new File(dir, "report_" + p.runId + ".json").delete(); // a poller must never see a stale report
        JSONObject report = Report.start(p.action, p.runId, appVersion());
        try {
            switch (p.action) {
                case "probe": probe(report); break;
                case "selftest": selfTest(report, p); break;
                case "scan": scan(report, p); break;
                default: Report.error(report, "unknown action " + p.action);
            }
        } catch (Throwable t) {
            Report.error(report, t.toString());
        }
        try {
            File out = Report.write(dir, p.runId, report);
            android.util.Log.i("Scan3D", "report " + out + " status=" + report.optString("status"));
        } catch (IOException e) {
            android.util.Log.e("Scan3D", "report write failed", e);
        }
        return report;
    }

    private String appVersion() {
        try {
            return ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException e) {
            return "unknown";
        }
    }

    private boolean hasCamera() {
        return ctx.checkPermission(Manifest.permission.CAMERA, Process.myPid(), Process.myUid())
                == PackageManager.PERMISSION_GRANTED;
    }

    private void probe(JSONObject report) throws CameraAccessException {
        CameraManager cm = (CameraManager) ctx.getSystemService(Context.CAMERA_SERVICE);
        List<String> ids = cm == null ? new ArrayList<String>() : Arrays.asList(cm.getCameraIdList());
        Report.put(report, "device", DeviceInfo.device(ctx, cm, ids, true));
    }

    private void selfTest(JSONObject report, ScanParams p) throws IOException {
        File tmp = new File(ctx.getCacheDir(), "selftest_" + p.runId + ".mcap");
        JSONObject nat = new JSONObject();
        Report.put(report, "native", nat);
        Report.put(nat, "abi_version", NativeCapture.abiVersion());
        long rc = NativeCapture.selfTest(tmp.getAbsolutePath());
        long size = tmp.length();
        Report.put(nat, "capture_rc", rc);
        Report.put(nat, "capture_bytes", size);
        Report.put(nat, "mcap_magic", startsWithMagic(tmp));
        tmp.delete();
        if (rc != 0) Report.error(report, "native capture failed rc=" + rc);
        if (size <= 0) Report.error(report, "selftest capture is empty");
        if (!nat.optBoolean("mcap_magic")) Report.error(report, "selftest capture lacks the MCAP magic");
        JSONObject vk = new JSONObject();
        Report.put(vk, "available", false);
        Report.put(vk, "parity", "skipped");
        Report.put(vk, "error", "Vulkan backend is not built into this app");
        Report.put(report, "vulkan", vk);
    }

    private static boolean startsWithMagic(File f) throws IOException {
        byte[] b = new byte[MCAP_MAGIC.length];
        try (FileInputStream in = new FileInputStream(f)) {
            return in.read(b) == b.length && Arrays.equals(b, MCAP_MAGIC);
        }
    }

    private void scan(JSONObject report, ScanParams p) throws Exception {
        if (!hasCamera()) {
            Report.error(report, "camera permission not granted");
            return;
        }
        CameraManager cm = (CameraManager) ctx.getSystemService(Context.CAMERA_SERVICE);
        String id = p.camera != null ? p.camera : defaultCamera(cm);
        if (id == null || !Arrays.asList(cm.getCameraIdList()).contains(id)) {
            Report.error(report, "no camera " + id);
            return;
        }
        CameraCapture cam = new CameraCapture(cm, id, p.width, p.height, p.fps);
        boolean nativeOpen = false;
        try {
            cam.open();
            cam.convergeAndLock();
            JSONObject device = DeviceInfo.device(ctx, cm, Arrays.asList(id), false);
            JSONObject session = session(p, id, cam);
            File mcap = new File(dir, "scan_" + p.runId + ".mcap");
            nativeOpen = NativeCapture.open(mcap.getAbsolutePath(), id, device.toString(), session.toString(),
                    NativeCapture.nowNs(), p.runId, cam.size().getWidth() * cam.size().getHeight(), FRAME_SLOTS, SENSOR_QUEUE);
            if (!nativeOpen) {
                Report.error(report, "cannot create " + mcap);
                return;
            }
            Report.put(report, "imu", new JSONObject(NativeCapture.startImu(ctx.getPackageName())));
            long t0 = System.nanoTime();
            cam.pairer().setRecording(true);
            Thread.sleep(p.durationMs);
            cam.pairer().setRecording(false);
            Report.put(report, "recorded_ms", (System.nanoTime() - t0) / 1_000_000L);
            Report.put(report, "mcap", mcap.getAbsolutePath());
            Report.put(report, "device", device);
            Report.put(report, "session", session);
        } finally {
            cam.close();
            if (nativeOpen) finish(report, cam, p);
        }
    }

    private void finish(JSONObject report, CameraCapture cam, ScanParams p) throws org.json.JSONException {
        String stats = NativeCapture.close();
        if (stats == null) {
            Report.error(report, "could not finalise the capture file");
            return;
        }
        JSONObject s = new JSONObject(stats);
        int frames = s.optInt("frames");
        Report.put(report, "frames", frames);
        Report.put(report, "sensor_events", s.optInt("sensor_events"));
        Report.put(report, "dropped_frames", s.optInt("dropped_frames") + cam.pairer().unpairedFrames());
        Report.put(report, "queue_overflows", s.optInt("queue_overflows"));
        Report.put(report, "write_errors", s.optInt("write_errors"));
        Report.put(report, "duration_ms", p.durationMs);
        if (frames == 0) Report.error(report, "no frames captured");
        if (s.optInt("write_errors") > 0) Report.error(report, "capture write errors");
    }

    private JSONObject session(ScanParams p, String id, CameraCapture cam) {
        JSONObject s = new JSONObject();
        Report.put(s, "schema", "scan3d.session/1");
        Report.put(s, "run_id", p.runId);
        Report.put(s, "camera_id", id);
        Report.put(s, "width", cam.size().getWidth());
        Report.put(s, "height", cam.size().getHeight());
        Report.put(s, "target_fps", p.fps);
        Report.put(s, "duration_ms", p.durationMs);
        JSONArray range = new JSONArray();
        if (cam.fpsRange() != null) range.put(cam.fpsRange().getLower()).put(cam.fpsRange().getUpper());
        Report.put(s, "ae_fps_range", range);
        JSONObject c = new JSONObject();
        Report.put(c, "ae_lock", cam.aeLocked);
        Report.put(c, "af_lock", cam.afLocked);
        Report.put(c, "ois", "off");
        Report.put(c, "noise_reduction", "off");
        Report.put(s, "controls", c);
        return s;
    }

    private static String defaultCamera(CameraManager cm) throws CameraAccessException {
        String[] ids = cm.getCameraIdList();
        for (String id : ids) {
            Integer f = cm.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING);
            if (f != null && f == CameraCharacteristics.LENS_FACING_BACK) return id;
        }
        return ids.length > 0 ? ids[0] : null;
    }
}
