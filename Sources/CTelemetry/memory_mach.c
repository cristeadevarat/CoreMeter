#include "internal.h"

#include <mach/mach_host.h>
#include <mach/mach_init.h>
#include <mach/vm_map.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>

static void query_perf_levels(uint32_t *e_cores, uint32_t *p_cores) {
    *e_cores = 0;
    *p_cores = 0;

    int32_t nlevels = 0;
    size_t sz = sizeof(nlevels);
    if (sysctlbyname("hw.nperflevels", &nlevels, &sz, NULL, 0) != 0 || nlevels <= 0) {
        return;
    }

    for (int32_t i = 0; i < nlevels; i++) {
        char name_key[64];
        char cpu_key[64];
        char name[64];
        int32_t cpus = 0;

        snprintf(name_key, sizeof(name_key), "hw.perflevel%d.name", i);
        snprintf(cpu_key, sizeof(cpu_key), "hw.perflevel%d.logicalcpu", i);

        sz = sizeof(name);
        if (sysctlbyname(name_key, name, &sz, NULL, 0) != 0) {
            continue;
        }
        sz = sizeof(cpus);
        if (sysctlbyname(cpu_key, &cpus, &sz, NULL, 0) != 0 || cpus <= 0) {
            continue;
        }

        if (strcmp(name, "Efficiency") == 0) {
            *e_cores = (uint32_t)cpus;
        } else if (strcmp(name, "Performance") == 0) {
            *p_cores = (uint32_t)cpus;
        }
    }
}

void cm_memory_init(cm_memory_state_t *st) {
    memset(st, 0, sizeof(*st));

    st->host = mach_host_self();
    if (host_page_size(st->host, &st->page_size) != KERN_SUCCESS) {
        st->page_size = 16384;
    }

    uint64_t memsize = 0;
    size_t sz = sizeof(memsize);
    if (sysctlbyname("hw.memsize", &memsize, &sz, NULL, 0) == 0) {
        st->mem_total_bytes = memsize;
    }

    query_perf_levels(&st->e_cores, &st->p_cores);
    cm_memory_reset(st);
}

void cm_memory_reset(cm_memory_state_t *st) {
    st->has_prev_cpu = false;
    st->prev_num_cpus = 0;

    natural_t num_cpus = 0;
    processor_info_array_t cpu_info = NULL;
    mach_msg_type_number_t num_info = 0;

    if (host_processor_info(st->host, PROCESSOR_CPU_LOAD_INFO,
                            &num_cpus, &cpu_info, &num_info) != KERN_SUCCESS) {
        return;
    }

    uint32_t n = (num_cpus > CM_MAX_CPUS) ? CM_MAX_CPUS : (uint32_t)num_cpus;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t base = i * CPU_STATE_MAX;
        for (uint32_t s = 0; s < CPU_STATE_MAX; s++) {
            st->prev_ticks[i][s] = (uint32_t)cpu_info[base + s];
        }
    }
    st->prev_num_cpus = n;
    st->has_prev_cpu = (n > 0);

    vm_deallocate(mach_task_self(),
                  (vm_address_t)cpu_info,
                  (vm_size_t)num_info * sizeof(integer_t));
}

