#include "internal.h"

#include <libproc.h>
#include <mach/mach_time.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>

#define CM_PROC_HASH_CAP 4096
#define CM_PROC_HASH_MASK (CM_PROC_HASH_CAP - 1)
#define CM_PROC_WORK_CAP 1024

typedef struct cm_proc_prev {
    int32_t pid;
    bool used;
    uint64_t start_abstime;
    uint64_t cpu_ticks;
    uint64_t read_bytes;
    uint64_t write_bytes;
} cm_proc_prev_t;

struct cm_proc_ctx {
    mach_timebase_info_data_t tb;
    uint64_t prev_ts_ns;
    bool has_prev;
    uint8_t cur_tab;
    cm_proc_prev_t tabs[2][CM_PROC_HASH_CAP];
    pid_t pid_buf[CM_PROC_HASH_CAP];
    cm_proc_entry_t work[CM_PROC_WORK_CAP];
};

static size_t hash_pid(int32_t pid) {
    return (size_t)(((uint32_t)pid * 2654435761u) & CM_PROC_HASH_MASK);
}

static void tab_insert(cm_proc_prev_t tab[CM_PROC_HASH_CAP],
                       int32_t pid,
                       uint64_t start_abstime,
                       uint64_t cpu_ticks,
                       uint64_t read_bytes,
                       uint64_t write_bytes) {
    size_t idx = hash_pid(pid);
    for (size_t i = 0; i < CM_PROC_HASH_CAP; i++) {
        cm_proc_prev_t *slot = &tab[(idx + i) & CM_PROC_HASH_MASK];
        if (!slot->used || slot->pid == pid) {
            slot->pid = pid;
            slot->used = true;
            slot->start_abstime = start_abstime;
            slot->cpu_ticks = cpu_ticks;
            slot->read_bytes = read_bytes;
            slot->write_bytes = write_bytes;
            return;
        }
    }
}

static const cm_proc_prev_t *tab_find(const cm_proc_prev_t tab[CM_PROC_HASH_CAP],
                                      int32_t pid) {
    size_t idx = hash_pid(pid);
    for (size_t i = 0; i < CM_PROC_HASH_CAP; i++) {
        const cm_proc_prev_t *slot = &tab[(idx + i) & CM_PROC_HASH_MASK];
        if (!slot->used) {
            return NULL;
        }
        if (slot->pid == pid) {
            return slot;
        }
    }
    return NULL;
}

static void safe_copy(char *dst, size_t dst_cap, const char *src, size_t src_len) {
    if (!dst || dst_cap == 0) {
        return;
    }
    if (!src) {
        dst[0] = '\0';
        return;
    }
    size_t n = (src_len < dst_cap - 1) ? src_len : (dst_cap - 1);
    memcpy(dst, src, n);
    dst[n] = '\0';
}

bool cm_proc_compute_cpu_pct(uint64_t prev_ticks, uint64_t curr_ticks,
                             uint64_t prev_start, uint64_t curr_start,
                             uint64_t dt_ns, uint32_t tb_numer, uint32_t tb_denom,
                             float *out_pct) {
    if (!out_pct || dt_ns == 0 || tb_denom == 0 || prev_start != curr_start) {
        return false;
    }
    if (curr_ticks < prev_ticks) {
        *out_pct = 0.0f;
        return true;
    }
    /* ri_user_time and ri_system_time are Mach absolute ticks on Apple Silicon. */
    double dcpu_ns = (double)(curr_ticks - prev_ticks) * (double)tb_numer / (double)tb_denom;
    double pct = 100.0 * dcpu_ns / (double)dt_ns;
    if (!(pct >= 0.0) || pct > 100000.0) {
        pct = 0.0;
    }
    *out_pct = (float)pct;
    return true;
}

