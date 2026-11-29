// SPDX-License-Identifier: Apache-2.0
#include "scan3d/c_api.h"

#include <algorithm>
#include <vector>

#include "scan3d/capture.hpp"
#include "scan3d/dense.hpp"

namespace {

scan3d::RowPoseView to_view(const s3d_view& v) {
    scan3d::RowPoseView r;
    r.width = v.width;
    r.height = v.height;
    r.fx = v.fx;
    r.fy = v.fy;
    r.cx = v.cx;
    r.cy = v.cy;
    r.image = v.image;
    r.stride = v.stride;
    r.R = v.R;
    r.C = v.C;
    return r;
}

struct TsdfHandle {
    scan3d::TsdfVolume volume;
    scan3d::Mesh mesh;
    TsdfHandle(double vs, double tr) : volume(vs, tr) {}
};

}  // namespace

extern "C" {

int s3d_abi_version(void) { return 1; }

void s3d_census5x5(const uint8_t* img, int w, int h, int stride, uint32_t* out) {
    scan3d::census5x5(img, w, h, stride, out);
}

int s3d_plane_sweep(const s3d_view* ref, const s3d_view* sources, int num_sources, const s3d_sweep_params* params,
                    float* depth_out) {
    std::vector<scan3d::RowPoseView> src;
    for (int i = 0; i < num_sources; ++i) src.push_back(to_view(sources[i]));
    scan3d::SweepParams p;
    p.num_depths = params->num_depths;
    p.depth_min = params->depth_min;
    p.depth_max = params->depth_max;
    p.p1 = params->p1;
    p.p2 = params->p2;
    p.uniqueness = params->uniqueness;
    p.min_valid_sources = params->min_valid_sources;
    return scan3d::plane_sweep_sgm(to_view(*ref), src.data(), num_sources, p, depth_out);
}

int s3d_filter_consistency(const s3d_view* ref, float* ref_depth, const s3d_view* others,
                           const float* const* other_depths, int num_others, float rel_tol, int min_agree) {
    std::vector<scan3d::RowPoseView> o;
    for (int i = 0; i < num_others; ++i) o.push_back(to_view(others[i]));
    return scan3d::filter_depth_consistency(to_view(*ref), ref_depth, o.data(), other_depths, num_others, rel_tol,
                                            min_agree);
}

void* s3d_tsdf_create(double voxel_size, double truncation) { return new TsdfHandle(voxel_size, truncation); }
void s3d_tsdf_destroy(void* tsdf) { delete static_cast<TsdfHandle*>(tsdf); }

void s3d_tsdf_integrate(void* tsdf, const s3d_view* view, const float* depth, int pixel_step, float max_depth) {
    static_cast<TsdfHandle*>(tsdf)->volume.integrate(to_view(*view), depth, pixel_step, max_depth);
}

long long s3d_tsdf_extract(void* tsdf, float min_weight, long long* num_vertices) {
    auto* h = static_cast<TsdfHandle*>(tsdf);
    h->mesh = h->volume.extract(min_weight);
    *num_vertices = static_cast<long long>(h->mesh.vertices.size() / 3);
    return static_cast<long long>(h->mesh.faces.size() / 3);
}

void s3d_tsdf_copy_mesh(void* tsdf, float* vertices, int32_t* faces) {
    const auto* h = static_cast<TsdfHandle*>(tsdf);
    std::copy(h->mesh.vertices.begin(), h->mesh.vertices.end(), vertices);
    std::copy(h->mesh.faces.begin(), h->mesh.faces.end(), faces);
}

long long s3d_tsdf_block_count(void* tsdf) {
    return static_cast<long long>(static_cast<TsdfHandle*>(tsdf)->volume.block_count());
}

void* s3d_capture_open(const char* path, const char* library, const char* device_json, const char* session_json,
                       uint64_t create_time_ns, const char* run_id) {
    auto* w = new scan3d::CaptureWriter();
    if (!w->open(path, library, device_json, session_json, create_time_ns, {{"run_id", run_id}})) {
        delete w;
        return nullptr;
    }
    return w;
}

int s3d_capture_write_frame(void* cap, const char* camera_id, const uint8_t* header128, const uint8_t* pixels,
                            uint64_t publish_time_ns) {
    scan3d::FrameHeaderV1 h;
    if (!scan3d::decode_frame_header(header128, scan3d::kFrameHeaderBytes, &h)) return 0;
    return static_cast<scan3d::CaptureWriter*>(cap)->write_frame(camera_id, h, pixels, publish_time_ns) ? 1 : 0;
}

int s3d_capture_write_sensor(void* cap, const uint8_t* event40, uint64_t publish_time_ns) {
    scan3d::SensorEventV1 e;
    if (!scan3d::decode_sensor_event(event40, scan3d::kSensorEventBytes, &e)) return 0;
    return static_cast<scan3d::CaptureWriter*>(cap)->write_sensor(e, publish_time_ns) ? 1 : 0;
}

int s3d_capture_close(void* cap, const char* stats_json, uint64_t time_ns) {
    auto* w = static_cast<scan3d::CaptureWriter*>(cap);
    const bool ok = w->close(stats_json, time_ns);
    delete w;
    return ok ? 1 : 0;
}

}  // extern "C"
