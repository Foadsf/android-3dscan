// IMU capture through the NDK sensor API on its own looper thread.
// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <android/looper.h>
#include <android/sensor.h>

#include <atomic>
#include <string>
#include <thread>

#include "native_capture.hpp"

namespace s3d_app {

class ImuReader {
public:
    ~ImuReader() { stop(); }
    // Picks gyro (16 else 4) and accelerometer (1 else 35) at their fastest rate. Returns a JSON description
    // of what was chosen; "gyro_type"/"accel_type" are 0 if absent. Events go to sink.
    std::string start(const std::string& package_name, NativeCapture* sink);
    void stop();

private:
    void loop();

    NativeCapture* sink_ = nullptr;
    std::thread thread_;
    std::atomic<bool> running_{false};
    std::string package_;
    ASensorManager* mgr_ = nullptr;
    const ASensor* gyro_ = nullptr;
    const ASensor* accel_ = nullptr;
    int gyro_type_ = 0, accel_type_ = 0;
    int gyro_rate_us_ = 0, accel_rate_us_ = 0;
    std::atomic<bool> ready_{false};
    std::atomic<bool> failed_{false};
};

}  // namespace s3d_app