bool cm_proc_compute_disk_rate(uint64_t prev_bytes, uint64_t curr_bytes,
                               uint64_t prev_start, uint64_t curr_start,
                               uint64_t dt_ns, double *out_bps) {
    if (!out_bps || dt_ns == 0 || prev_start != curr_start) {
        return false;
    }
    if (curr_bytes < prev_bytes) {
        *out_bps = 0.0;
        return true;
    }
    *out_bps = (double)(curr_bytes - prev_bytes) / ((double)dt_ns * 1e-9);
    return true;
}

bool cm_proc_extract_app_bundle(const char *exec_path,
                                char *out_bundle_path, size_t bundle_cap,
                                char *out_app_name, size_t name_cap) {
    if (!exec_path || exec_path[0] == '\0') {
        return false;
    }

    /* Match the first ".app/" so nested helper bundles roll up into the outer app. */
    const char *hit = strstr(exec_path, ".app/");
    size_t bundle_len = 0;
    if (hit) {
        bundle_len = (size_t)(hit - exec_path) + 4;
    } else {
        size_t full_len = strlen(exec_path);
        if (full_len > 4 && strcmp(exec_path + full_len - 4, ".app") == 0) {
            bundle_len = full_len;
        } else {
            return false;
        }
    }

    safe_copy(out_bundle_path, bundle_cap, exec_path, bundle_len);

    const char *base_end = exec_path + bundle_len - 4;
    const char *slash = base_end;
    while (slash > exec_path && slash[-1] != '/') {
        slash--;
    }
    size_t name_len = (size_t)(base_end - slash);
    safe_copy(out_app_name, name_cap, slash, name_len);
    return true;
}

static bool is_helper_path(const char *path) {
    return strstr(path, ".framework/") != NULL ||
           strstr(path, "Helper") != NULL ||
           strstr(path, "XPCServices/") != NULL;
}

static const char *path_basename(const char *path) {
    const char *slash = strrchr(path, '/');
    return slash ? (slash + 1) : path;
}

static bool entry_greater(const cm_proc_entry_t *a,
                          const cm_proc_entry_t *b,
                          cm_proc_sort_t sort_by) {
    switch (sort_by) {
    case CM_PROC_SORT_MEM:
        if (a->mem_bytes != b->mem_bytes) {
            return a->mem_bytes > b->mem_bytes;
        }
        break;
    case CM_PROC_SORT_DISK: {
        double da = a->disk_read_bytes_per_sec + a->disk_write_bytes_per_sec;
        double db = b->disk_read_bytes_per_sec + b->disk_write_bytes_per_sec;
        if (da != db) {
            return da > db;
        }
        break;
    }
    case CM_PROC_SORT_CPU:
    default:
        if (a->cpu_pct != b->cpu_pct) {
            return a->cpu_pct > b->cpu_pct;
        }
        break;
    }
    if (a->mem_bytes != b->mem_bytes) {
        return a->mem_bytes > b->mem_bytes;
    }
    return a->pid < b->pid;
}

cm_proc_ctx_t *cm_proc_create(void) {
    cm_proc_ctx_t *ctx = calloc(1, sizeof(*ctx));
    if (!ctx) {
        return NULL;
    }
    if (mach_timebase_info(&ctx->tb) != KERN_SUCCESS || ctx->tb.denom == 0) {
        ctx->tb.numer = 1;
        ctx->tb.denom = 1;
    }
    cm_proc_reset_deltas(ctx);
    return ctx;
}

void cm_proc_reset_deltas(cm_proc_ctx_t *ctx) {
    if (!ctx) {
        return;
    }
    memset(ctx->tabs[ctx->cur_tab], 0, sizeof(ctx->tabs[0]));
    int n_pids = proc_listallpids(ctx->pid_buf, (int)sizeof(ctx->pid_buf));
    if (n_pids > CM_PROC_HASH_CAP) {
        n_pids = CM_PROC_HASH_CAP;
    }
    for (int i = 0; i < n_pids; i++) {
        pid_t pid = ctx->pid_buf[i];
        if (pid <= 0) {
            continue;
        }
        struct rusage_info_v4 ru;
        if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ru) != 0) {
            continue;
        }
        tab_insert(ctx->tabs[ctx->cur_tab],
                   (int32_t)pid,
                   ru.ri_proc_start_abstime,
                   ru.ri_user_time + ru.ri_system_time,
                   ru.ri_diskio_bytesread,
                   ru.ri_diskio_byteswritten);
    }
    ctx->prev_ts_ns = cm_monotonic_ns();
    ctx->has_prev = true;
}

