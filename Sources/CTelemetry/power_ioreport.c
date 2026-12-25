#include "internal.h"

#include <ctype.h>
#include <dlfcn.h>
#include <math.h>
#include <string.h>

typedef CFDictionaryRef (*fn_copy_channels_in_group_t)(
    CFStringRef group, CFStringRef subgroup, uint64_t a, uint64_t b, uint64_t c);
typedef CFTypeRef (*fn_create_subscription_t)(
    void *a, CFMutableDictionaryRef desired, CFMutableDictionaryRef *subbed,
    uint64_t b, CFTypeRef c);
typedef CFDictionaryRef (*fn_create_samples_t)(
    CFTypeRef sub, CFMutableDictionaryRef channels, CFTypeRef a);
typedef CFStringRef (*fn_get_channel_name_t)(CFDictionaryRef channel);
typedef CFStringRef (*fn_get_unit_label_t)(CFDictionaryRef channel);
typedef int64_t (*fn_simple_get_int_t)(CFDictionaryRef channel, int32_t idx);

static bool parse_energy_unit(const char *s, cm_energy_unit_t *out) {
    if (!s || !out) {
        return false;
    }
    while (*s && isspace((unsigned char)*s)) {
        s++;
    }
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) {
        len--;
    }
    if (len == 2 && s[0] == 'n' && s[1] == 'J') {
        *out = CM_ENERGY_UNIT_NJ;
        return true;
    }
    if ((len == 2 && s[0] == 'u' && s[1] == 'J') ||
        (len == 3 && (unsigned char)s[0] == 0xC2 &&
         (unsigned char)s[1] == 0xB5 && s[2] == 'J')) {
        *out = CM_ENERGY_UNIT_UJ;
        return true;
    }
    if (len == 2 && s[0] == 'm' && s[1] == 'J') {
        *out = CM_ENERGY_UNIT_MJ;
        return true;
    }
    if (len == 1 && s[0] == 'J') {
        *out = CM_ENERGY_UNIT_J;
        return true;
    }
    return false;
}

bool cm_compute_delta_watts(int64_t prev_raw, int64_t curr_raw,
                            cm_energy_unit_t unit, uint64_t dt_ns,
                            float *out_watts) {
    if (!out_watts || dt_ns == 0) {
        return false;
    }

    double scale = 0.0;
    switch (unit) {
    case CM_ENERGY_UNIT_NJ:
        scale = 1e-9;
        break;
    case CM_ENERGY_UNIT_UJ:
        scale = 1e-6;
        break;
    case CM_ENERGY_UNIT_MJ:
        scale = 1e-3;
        break;
    case CM_ENERGY_UNIT_J:
        scale = 1.0;
        break;
    default:
        return false;
    }

    uint64_t delta = 0;
    if (curr_raw >= prev_raw) {
        delta = (uint64_t)curr_raw - (uint64_t)prev_raw;
    } else if (prev_raw > 0 && curr_raw < 0) {
        /* 64-bit signed counter overflow wrap (INT64_MAX -> INT64_MIN) */
        delta = (uint64_t)curr_raw - (uint64_t)prev_raw;
    } else if (prev_raw >= 0 && curr_raw >= 0 &&
               (uint64_t)prev_raw >= 0xF0000000ULL &&
               (uint64_t)prev_raw <= 0xFFFFFFFFULL &&
               (uint64_t)curr_raw <= 0x0FFFFFFFULL) {
        /* 32-bit unsigned hardware counter wraparound */
        delta = (0x100000000ULL - (uint64_t)prev_raw) + (uint64_t)curr_raw;
    } else {
        *out_watts = 0.0f;
        return true;
    }

    double watts = ((double)delta * scale) / ((double)dt_ns * 1e-9);
    if (!isfinite(watts) || watts < 0.0) {
        watts = 0.0;
    }
    *out_watts = (float)watts;
    return true;
}

static bool cfstr_to_cstr(CFStringRef s, char *buf, size_t buf_len) {
    if (!s || !buf || buf_len == 0 || CFGetTypeID(s) != CFStringGetTypeID()) {
        return false;
    }
    return CFStringGetCString(s, buf, (CFIndex)buf_len, kCFStringEncodingUTF8);
}

