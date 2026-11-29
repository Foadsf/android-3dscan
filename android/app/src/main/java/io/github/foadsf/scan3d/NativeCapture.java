package io.github.foadsf.scan3d;

import java.nio.ByteBuffer;

/** JNI facade of the native capture writer (MCAP through the core's C API) and IMU reader. */
final class NativeCapture {
    static {
        System.loadLibrary("scan3d_jni");
    }

    private NativeCapture() {}

    /** s3d_abi_version() of the linked core. */
    static native int abiVersion();

    /** SystemClock.elapsedRealtimeNanos() equivalent (CLOCK_BOOTTIME). */
    static native long nowNs();

    static native boolean open(String path, String cameraId, String deviceJson, String sessionJson,
                               long createNs, String runId, int payloadBytes, int frameSlots, int sensorCapacity);

    /** Copies the Y plane into a queue slot and returns at once; false = dropped. Never blocks. */
    static native boolean offerFrame(byte[] header128, ByteBuffer plane, int width, int height, int rowStride,
                                     int pixelStride, long arrivalNs);

    /** Starts the NDK sensor thread; returns a JSON description of the chosen sensors. */
    static native String startImu(String packageName);

    static native void stopImu();

    /** Drains the queues and closes the file. Returns the stats JSON, or null if finalising failed. */
    static native String close();

    /** Writes a tiny capture to path through the C API: 0 on success, negative on failure. */
    static native long selfTest(String path);
}