bool cm_proc_sample(cm_proc_ctx_t *ctx, cm_proc_sort_t sort_by,
                    bool group_by_app, cm_proc_snapshot_t *out) {
    if (!ctx || !out) {
        return false;
    }
    memset(out, 0, sizeof(*out));

    uint64_t now_ns = cm_monotonic_ns();
    out->timestamp_ns = now_ns;
    uint64_t dt_ns = (ctx->has_prev && now_ns > ctx->prev_ts_ns)
                         ? (now_ns - ctx->prev_ts_ns)
                         : 0;

    uint8_t next_tab = (uint8_t)(ctx->cur_tab ^ 1u);
    cm_proc_prev_t *cur = ctx->tabs[ctx->cur_tab];
    cm_proc_prev_t *nxt = ctx->tabs[next_tab];
    memset(nxt, 0, sizeof(ctx->tabs[0]));

    int n_pids = proc_listallpids(ctx->pid_buf, (int)sizeof(ctx->pid_buf));
    if (n_pids < 0) {
        n_pids = 0;
    }
    if (n_pids > CM_PROC_HASH_CAP) {
        n_pids = CM_PROC_HASH_CAP;
    }

    uint32_t seen = 0;
    uint32_t accessible = 0;
    uint32_t work_n = 0;
    char path_buf[PROC_PIDPATHINFO_MAXSIZE];
    char bundle_buf[CM_PROC_PATH_LEN];
    char app_name_buf[CM_PROC_NAME_LEN];

    for (int i = 0; i < n_pids; i++) {
        pid_t pid = ctx->pid_buf[i];
        if (pid <= 0) {
            continue;
        }
        seen++;

        struct rusage_info_v4 ru;
        if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ru) != 0) {
            continue;
        }
        accessible++;

        uint64_t cpu_ticks = ru.ri_user_time + ru.ri_system_time;
        tab_insert(nxt, (int32_t)pid, ru.ri_proc_start_abstime, cpu_ticks,
                   ru.ri_diskio_bytesread, ru.ri_diskio_byteswritten);

        float cpu_pct = 0.0f;
        double read_bps = 0.0;
        double write_bps = 0.0;
        if (dt_ns > 0) {
            const cm_proc_prev_t *prev = tab_find(cur, (int32_t)pid);
            if (prev) {
                (void)cm_proc_compute_cpu_pct(prev->cpu_ticks, cpu_ticks,
                                              prev->start_abstime, ru.ri_proc_start_abstime,
                                              dt_ns, ctx->tb.numer, ctx->tb.denom, &cpu_pct);
                (void)cm_proc_compute_disk_rate(prev->read_bytes, ru.ri_diskio_bytesread,
                                                prev->start_abstime, ru.ri_proc_start_abstime,
                                                dt_ns, &read_bps);
                (void)cm_proc_compute_disk_rate(prev->write_bytes, ru.ri_diskio_byteswritten,
                                                prev->start_abstime, ru.ri_proc_start_abstime,
                                                dt_ns, &write_bps);
            }
        }

        path_buf[0] = '\0';
        int plen = proc_pidpath(pid, path_buf, (uint32_t)sizeof(path_buf));
        if (plen <= 0) {
            path_buf[0] = '\0';
        }

        bool is_app = cm_proc_extract_app_bundle(path_buf, bundle_buf, sizeof(bundle_buf),
                                                 app_name_buf, sizeof(app_name_buf));

        if (!is_app) {
            if (path_buf[0] != '\0') {
                const char *base = path_basename(path_buf);
                safe_copy(app_name_buf, sizeof(app_name_buf), base, strlen(base));
            } else {
                int nlen = proc_name(pid, app_name_buf, (uint32_t)sizeof(app_name_buf));
                if (nlen <= 0) {
                    safe_copy(app_name_buf, sizeof(app_name_buf), "unknown", 7);
                }
            }
        }

        if (group_by_app) {
            uint32_t match = work_n;
            if (is_app) {
                for (uint32_t j = 0; j < work_n; j++) {
                    if (ctx->work[j].is_app_bundle &&
                        strcmp(ctx->work[j].path, bundle_buf) == 0) {
                        match = j;
                        break;
                    }
                }
            } else {
                for (uint32_t j = 0; j < work_n; j++) {
                    if (!ctx->work[j].is_app_bundle &&
                        strcmp(ctx->work[j].name, app_name_buf) == 0) {
                        match = j;
                        break;
                    }
                }
            }

            if (match < work_n) {
                cm_proc_entry_t *e = &ctx->work[match];
                e->cpu_pct += cpu_pct;
                e->mem_bytes += ru.ri_phys_footprint;
                e->disk_read_bytes_per_sec += read_bps;
                e->disk_write_bytes_per_sec += write_bps;
                e->proc_count++;
                if (is_app && !is_helper_path(path_buf)) {
                    e->pid = (int32_t)pid;
                }
            } else if (work_n < CM_PROC_WORK_CAP) {
                cm_proc_entry_t *e = &ctx->work[work_n++];
                memset(e, 0, sizeof(*e));
                e->pid = (int32_t)pid;
                e->proc_count = 1;
                e->is_app_bundle = is_app;
                safe_copy(e->name, sizeof(e->name), app_name_buf, strlen(app_name_buf));
                if (is_app) {
                    safe_copy(e->path, sizeof(e->path), bundle_buf, strlen(bundle_buf));
                } else {
                    safe_copy(e->path, sizeof(e->path), path_buf, strlen(path_buf));
                }
                e->cpu_pct = cpu_pct;
                e->mem_bytes = ru.ri_phys_footprint;
                e->disk_read_bytes_per_sec = read_bps;
                e->disk_write_bytes_per_sec = write_bps;
            }
        } else if (work_n < CM_PROC_WORK_CAP) {
            cm_proc_entry_t *e = &ctx->work[work_n++];
            memset(e, 0, sizeof(*e));
            e->pid = (int32_t)pid;
            e->proc_count = 1;
            e->is_app_bundle = is_app;
            if (path_buf[0] != '\0') {
                const char *base = path_basename(path_buf);
                safe_copy(e->name, sizeof(e->name), base, strlen(base));
            } else {
                safe_copy(e->name, sizeof(e->name), app_name_buf, strlen(app_name_buf));
            }
            safe_copy(e->path, sizeof(e->path), path_buf, strlen(path_buf));
            e->cpu_pct = cpu_pct;
            e->mem_bytes = ru.ri_phys_footprint;
            e->disk_read_bytes_per_sec = read_bps;
            e->disk_write_bytes_per_sec = write_bps;
        }
    }

    ctx->cur_tab = next_tab;
    ctx->prev_ts_ns = now_ns;
    ctx->has_prev = true;

    out->total_pids_seen = seen;
    out->accessible_pids = accessible;

    uint32_t top_n = (work_n < CM_MAX_TOP_PROCS) ? work_n : CM_MAX_TOP_PROCS;
    for (uint32_t i = 0; i < top_n; i++) {
        uint32_t best = i;
        for (uint32_t j = i + 1; j < work_n; j++) {
            if (entry_greater(&ctx->work[j], &ctx->work[best], sort_by)) {
                best = j;
            }
        }
        if (best != i) {
            cm_proc_entry_t tmp = ctx->work[i];
            ctx->work[i] = ctx->work[best];
            ctx->work[best] = tmp;
        }
        out->entries[i] = ctx->work[i];
    }
    out->count = top_n;
    return true;
}

void cm_proc_destroy(cm_proc_ctx_t *ctx) {
    free(ctx);
}
