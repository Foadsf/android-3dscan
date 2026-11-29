// SPDX-License-Identifier: Apache-2.0
#include "imu_reader.hpp"

#include <chrono>
#include <cstdio>
#include <cstring>

namespace s3d_app {
namespace {

constexpr int kTypeAccelerometer = 1, kTypeGyroscope = 4, kTypeGyroUncal = 16, kTypeAccelUncal = 35;
constexpr int kFallbackRateUs = 5000;  // 200 Hz when the sensor reports no minimum delay

ASensorManager* get_manager(const std::string& pkg) {
#if __ANDROID_API__ >= 26
    return ASensorManager_getInstanceForPackage(pkg.c_str());
#else
    // getInstanceForPackage appeared in API 26; below that the deprecated singleton is the only entry.
    if (__builtin_available(android 26, *)) return ASensorManager_getInstanceForPackage(pkg.c_str());
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return ASensorManager_getInstance();
#pragma clang diagnostic pop
#endif
}

const ASensor* pick(ASensorManager* m, int preferred, int fallback, int* type) {
    if (const ASensor* s = ASensorManager_getDefaultSensor(m, preferred)) {
        *type = preferred;
        return s;
    }
    if (const ASensor* s = ASensorManager_getDefaultSensor(m, fallback)) {
        *type = fallback;
        return s;
    }
    *type = 0;
    return nullptr;
}

int fastest_rate_us(const ASensor* s) {
    const int d = s ? ASensor_getMinDelay(s) : 0;
    return d > 0 ? d : kFallbackRateUs;
}

}  // namespace

std::string ImuReader::start(const std::string& package_name, NativeCapture* sink) {
    stop();
    sink_ = sink;
    package_ = package_name;
    mgr_ = get_manager(package_);
    char buf[256];
    if (!mgr_) return "{\"gyro_type\":0,\"accel_type\":0,\"error\":\"no ASensorManager\"}";
    gyro_ = pick(mgr_, kTypeGyroUncal, kTypeGyroscope, &gyro_type_);
    accel_ = pick(mgr_, kTypeAccelerometer, kTypeAccelUncal, &accel_type_);
    gyro_rate_us_ = fastest_rate_us(gyro_);
    accel_rate_us_ = fastest_rate_us(accel_);
    ready_ = false;
    failed_ = false;
    running_ = true;
    thread_ = std::thread(&ImuReader::loop, this);
    for (int i = 0; i < 200 && !ready_ && !failed_; ++i) std::this_thread::sleep_for(std::chrono::milliseconds(5));
    std::snprintf(buf, sizeof buf,
                  "{\"gyro_type\":%d,\"accel_type\":%d,\"gyro_period_us\":%d,\"accel_period_us\":%d,\"queue\":%s}",
                  gyro_type_, accel_type_, gyro_rate_us_, accel_rate_us_, failed_ ? "false" : "true");
    return buf;
}

void ImuReader::stop() {
    running_ = false;
    if (thread_.joinable()) thread_.join();
}

void ImuReader::loop() {
    ALooper* looper = ALooper_prepare(ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);
    ASensorEventQueue* q = ASensorManager_createEventQueue(mgr_, looper, 1, nullptr, nullptr);
    if (!q) {
        failed_ = true;
        return;
    }
    const struct { const ASensor* s; int rate; } picks[2] = {{gyro_, gyro_rate_us_}, {accel_, accel_rate_us_}};
    for (const auto& p : picks) {
        if (!p.s) continue;
        ASensorEventQueue_enableSensor(q, p.s);
        ASensorEventQueue_setEventRate(q, p.s, p.rate);
    }
    ready_ = true;
    ASensorEvent ev[32];
    while (running_) {
        int fd, events;
        void* data;
        if (ALooper_pollOnce(100, &fd, &events, &data) < 0) continue;
        ssize_t n;
        while ((n = ASensorEventQueue_getEvents(q, ev, 32)) > 0) {
            const uint64_t arrival = boottime_ns();
            for (ssize_t i = 0; i < n; ++i) {
                scan3d::SensorEventV1 e;
                e.t_ns = ev[i].timestamp;
                e.type = ev[i].type;
                e.accuracy = ev[i].acceleration.status;
                std::memcpy(e.v, ev[i].data, sizeof e.v);
                sink_->offer_sensor(e, arrival);
            }
        }
    }
    for (const auto& p : picks) {
        if (p.s) ASensorEventQueue_disableSensor(q, p.s);
    }
    ASensorManager_destroyEventQueue(mgr_, q);
}

}  // namespace s3d_app
