#include "internal.h"

#include <IOKit/IOKitLib.h>
#include <string.h>

typedef struct cm_disk_raw {
    uint64_t entry_id;
    char name[CM_DISK_NAME_LEN];
    bool is_external;
    uint64_t read_bytes;
    uint64_t write_bytes;
} cm_disk_raw_t;

static bool dict_get_u64(CFDictionaryRef dict, CFStringRef key, uint64_t *out) {
    CFTypeRef ref = CFDictionaryGetValue(dict, key);
    if (!ref || CFGetTypeID(ref) != CFNumberGetTypeID()) {
        return false;
    }
    int64_t v = 0;
    if (!CFNumberGetValue((CFNumberRef)ref, kCFNumberSInt64Type, &v)) {
        return false;
    }
    *out = (v < 0) ? 0 : (uint64_t)v;
    return true;
}

static bool dict_get_cstr(CFDictionaryRef dict, CFStringRef key,
                          char *buf, size_t buf_len) {
    CFTypeRef ref = CFDictionaryGetValue(dict, key);
    if (!ref || CFGetTypeID(ref) != CFStringGetTypeID()) {
        return false;
    }
    return CFStringGetCString((CFStringRef)ref, buf, (CFIndex)buf_len,
                              kCFStringEncodingUTF8);
}

static bool prop_get_bool(io_registry_entry_t entry, CFStringRef key, bool *out) {
    CFTypeRef ref = IORegistryEntryCreateCFProperty(entry, key, kCFAllocatorDefault, 0);
    if (!ref) {
        return false;
    }
    bool ok = (CFGetTypeID(ref) == CFBooleanGetTypeID());
    if (ok) {
        *out = CFBooleanGetValue((CFBooleanRef)ref);
    }
    CFRelease(ref);
    return ok;
}

static uint32_t read_disks(cm_disk_raw_t out[CM_MAX_DISKS]) {
    CFMutableDictionaryRef matching = IOServiceMatching("IOBlockStorageDriver");
    if (!matching) {
        return 0;
    }

    io_iterator_t iter = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) != KERN_SUCCESS) {
        return 0;
    }

    uint32_t count = 0;
    io_registry_entry_t driver = IO_OBJECT_NULL;
    while (count < CM_MAX_DISKS && (driver = IOIteratorNext(iter)) != IO_OBJECT_NULL) {
        io_iterator_t child_iter = IO_OBJECT_NULL;
        io_registry_entry_t media = IO_OBJECT_NULL;
        if (IORegistryEntryGetChildIterator(driver, kIOServicePlane, &child_iter) == KERN_SUCCESS) {
            io_registry_entry_t child = IO_OBJECT_NULL;
            while ((child = IOIteratorNext(child_iter)) != IO_OBJECT_NULL) {
                if (IOObjectConformsTo(child, "IOMedia")) {
                    media = child;
                    break;
                }
                IOObjectRelease(child);
            }
            IOObjectRelease(child_iter);
        }

        if (media == IO_OBJECT_NULL) {
            IOObjectRelease(driver);
            continue;
        }

        bool skip = false;
        bool is_external = false;
        bool has_location = false;
        char name[CM_DISK_NAME_LEN];
        name[0] = '\0';

        io_registry_entry_t parent = IO_OBJECT_NULL;
        if (IORegistryEntryGetParentEntry(driver, kIOServicePlane, &parent) == KERN_SUCCESS) {
            CFTypeRef proto_ref = IORegistryEntryCreateCFProperty(
                parent, CFSTR("Protocol Characteristics"), kCFAllocatorDefault, 0);
            if (proto_ref) {
                if (CFGetTypeID(proto_ref) == CFDictionaryGetTypeID()) {
                    char loc[64] = {0};
                    char interconnect[64] = {0};
                    if (dict_get_cstr((CFDictionaryRef)proto_ref,
                                      CFSTR("Physical Interconnect Location"),
                                      loc, sizeof(loc))) {
                        has_location = true;
                        if (strcmp(loc, "File") == 0) {
                            skip = true;
                        } else if (strcmp(loc, "External") == 0) {
                            is_external = true;
                        }
                    }
                    if (!skip &&
                        dict_get_cstr((CFDictionaryRef)proto_ref,
                                      CFSTR("Physical Interconnect"),
                                      interconnect, sizeof(interconnect))) {
                        if (strcmp(interconnect, "Virtual Interface") == 0) {
                            skip = true;
                        }
                    }
                }
                CFRelease(proto_ref);
            }

            if (!skip) {
                CFTypeRef dev_ref = IORegistryEntryCreateCFProperty(
                    parent, CFSTR("Device Characteristics"), kCFAllocatorDefault, 0);
                if (dev_ref) {
                    if (CFGetTypeID(dev_ref) == CFDictionaryGetTypeID()) {
                        dict_get_cstr((CFDictionaryRef)dev_ref,
                                      CFSTR("Product Name"),
                                      name, sizeof(name));
                    }
                    CFRelease(dev_ref);
                }
            }
            IOObjectRelease(parent);
        }

        if (skip) {
            IOObjectRelease(media);
            IOObjectRelease(driver);
            continue;
        }

        if (!has_location) {
            bool removable = false;
            bool ejectable = false;
            if (prop_get_bool(media, CFSTR("Removable"), &removable) && removable) {
                is_external = true;
            } else if (prop_get_bool(media, CFSTR("Ejectable"), &ejectable) && ejectable) {
                is_external = true;
            }
        }

        if (name[0] == '\0') {
            CFTypeRef bsd_ref = IORegistryEntryCreateCFProperty(
                media, CFSTR("BSD Name"), kCFAllocatorDefault, 0);
            if (bsd_ref) {
                if (CFGetTypeID(bsd_ref) == CFStringGetTypeID()) {
                    CFStringGetCString((CFStringRef)bsd_ref, name,
                                       (CFIndex)sizeof(name),
                                       kCFStringEncodingUTF8);
                }
                CFRelease(bsd_ref);
            }
        }
        if (name[0] == '\0') {
            io_name_t io_name;
            if (IORegistryEntryGetName(driver, io_name) == KERN_SUCCESS) {
                strncpy(name, io_name, sizeof(name) - 1);
                name[sizeof(name) - 1] = '\0';
            }
        }

        uint64_t read_bytes = 0;
        uint64_t write_bytes = 0;
        bool has_stats = false;
        CFTypeRef stats_ref = IORegistryEntryCreateCFProperty(
            driver, CFSTR("Statistics"), kCFAllocatorDefault, 0);
        if (stats_ref) {
            if (CFGetTypeID(stats_ref) == CFDictionaryGetTypeID()) {
                bool r = dict_get_u64((CFDictionaryRef)stats_ref,
                                      CFSTR("Bytes (Read)"), &read_bytes);
                bool w = dict_get_u64((CFDictionaryRef)stats_ref,
                                      CFSTR("Bytes (Write)"), &write_bytes);
                has_stats = r || w;
            }
            CFRelease(stats_ref);
        }

        uint64_t entry_id = 0;
        if (has_stats &&
            IORegistryEntryGetRegistryEntryID(driver, &entry_id) == KERN_SUCCESS) {
            out[count].entry_id = entry_id;
            strncpy(out[count].name, name, sizeof(out[count].name) - 1);
            out[count].name[sizeof(out[count].name) - 1] = '\0';
            out[count].is_external = is_external;
            out[count].read_bytes = read_bytes;
            out[count].write_bytes = write_bytes;
            count++;
        }

        IOObjectRelease(media);
        IOObjectRelease(driver);
    }

    IOObjectRelease(iter);
    return count;
}