static void read_rails(const cm_power_state_t *st,
                       cm_power_rail_t *out_cpu,
                       cm_power_rail_t *out_gpu,
                       cm_power_rail_t *out_ane) {
    memset(out_cpu, 0, sizeof(*out_cpu));
    memset(out_gpu, 0, sizeof(*out_gpu));
    memset(out_ane, 0, sizeof(*out_ane));

    if (!st->available || !st->subscription || !st->sub_channels) {
        return;
    }

    fn_create_samples_t fn_samples = NULL;
    fn_get_channel_name_t fn_name = NULL;
    fn_get_unit_label_t fn_unit = NULL;
    fn_simple_get_int_t fn_val = NULL;
    memcpy(&fn_samples, &st->fn_create_samples, sizeof(fn_samples));
    memcpy(&fn_name, &st->fn_get_channel_name, sizeof(fn_name));
    memcpy(&fn_unit, &st->fn_get_unit_label, sizeof(fn_unit));
    memcpy(&fn_val, &st->fn_simple_get_int, sizeof(fn_val));

    CFDictionaryRef sample = fn_samples(st->subscription, st->sub_channels, NULL);
    if (!sample) {
        return;
    }

    CFTypeRef arr_ref = CFDictionaryGetValue(sample, CFSTR("IOReportChannels"));
    if (!arr_ref || CFGetTypeID(arr_ref) != CFArrayGetTypeID()) {
        CFRelease(sample);
        return;
    }

    CFArrayRef channels = (CFArrayRef)arr_ref;
    CFIndex count = CFArrayGetCount(channels);

    cm_power_rail_t cpu_exact = {0};
    cm_power_rail_t cpu_fallback = {0};
    int64_t cpu_fb_sum = 0;
    cm_energy_unit_t cpu_fb_unit = CM_ENERGY_UNIT_MJ;
    bool cpu_fb_has_unit = false;

    for (CFIndex i = 0; i < count; i++) {
        CFTypeRef elem = CFArrayGetValueAtIndex(channels, i);
        if (!elem || CFGetTypeID(elem) != CFDictionaryGetTypeID()) {
            continue;
        }
        CFDictionaryRef ch = (CFDictionaryRef)elem;

        char name[128];
        char unit_str[32];
        if (!cfstr_to_cstr(fn_name(ch), name, sizeof(name)) ||
            !cfstr_to_cstr(fn_unit(ch), unit_str, sizeof(unit_str))) {
            continue;
        }

        cm_energy_unit_t unit;
        if (!parse_energy_unit(unit_str, &unit)) {
            continue;
        }

        int64_t val = fn_val(ch, 0);

        if (strcmp(name, "CPU Energy") == 0) {
            cpu_exact.raw = val;
            cpu_exact.unit = unit;
            cpu_exact.priority = 2;
            cpu_exact.valid = true;
        } else if (strcmp(name, "EACC_CPU") == 0 ||
                   strcmp(name, "PACC0_CPU") == 0 ||
                   strcmp(name, "PACC1_CPU") == 0) {
            if (!cpu_fb_has_unit) {
                cpu_fb_unit = unit;
                cpu_fb_has_unit = true;
            }
            if (unit == cpu_fb_unit) {
                cpu_fb_sum += val;
                cpu_fallback.raw = cpu_fb_sum;
                cpu_fallback.unit = cpu_fb_unit;
                cpu_fallback.priority = 1;
                cpu_fallback.valid = true;
            }
        } else if (strcmp(name, "GPU Energy") == 0) {
            /* Prefer "GPU Energy" (nJ) over "GPU" (mJ) to avoid double-counting */
            out_gpu->raw = val;
            out_gpu->unit = unit;
            out_gpu->priority = 2;
            out_gpu->valid = true;
        } else if (strcmp(name, "GPU") == 0 && out_gpu->priority < 1) {
            out_gpu->raw = val;
            out_gpu->unit = unit;
            out_gpu->priority = 1;
            out_gpu->valid = true;
        } else if (strcmp(name, "ANE Energy") == 0 || strcmp(name, "ANE") == 0) {
            if (out_ane->priority < 2) {
                out_ane->raw = val;
                out_ane->unit = unit;
                out_ane->priority = 2;
                out_ane->valid = true;
            }
        } else if (strcmp(name, "ANE0") == 0 && out_ane->priority < 1) {
            out_ane->raw = val;
            out_ane->unit = unit;
            out_ane->priority = 1;
            out_ane->valid = true;
        }
    }

    *out_cpu = cpu_exact.valid ? cpu_exact : cpu_fallback;
    CFRelease(sample);
}

static bool load_sym(void *handle, const char *name, void **out_ptr) {
    void *sym = dlsym(handle, name);
    if (!sym) {
        return false;
    }
    *out_ptr = sym;
    return true;
}