void cm_memory_sample(cm_memory_state_t *st, cm_snapshot_t *out) {
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(st->host, HOST_VM_INFO64,
                          (host_info64_t)&vm, &count) == KERN_SUCCESS) {
        uint64_t ps = (uint64_t)st->page_size;
        uint64_t wired = (uint64_t)vm.wire_count * ps;
        uint64_t compressed = (uint64_t)vm.compressor_page_count * ps;
        uint64_t app_pages = (vm.internal_page_count >= vm.purgeable_count)
                                 ? (uint64_t)(vm.internal_page_count - vm.purgeable_count)
                                 : 0;
        uint64_t app = app_pages * ps;

        out->mem_wired_bytes = wired;
        out->mem_compressed_bytes = compressed;
        out->mem_used_bytes = app + wired + compressed;
        out->mem_total_bytes = st->mem_total_bytes;
        out->valid_flags |= CM_VALID_MEMORY;
    }

    struct xsw_usage swap;
    size_t swap_sz = sizeof(swap);
    if (sysctlbyname("vm.swapusage", &swap, &swap_sz, NULL, 0) == 0) {
        out->mem_swap_bytes = swap.xsu_used;
        out->valid_flags |= CM_VALID_SWAP;
    }

    natural_t num_cpus = 0;
    processor_info_array_t cpu_info = NULL;
    mach_msg_type_number_t num_info = 0;

    if (host_processor_info(st->host, PROCESSOR_CPU_LOAD_INFO,
                            &num_cpus, &cpu_info, &num_info) == KERN_SUCCESS) {
        uint32_t n = (num_cpus > CM_MAX_CPUS) ? CM_MAX_CPUS : (uint32_t)num_cpus;

        if (st->has_prev_cpu && st->prev_num_cpus == n) {
            uint64_t total_busy = 0, total_all = 0;
            uint64_t e_busy = 0, e_all = 0;
            uint64_t p_busy = 0, p_all = 0;

            /* Apple Silicon enumerates E-cores first [0, e_cores) and P-cores after. */
            bool has_clusters = (st->e_cores > 0 && st->p_cores > 0 &&
                                 st->e_cores + st->p_cores == n);

            for (uint32_t i = 0; i < n; i++) {
                uint32_t base = i * CPU_STATE_MAX;
                uint32_t d_user = (uint32_t)cpu_info[base + CPU_STATE_USER] - st->prev_ticks[i][CPU_STATE_USER];
                uint32_t d_sys  = (uint32_t)cpu_info[base + CPU_STATE_SYSTEM] - st->prev_ticks[i][CPU_STATE_SYSTEM];
                uint32_t d_idle = (uint32_t)cpu_info[base + CPU_STATE_IDLE] - st->prev_ticks[i][CPU_STATE_IDLE];
                uint32_t d_nice = (uint32_t)cpu_info[base + CPU_STATE_NICE] - st->prev_ticks[i][CPU_STATE_NICE];

                uint64_t busy = (uint64_t)d_user + (uint64_t)d_sys + (uint64_t)d_nice;
                uint64_t all = busy + (uint64_t)d_idle;

                total_busy += busy;
                total_all += all;

                if (has_clusters) {
                    if (i < st->e_cores) {
                        e_busy += busy;
                        e_all += all;
                    } else {
                        p_busy += busy;
                        p_all += all;
                    }
                }
            }

            if (total_all > 0) {
                out->cpu_total_pct = (float)(100.0 * (double)total_busy / (double)total_all);
                out->valid_flags |= CM_VALID_CPU_USAGE;
            }
            if (has_clusters && e_all > 0 && p_all > 0) {
                out->e_core_pct = (float)(100.0 * (double)e_busy / (double)e_all);
                out->p_core_pct = (float)(100.0 * (double)p_busy / (double)p_all);
                out->valid_flags |= CM_VALID_PE_USAGE;
            }
        }

        for (uint32_t i = 0; i < n; i++) {
            uint32_t base = i * CPU_STATE_MAX;
            for (uint32_t s = 0; s < CPU_STATE_MAX; s++) {
                st->prev_ticks[i][s] = (uint32_t)cpu_info[base + s];
            }
        }
        st->prev_num_cpus = n;
        st->has_prev_cpu = (n > 0);

        vm_deallocate(mach_task_self(),
                      (vm_address_t)cpu_info,
                      (vm_size_t)num_info * sizeof(integer_t));
    }
}

void cm_memory_destroy(cm_memory_state_t *st) {
    if (st->host != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), st->host);
        st->host = MACH_PORT_NULL;
    }
    st->has_prev_cpu = false;
}
