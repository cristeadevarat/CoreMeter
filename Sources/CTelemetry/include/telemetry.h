#ifndef COREMETER_TELEMETRY_H
#define COREMETER_TELEMETRY_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CM_MAX_DISKS 8
#define CM_DISK_NAME_LEN 64
#define CM_RING_MAX_CAP 512

typedef enum cm_valid_flag {
    CM_VALID_CPU_POWER    = 1u << 0,
    CM_VALID_GPU_POWER    = 1u << 1,
    CM_VALID_ANE_POWER    = 1u << 2,
    CM_VALID_PKG_POWER    = 1u << 3,
    CM_VALID_CPU_TEMP     = 1u << 4,
    CM_VALID_GPU_TEMP     = 1u << 5,
    CM_VALID_SOC_TEMP     = 1u << 6,
    CM_VALID_BATTERY_TEMP = 1u << 7,
    CM_VALID_CPU_USAGE    = 1u << 8,
    CM_VALID_PE_USAGE     = 1u << 9,
    CM_VALID_MEMORY       = 1u << 10,
    CM_VALID_SWAP         = 1u << 11,
    CM_VALID_DISK         = 1u << 12
} cm_valid_flag_t;

typedef struct cm_disk {
    char name[CM_DISK_NAME_LEN];
    bool is_external;
    double read_bytes_per_sec;
    double write_bytes_per_sec;
} cm_disk_t;

typedef struct cm_snapshot {
    uint64_t timestamp_ns;

    float cpu_watts;
    float gpu_watts;
    float ane_watts;
    float package_watts;

    float cpu_temp_c;
    float gpu_temp_c;
    float soc_temp_c;
    float battery_temp_c;

    float cpu_total_pct;
    float p_core_pct;
    float e_core_pct;

    uint64_t mem_used_bytes;
    uint64_t mem_wired_bytes;
    uint64_t mem_compressed_bytes;
    uint64_t mem_swap_bytes;
    uint64_t mem_total_bytes;

    cm_disk_t disks[CM_MAX_DISKS];
    uint32_t disk_count;

    uint32_t valid_flags;
} cm_snapshot_t;

typedef struct cm_ring {
    float data[CM_RING_MAX_CAP];
    size_t cap;
    size_t head;
    size_t count;
} cm_ring_t;

void cm_ring_init(cm_ring_t *r, size_t capacity);
void cm_ring_push(cm_ring_t *r, float value);
float cm_ring_get(const cm_ring_t *r, size_t index);
size_t cm_ring_count(const cm_ring_t *r);

typedef enum cm_energy_unit {
    CM_ENERGY_UNIT_NJ = 0,
    CM_ENERGY_UNIT_UJ = 1,
    CM_ENERGY_UNIT_MJ = 2,
    CM_ENERGY_UNIT_J  = 3
} cm_energy_unit_t;

bool cm_compute_delta_watts(int64_t prev_raw, int64_t curr_raw,
                            cm_energy_unit_t unit, uint64_t dt_ns,
                            float *out_watts);

typedef struct cm_ctx cm_ctx_t;

cm_ctx_t *cm_create(void);
bool cm_sample(cm_ctx_t *ctx, cm_snapshot_t *out);
void cm_reset_deltas(cm_ctx_t *ctx);
void cm_destroy(cm_ctx_t *ctx);

#define CM_MAX_TOP_PROCS 10
#define CM_PROC_NAME_LEN 64
#define CM_PROC_PATH_LEN 512

typedef enum cm_proc_sort {
    CM_PROC_SORT_CPU  = 0,
    CM_PROC_SORT_MEM  = 1,
    CM_PROC_SORT_DISK = 2
} cm_proc_sort_t;

typedef struct cm_proc_entry {
    int32_t pid;
    uint32_t proc_count;
    bool is_app_bundle;
    char name[CM_PROC_NAME_LEN];
    char path[CM_PROC_PATH_LEN];
    float cpu_pct;
    uint64_t mem_bytes;
    double disk_read_bytes_per_sec;
    double disk_write_bytes_per_sec;
} cm_proc_entry_t;

typedef struct cm_proc_snapshot {
    uint64_t timestamp_ns;
    uint32_t total_pids_seen;
    uint32_t accessible_pids;
    uint32_t count;
    cm_proc_entry_t entries[CM_MAX_TOP_PROCS];
} cm_proc_snapshot_t;

typedef struct cm_proc_ctx cm_proc_ctx_t;

cm_proc_ctx_t *cm_proc_create(void);
bool cm_proc_sample(cm_proc_ctx_t *ctx, cm_proc_sort_t sort_by,
                    bool group_by_app, cm_proc_snapshot_t *out);
void cm_proc_reset_deltas(cm_proc_ctx_t *ctx);
void cm_proc_destroy(cm_proc_ctx_t *ctx);

bool cm_proc_compute_cpu_pct(uint64_t prev_ticks, uint64_t curr_ticks,
                             uint64_t prev_start, uint64_t curr_start,
                             uint64_t dt_ns, uint32_t tb_numer, uint32_t tb_denom,
                             float *out_pct);
bool cm_proc_compute_disk_rate(uint64_t prev_bytes, uint64_t curr_bytes,
                               uint64_t prev_start, uint64_t curr_start,
                               uint64_t dt_ns, double *out_bps);
bool cm_proc_extract_app_bundle(const char *exec_path,
                                char *out_bundle_path, size_t bundle_cap,
                                char *out_app_name, size_t name_cap);

#ifdef __cplusplus
}
#endif

#endif /* COREMETER_TELEMETRY_H */
