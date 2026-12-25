#ifndef COREMETER_INTERNAL_H
#define COREMETER_INTERNAL_H

#include "telemetry.h"

#include <CoreFoundation/CoreFoundation.h>
#include <mach/machine.h>
#include <mach/mach_port.h>
#include <mach/processor_info.h>

#define CM_MAX_CPUS 128

uint64_t cm_monotonic_ns(void);

typedef struct cm_power_rail {
    int64_t raw;
    cm_energy_unit_t unit;
    uint8_t priority;
    bool valid;
} cm_power_rail_t;

typedef struct cm_power_state {
    void *dl_handle;
    CFTypeRef subscription;
    CFMutableDictionaryRef sub_channels;
    void *fn_copy_channels_in_group;
    void *fn_create_subscription;
    void *fn_create_samples;
    void *fn_get_channel_name;
    void *fn_get_unit_label;
    void *fn_simple_get_int;
    bool available;
    bool has_prev;
    uint64_t prev_ts_ns;
    cm_power_rail_t prev_cpu;
    cm_power_rail_t prev_gpu;
    cm_power_rail_t prev_ane;
} cm_power_state_t;

#define CM_MAX_THERMAL_SENSORS 32

typedef struct cm_thermal_sensor {
    CFTypeRef service;
    uint8_t category; /* 1=cpu, 2=gpu, 3=soc, 4=battery */
} cm_thermal_sensor_t;

typedef struct cm_thermal_state {
    void *dl_handle;
    CFTypeRef client;
    void *fn_client_create;
    void *fn_client_set_matching;
    void *fn_client_copy_services;
    void *fn_service_copy_property;
    void *fn_service_copy_event;
    void *fn_event_get_float;
    cm_thermal_sensor_t sensors[CM_MAX_THERMAL_SENSORS];
    uint32_t sensor_count;
    bool available;
} cm_thermal_state_t;

typedef struct cm_memory_state {
    mach_port_t host;
    vm_size_t page_size;
    uint64_t mem_total_bytes;
    uint32_t e_cores;
    uint32_t p_cores;
    uint32_t prev_num_cpus;
    uint32_t prev_ticks[CM_MAX_CPUS][CPU_STATE_MAX];
    bool has_prev_cpu;
} cm_memory_state_t;

typedef struct cm_disk_prev {
    uint64_t entry_id;
    uint64_t read_bytes;
    uint64_t write_bytes;
    bool valid;
} cm_disk_prev_t;

typedef struct cm_disk_state {
    uint64_t prev_ts_ns;
    cm_disk_prev_t prev[CM_MAX_DISKS];
    uint32_t prev_count;
    bool has_prev;
} cm_disk_state_t;

void cm_power_init(cm_power_state_t *st);
void cm_power_sample(cm_power_state_t *st, uint64_t now_ns, cm_snapshot_t *out);
void cm_power_reset(cm_power_state_t *st);
void cm_power_destroy(cm_power_state_t *st);

void cm_thermal_init(cm_thermal_state_t *st);
void cm_thermal_sample(cm_thermal_state_t *st, cm_snapshot_t *out);
void cm_thermal_destroy(cm_thermal_state_t *st);

void cm_memory_init(cm_memory_state_t *st);
void cm_memory_sample(cm_memory_state_t *st, cm_snapshot_t *out);
void cm_memory_reset(cm_memory_state_t *st);
void cm_memory_destroy(cm_memory_state_t *st);

void cm_disk_init(cm_disk_state_t *st);
void cm_disk_sample(cm_disk_state_t *st, uint64_t now_ns, cm_snapshot_t *out);
void cm_disk_reset(cm_disk_state_t *st);

#endif /* COREMETER_INTERNAL_H */