static const cm_disk_prev_t *find_prev(const cm_disk_state_t *st, uint64_t id) {
    for (uint32_t i = 0; i < st->prev_count; i++) {
        if (st->prev[i].valid && st->prev[i].entry_id == id) {
            return &st->prev[i];
        }
    }
    return NULL;
}

void cm_disk_init(cm_disk_state_t *st) {
    memset(st, 0, sizeof(*st));
    cm_disk_reset(st);
}

void cm_disk_reset(cm_disk_state_t *st) {
    cm_disk_raw_t raw[CM_MAX_DISKS];
    uint32_t count = read_disks(raw);

    st->prev_count = count;
    for (uint32_t i = 0; i < count; i++) {
        st->prev[i].entry_id = raw[i].entry_id;
        st->prev[i].read_bytes = raw[i].read_bytes;
        st->prev[i].write_bytes = raw[i].write_bytes;
        st->prev[i].valid = true;
    }
    st->prev_ts_ns = cm_monotonic_ns();
    st->has_prev = (count > 0);
}

void cm_disk_sample(cm_disk_state_t *st, uint64_t now_ns, cm_snapshot_t *out) {
    cm_disk_raw_t raw[CM_MAX_DISKS];
    uint32_t count = read_disks(raw);

    if (st->has_prev && now_ns > st->prev_ts_ns && count > 0) {
        double dt_s = (double)(now_ns - st->prev_ts_ns) * 1e-9;
        uint32_t out_n = 0;

        for (uint32_t i = 0; i < count; i++) {
            const cm_disk_prev_t *p = find_prev(st, raw[i].entry_id);
            if (!p) {
                continue;
            }
            uint64_t d_read = (raw[i].read_bytes >= p->read_bytes)
                                  ? (raw[i].read_bytes - p->read_bytes)
                                  : 0;
            uint64_t d_write = (raw[i].write_bytes >= p->write_bytes)
                                   ? (raw[i].write_bytes - p->write_bytes)
                                   : 0;

            cm_disk_t *d = &out->disks[out_n++];
            strncpy(d->name, raw[i].name, sizeof(d->name) - 1);
            d->name[sizeof(d->name) - 1] = '\0';
            d->is_external = raw[i].is_external;
            d->read_bytes_per_sec = (double)d_read / dt_s;
            d->write_bytes_per_sec = (double)d_write / dt_s;
        }

        if (out_n > 0) {
            out->disk_count = out_n;
            out->valid_flags |= CM_VALID_DISK;
        }
    }

    st->prev_count = count;
    for (uint32_t i = 0; i < count; i++) {
        st->prev[i].entry_id = raw[i].entry_id;
        st->prev[i].read_bytes = raw[i].read_bytes;
        st->prev[i].write_bytes = raw[i].write_bytes;
        st->prev[i].valid = true;
    }
    st->prev_ts_ns = now_ns;
    st->has_prev = (count > 0);
}
