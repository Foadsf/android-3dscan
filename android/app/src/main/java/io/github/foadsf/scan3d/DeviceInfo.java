package io.github.foadsf.scan3d;

import android.content.Context;
import android.graphics.ImageFormat;
import android.graphics.Rect;
import android.hardware.Sensor;
import android.hardware.SensorManager;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import android.hardware.camera2.params.StreamConfigurationMap;
import android.os.Build;
import android.util.Size;
import android.util.SizeF;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.List;

/** device.json-equivalent description (schema scan3d.device/1) read from CameraCharacteristics and sensors. */
final class DeviceInfo {
    private DeviceInfo() {}

    /** Device description with the given camera ids (all cameras for a probe, one for a scan). */
    static JSONObject device(Context ctx, CameraManager cm, List<String> cameraIds, boolean withSizes) {
        JSONObject dev = new JSONObject();
        Report.put(dev, "schema", "scan3d.device/1");
        Report.put(dev, "manufacturer", Build.MANUFACTURER);
        Report.put(dev, "model", Build.MODEL);
        Report.put(dev, "sdk_int", Build.VERSION.SDK_INT);
        Report.put(dev, "abis", new JSONArray(java.util.Arrays.asList(Build.SUPPORTED_ABIS)));
        JSONObject cams = new JSONObject();
        for (String id : cameraIds) {
            try {
                Report.put(cams, id, camera(cm.getCameraCharacteristics(id), withSizes));
            } catch (CameraAccessException | IllegalArgumentException e) {
                JSONObject err = new JSONObject();
                Report.put(err, "error", String.valueOf(e));
                Report.put(cams, id, err);
            }
        }
        Report.put(dev, "cameras", cams);
        Report.put(dev, "sensors", sensors(ctx));
        return dev;
    }

    static JSONObject camera(CameraCharacteristics c, boolean withSizes) {
        JSONObject o = new JSONObject();
        Integer facing = c.get(CameraCharacteristics.LENS_FACING);
        Report.put(o, "facing", facing == null ? "unknown" : facing == 0 ? "front" : facing == 1 ? "back"
                : facing == 2 ? "external" : "unknown");
        Report.put(o, "sensor_orientation", c.get(CameraCharacteristics.SENSOR_ORIENTATION));
        Integer ts = c.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE);
        Report.put(o, "timestamp_source", ts != null && ts == CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME
                ? "REALTIME" : "UNKNOWN");
        SizeF phys = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE);
        Report.put(o, "physical_size_mm", phys == null ? JSONObject.NULL : floats(phys.getWidth(), phys.getHeight()));
        Size pix = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE);
        Report.put(o, "pixel_array", pix == null ? JSONObject.NULL : floats(pix.getWidth(), pix.getHeight()));
        Report.put(o, "active_array", rect(c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)));
        float[] fl = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS);
        Report.put(o, "focal_lengths_mm", fl == null ? JSONObject.NULL : floats(fl));
        Report.put(o, "hardware_level", level(c.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)));
        Report.put(o, "min_focus_distance_diopters", c.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE));
        Object intr = JSONObject.NULL, pose = JSONObject.NULL;
        if (Build.VERSION.SDK_INT >= 23) {
            float[] k = c.get(CameraCharacteristics.LENS_INTRINSIC_CALIBRATION);
            if (k != null) intr = floats(k);
            float[] t = c.get(CameraCharacteristics.LENS_POSE_TRANSLATION);
            if (t != null) pose = floats(t);
            Report.put(o, "pre_correction_active_array",
                    rect(c.get(CameraCharacteristics.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE)));
        }
        Report.put(o, "intrinsic_calibration", intr);
        Report.put(o, "pose_translation", pose);
        if (withSizes) Report.put(o, "yuv_sizes", yuvSizes(c));
        return o;
    }

    static Size[] yuvSizeArray(CameraCharacteristics c) {
        StreamConfigurationMap m = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP);
        Size[] s = m == null ? null : m.getOutputSizes(ImageFormat.YUV_420_888);
        return s == null ? new Size[0] : s;
    }

    private static JSONArray yuvSizes(CameraCharacteristics c) {
        JSONArray a = new JSONArray();
        for (Size s : yuvSizeArray(c)) a.put(s.getWidth() + "x" + s.getHeight());
        return a;
    }

    private static JSONArray sensors(Context ctx) {
        JSONArray out = new JSONArray();
        SensorManager sm = (SensorManager) ctx.getSystemService(Context.SENSOR_SERVICE);
        if (sm == null) return out;
        for (Sensor s : sm.getSensorList(Sensor.TYPE_ALL)) {
            JSONObject o = new JSONObject();
            Report.put(o, "type", s.getType());
            Report.put(o, "name", s.getName());
            Report.put(o, "vendor", s.getVendor());
            Report.put(o, "min_delay_us", s.getMinDelay());
            Report.put(o, "max_range", s.getMaximumRange());
            Report.put(o, "resolution", s.getResolution());
            out.put(o);
        }
        return out;
    }

    private static Object rect(Rect r) {
        return r == null ? JSONObject.NULL : floats(r.left, r.top, r.right, r.bottom);
    }

    private static String level(Integer l) {
        if (l == null) return "unknown";
        switch (l) {
            case CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY: return "LEGACY";
            case CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED: return "LIMITED";
            case CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_FULL: return "FULL";
            case CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3: return "LEVEL_3";
            case 4: return "EXTERNAL";
            default: return "level_" + l;
        }
    }

    private static JSONArray floats(float... v) {
        JSONArray a = new JSONArray();
        for (float f : v) {
            try {
                a.put((double) f);
            } catch (org.json.JSONException e) {
                a.put(JSONObject.NULL);
            }
        }
        return a;
    }
}
