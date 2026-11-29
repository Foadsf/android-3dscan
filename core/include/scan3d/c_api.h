/* android-3dscan: C ABI of the core, loaded by the Python tools through ctypes.
 * SPDX-License-Identifier: Apache-2.0 */
#ifndef SCAN3D_C_API_H
#define SCAN3D_C_API_H

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#if defined(SCAN3D_BUILDING_CAPI)
#define S3D_API __declspec(dllexport)
#else
#define S3D_API __declspec(dllimport)
#endif
#else
#define S3D_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int width, height;
    double fx, fy, cx, cy;
    const uint8_t* image; /* may be NULL for views used only for projection */
    int stride;
    const double* R; /* height x 9, row-major camera-to-world rotation per image row */
    const double* C; /* height x 3, camera centre per image row (world) */
} s3d_view;

typedef struct {
    int num_depths;
    double depth_min, depth_max;
    int p1, p2;
    float uniqueness;
    int min_valid_sources;
} s3d_sweep_params;

S3D_API int s3d_abi_version(void);
S3D_API void s3d_census5x5(const uint8_t* img, int w, int h, int stride, uint32_t* out);
S3D_API int s3d_plane_sweep(const s3d_view* ref, const s3d_view* sources, int num_sources,
                            const s3d_sweep_params* params, float* depth_out);
S3D_API int s3d_filter_consistency(const s3d_view* ref, float* ref_depth, const s3d_view* others,
                                   const float* const* other_depths, int num_others, float rel_tol, int min_agree);

S3D_API void* s3d_tsdf_create(double voxel_size, double truncation);
S3D_API void s3d_tsdf_destroy(void* tsdf);
S3D_API void s3d_tsdf_integrate(void* tsdf, const s3d_view* view, const float* depth, int pixel_step,
                                float max_depth);
/* Extracts the mesh into the handle; returns the triangle count and sets *num_vertices. */
S3D_API long long s3d_tsdf_extract(void* tsdf, float min_weight, long long* num_vertices);
S3D_API void s3d_tsdf_copy_mesh(void* tsdf, float* vertices, int32_t* faces);
S3D_API long long s3d_tsdf_block_count(void* tsdf);

/* Capture writer (same code as the phone) for desktop tools and byte-parity tests. */
S3D_API void* s3d_capture_open(const char* path, const char* library, const char* device_json,
                               const char* session_json, uint64_t create_time_ns, const char* run_id);
S3D_API int s3d_capture_write_frame(void* cap, const char* camera_id, const uint8_t* header128,
                                    const uint8_t* pixels, uint64_t publish_time_ns);
S3D_API int s3d_capture_write_sensor(void* cap, const uint8_t* event40, uint64_t publish_time_ns);
S3D_API int s3d_capture_close(void* cap, const char* stats_json, uint64_t time_ns);

#ifdef __cplusplus
}
#endif
#endif
