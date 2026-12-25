#include "internal.h"

#include <dlfcn.h>
#include <math.h>
#include <string.h>

/* Private Apple Silicon HID vendor temperature event constants */
#define CM_HID_PAGE_APPLE_VENDOR 0xff00
#define CM_HID_USAGE_TEMP_SENSOR 5
#define CM_HID_EVENT_TYPE_TEMP   15
#define CM_HID_FIELD_TEMP_LEVEL  ((uint32_t)(CM_HID_EVENT_TYPE_TEMP << 16))

enum {
    CM_THERM_CPU = 1,
    CM_THERM_GPU = 2,
    CM_THERM_SOC = 3,
    CM_THERM_BAT = 4
};

typedef CFTypeRef (*fn_hid_client_create_t)(CFAllocatorRef alloc);
typedef void (*fn_hid_client_set_matching_t)(CFTypeRef client, CFDictionaryRef match);
typedef CFArrayRef (*fn_hid_client_copy_services_t)(CFTypeRef client);
typedef CFTypeRef (*fn_hid_service_copy_property_t)(CFTypeRef service, CFStringRef key);
typedef CFTypeRef (*fn_hid_service_copy_event_t)(
    CFTypeRef service, int64_t type, int32_t options, int64_t timeout);
typedef double (*fn_hid_event_get_float_t)(CFTypeRef event, uint32_t field);

static bool load_sym(void *handle, const char *name, void **out_ptr) {
    void *sym = dlsym(handle, name);
    if (!sym) {
        return false;
    }
    *out_ptr = sym;
    return true;
}

static bool has_prefix(const char *s, const char *prefix) {
    return strncmp(s, prefix, strlen(prefix)) == 0;
}

static uint8_t classify_sensor(const char *name) {
    if (has_prefix(name, "eACC MTR Temp") ||
        has_prefix(name, "pACC MTR Temp") ||
        has_prefix(name, "PMU TP")) {
        return CM_THERM_CPU;
    }
    if (has_prefix(name, "GPU MTR Temp") ||
        has_prefix(name, "PMU Tg")) {
        return CM_THERM_GPU;
    }
    if (has_prefix(name, "SOC MTR Temp") ||
        has_prefix(name, "PMU tdie")) {
        return CM_THERM_SOC;
    }
    if (strstr(name, "gas gauge battery") != NULL) {
        return CM_THERM_BAT;
    }
    return 0;
}

static void cache_sensors(cm_thermal_state_t *st) {
    fn_hid_client_copy_services_t fn_services = NULL;
    fn_hid_service_copy_property_t fn_prop = NULL;
    memcpy(&fn_services, &st->fn_client_copy_services, sizeof(fn_services));
    memcpy(&fn_prop, &st->fn_service_copy_property, sizeof(fn_prop));

    CFArrayRef services = fn_services(st->client);
    if (!services) {
        return;
    }

    char seen_names[CM_MAX_THERMAL_SENSORS][64];
    CFIndex count = CFArrayGetCount(services);
    for (CFIndex i = 0; i < count && st->sensor_count < CM_MAX_THERMAL_SENSORS; i++) {
        CFTypeRef svc = CFArrayGetValueAtIndex(services, i);
        if (!svc) {
            continue;
        }
        CFTypeRef prod = fn_prop(svc, CFSTR("Product"));
        if (!prod) {
            continue;
        }
        char name[64];
        bool got_name = (CFGetTypeID(prod) == CFStringGetTypeID()) &&
                        CFStringGetCString((CFStringRef)prod, name,
                                           (CFIndex)sizeof(name),
                                           kCFStringEncodingUTF8);
        CFRelease(prod);
        if (!got_name) {
            continue;
        }

        uint8_t cat = classify_sensor(name);
        if (cat == 0) {
            continue;
        }

        /* Skip duplicate HID service entries exposing the exact same sensor name. */
        bool dup = false;
        for (uint32_t j = 0; j < st->sensor_count; j++) {
            if (strcmp(seen_names[j], name) == 0) {
                dup = true;
                break;
            }
        }
        if (dup) {
            continue;
        }

        CFRetain(svc);
        st->sensors[st->sensor_count].service = svc;
        st->sensors[st->sensor_count].category = cat;
        strncpy(seen_names[st->sensor_count], name, sizeof(seen_names[0]) - 1);
        seen_names[st->sensor_count][sizeof(seen_names[0]) - 1] = '\0';
        st->sensor_count++;
    }

    CFRelease(services);
}