void cm_power_init(cm_power_state_t *st) {
    memset(st, 0, sizeof(*st));

    st->dl_handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY);
    if (!st->dl_handle) {
        return;
    }

    if (!load_sym(st->dl_handle, "IOReportCopyChannelsInGroup", &st->fn_copy_channels_in_group) ||
        !load_sym(st->dl_handle, "IOReportCreateSubscription", &st->fn_create_subscription) ||
        !load_sym(st->dl_handle, "IOReportCreateSamples", &st->fn_create_samples) ||
        !load_sym(st->dl_handle, "IOReportChannelGetChannelName", &st->fn_get_channel_name) ||
        !load_sym(st->dl_handle, "IOReportChannelGetUnitLabel", &st->fn_get_unit_label) ||
        !load_sym(st->dl_handle, "IOReportSimpleGetIntegerValue", &st->fn_simple_get_int)) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    fn_copy_channels_in_group_t fn_copy = NULL;
    fn_create_subscription_t fn_sub = NULL;
    memcpy(&fn_copy, &st->fn_copy_channels_in_group, sizeof(fn_copy));
    memcpy(&fn_sub, &st->fn_create_subscription, sizeof(fn_sub));

    CFDictionaryRef ch = fn_copy(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!ch) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    CFMutableDictionaryRef mutable_ch =
        CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, ch);
    CFRelease(ch);
    if (!mutable_ch) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    CFMutableDictionaryRef subbed = NULL;
    CFTypeRef sub = fn_sub(NULL, mutable_ch, &subbed, 0, NULL);
    CFRelease(mutable_ch);

    if (!sub || !subbed) {
        if (sub) {
            CFRelease(sub);
        }
        if (subbed) {
            CFRelease(subbed);
        }
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    st->subscription = sub;
    st->sub_channels = subbed;
    st->available = true;
    cm_power_reset(st);
}

void cm_power_reset(cm_power_state_t *st) {
    st->has_prev = false;
    if (!st->available) {
        return;
    }
    read_rails(st, &st->prev_cpu, &st->prev_gpu, &st->prev_ane);
    st->prev_ts_ns = cm_monotonic_ns();
    st->has_prev = st->prev_cpu.valid || st->prev_gpu.valid || st->prev_ane.valid;
}

void cm_power_sample(cm_power_state_t *st, uint64_t now_ns, cm_snapshot_t *out) {
    if (!st->available) {
        return;
    }

    cm_power_rail_t cpu, gpu, ane;
    read_rails(st, &cpu, &gpu, &ane);

    if (st->has_prev && now_ns > st->prev_ts_ns) {
        uint64_t dt_ns = now_ns - st->prev_ts_ns;
        float pkg_sum = 0.0f;
        bool any_valid = false;
        float w = 0.0f;

        if (st->prev_cpu.valid && cpu.valid &&
            st->prev_cpu.priority == cpu.priority &&
            st->prev_cpu.unit == cpu.unit &&
            cm_compute_delta_watts(st->prev_cpu.raw, cpu.raw, cpu.unit, dt_ns, &w)) {
            out->cpu_watts = w;
            out->valid_flags |= CM_VALID_CPU_POWER;
            pkg_sum += w;
            any_valid = true;
        }
        if (st->prev_gpu.valid && gpu.valid &&
            st->prev_gpu.priority == gpu.priority &&
            st->prev_gpu.unit == gpu.unit &&
            cm_compute_delta_watts(st->prev_gpu.raw, gpu.raw, gpu.unit, dt_ns, &w)) {
            out->gpu_watts = w;
            out->valid_flags |= CM_VALID_GPU_POWER;
            pkg_sum += w;
            any_valid = true;
        }
        if (st->prev_ane.valid && ane.valid &&
            st->prev_ane.priority == ane.priority &&
            st->prev_ane.unit == ane.unit &&
            cm_compute_delta_watts(st->prev_ane.raw, ane.raw, ane.unit, dt_ns, &w)) {
            out->ane_watts = w;
            out->valid_flags |= CM_VALID_ANE_POWER;
            pkg_sum += w;
            any_valid = true;
        }

        if (any_valid) {
            out->package_watts = pkg_sum;
            out->valid_flags |= CM_VALID_PKG_POWER;
        }
    }

    st->prev_cpu = cpu;
    st->prev_gpu = gpu;
    st->prev_ane = ane;
    st->prev_ts_ns = now_ns;
    st->has_prev = cpu.valid || gpu.valid || ane.valid;
}

void cm_power_destroy(cm_power_state_t *st) {
    if (st->subscription) {
        CFRelease(st->subscription);
        st->subscription = NULL;
    }
    if (st->sub_channels) {
        CFRelease(st->sub_channels);
        st->sub_channels = NULL;
    }
    if (st->dl_handle) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
    }
    st->available = false;
    st->has_prev = false;
}