void cm_thermal_init(cm_thermal_state_t *st) {
    memset(st, 0, sizeof(*st));

    st->dl_handle = dlopen(
        "/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!st->dl_handle) {
        return;
    }

    if (!load_sym(st->dl_handle, "IOHIDEventSystemClientCreate", &st->fn_client_create) ||
        !load_sym(st->dl_handle, "IOHIDEventSystemClientSetMatching", &st->fn_client_set_matching) ||
        !load_sym(st->dl_handle, "IOHIDEventSystemClientCopyServices", &st->fn_client_copy_services) ||
        !load_sym(st->dl_handle, "IOHIDServiceClientCopyProperty", &st->fn_service_copy_property) ||
        !load_sym(st->dl_handle, "IOHIDServiceClientCopyEvent", &st->fn_service_copy_event) ||
        !load_sym(st->dl_handle, "IOHIDEventGetFloatValue", &st->fn_event_get_float)) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    fn_hid_client_create_t fn_create = NULL;
    fn_hid_client_set_matching_t fn_match = NULL;
    memcpy(&fn_create, &st->fn_client_create, sizeof(fn_create));
    memcpy(&fn_match, &st->fn_client_set_matching, sizeof(fn_match));

    CFTypeRef client = fn_create(kCFAllocatorDefault);
    if (!client) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    int32_t page = CM_HID_PAGE_APPLE_VENDOR;
    int32_t usage = CM_HID_USAGE_TEMP_SENSOR;
    CFNumberRef cf_page = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &page);
    CFNumberRef cf_usage = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &usage);
    CFMutableDictionaryRef match = CFDictionaryCreateMutable(
        kCFAllocatorDefault, 2,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);

    if (!cf_page || !cf_usage || !match) {
        if (cf_page) {
            CFRelease(cf_page);
        }
        if (cf_usage) {
            CFRelease(cf_usage);
        }
        if (match) {
            CFRelease(match);
        }
        CFRelease(client);
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
        return;
    }

    CFDictionarySetValue(match, CFSTR("PrimaryUsagePage"), cf_page);
    CFDictionarySetValue(match, CFSTR("PrimaryUsage"), cf_usage);
    fn_match(client, match);

    CFRelease(cf_page);
    CFRelease(cf_usage);
    CFRelease(match);

    st->client = client;
    cache_sensors(st);
    st->available = (st->sensor_count > 0);
}

void cm_thermal_sample(cm_thermal_state_t *st, cm_snapshot_t *out) {
    if (!st->available || !st->client || st->sensor_count == 0) {
        return;
    }

    fn_hid_service_copy_event_t fn_event = NULL;
    fn_hid_event_get_float_t fn_float = NULL;
    memcpy(&fn_event, &st->fn_service_copy_event, sizeof(fn_event));
    memcpy(&fn_float, &st->fn_event_get_float, sizeof(fn_float));

    double cpu_sum = 0.0, gpu_sum = 0.0, soc_sum = 0.0, bat_sum = 0.0;
    uint32_t cpu_n = 0, gpu_n = 0, soc_n = 0, bat_n = 0;

    for (uint32_t i = 0; i < st->sensor_count; i++) {
        CFTypeRef ev = fn_event(st->sensors[i].service, CM_HID_EVENT_TYPE_TEMP, 0, 0);
        if (!ev) {
            continue;
        }
        double temp = fn_float(ev, CM_HID_FIELD_TEMP_LEVEL);
        CFRelease(ev);

        if (!isfinite(temp) || temp <= 0.0 || temp > 130.0) {
            continue;
        }

        switch (st->sensors[i].category) {
        case CM_THERM_CPU:
            cpu_sum += temp;
            cpu_n++;
            break;
        case CM_THERM_GPU:
            gpu_sum += temp;
            gpu_n++;
            break;
        case CM_THERM_SOC:
            soc_sum += temp;
            soc_n++;
            break;
        case CM_THERM_BAT:
            bat_sum += temp;
            bat_n++;
            break;
        default:
            break;
        }
    }

    if (cpu_n > 0) {
        out->cpu_temp_c = (float)(cpu_sum / (double)cpu_n);
        out->valid_flags |= CM_VALID_CPU_TEMP;
    }
    if (gpu_n > 0) {
        out->gpu_temp_c = (float)(gpu_sum / (double)gpu_n);
        out->valid_flags |= CM_VALID_GPU_TEMP;
    }
    if (soc_n > 0) {
        out->soc_temp_c = (float)(soc_sum / (double)soc_n);
        out->valid_flags |= CM_VALID_SOC_TEMP;
    }
    if (bat_n > 0) {
        out->battery_temp_c = (float)(bat_sum / (double)bat_n);
        out->valid_flags |= CM_VALID_BATTERY_TEMP;
    }
}

void cm_thermal_destroy(cm_thermal_state_t *st) {
    for (uint32_t i = 0; i < st->sensor_count; i++) {
        if (st->sensors[i].service) {
            CFRelease(st->sensors[i].service);
            st->sensors[i].service = NULL;
        }
    }
    st->sensor_count = 0;
    if (st->client) {
        CFRelease(st->client);
        st->client = NULL;
    }
    if (st->dl_handle) {
        dlclose(st->dl_handle);
        st->dl_handle = NULL;
    }
    st->available = false;
}
