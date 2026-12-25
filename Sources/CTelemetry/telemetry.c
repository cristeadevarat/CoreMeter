#include "internal.h"

#include <stdlib.h>
#include <string.h>
#include <time.h>

struct cm_ctx {
    cm_power_state_t power;
    cm_thermal_state_t thermal;
    cm_memory_state_t memory;
    cm_disk_state_t disk;
};

uint64_t cm_monotonic_ns(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

void cm_ring_init(cm_ring_t *r, size_t capacity) {
    if (!r) {
        return;
    }
    memset(r, 0, sizeof(*r));
    r->cap = (capacity > CM_RING_MAX_CAP) ? CM_RING_MAX_CAP : capacity; 
}

void cm_ring_push(cm_ring_t *r, float value) {
    if (!r || r->cap == 0) {
        return;
    }
    r->data[r->head] = value;
    r->head = (r->head + 1) % r->cap;
    if (r->count < r->cap) {
        r->count++;
    }
}

float cm_ring_get(const cm_ring_t *r, size_t index) {
    if (!r || r->cap == 0 || index >= r->count) {
        return 0.0f;
    }
    size_t start = (r->count < r->cap) ? 0 : r->head;
    return r->data[(start + index) % r->cap];
}

size_t cm_ring_count(const cm_ring_t *r) {
    return r ? r->count : 0;
}

cm_ctx_t *cm_create(void) {
    cm_ctx_t *ctx = calloc(1, sizeof(*ctx));
    if (!ctx) {
        return NULL;
    }
    cm_power_init(&ctx->power);
    cm_thermal_init(&ctx->thermal);
    cm_memory_init(&ctx->memory);
    cm_disk_init(&ctx->disk);
    return ctx;
}

bool cm_sample(cm_ctx_t *ctx, cm_snapshot_t *out) {
    if (!ctx || !out) {
        return false;
    }
    memset(out, 0, sizeof(*out));
    uint64_t now_ns = cm_monotonic_ns();
    out->timestamp_ns = now_ns;

    cm_power_sample(&ctx->power, now_ns, out);
    cm_thermal_sample(&ctx->thermal, out);
    cm_memory_sample(&ctx->memory, out);
    cm_disk_sample(&ctx->disk, now_ns, out);
    return true;
}

void cm_reset_deltas(cm_ctx_t *ctx) {
    if (!ctx) {
        return;
    }
    cm_power_reset(&ctx->power);
    cm_memory_reset(&ctx->memory);
    cm_disk_reset(&ctx->disk);
}

void cm_destroy(cm_ctx_t *ctx) {
    if (!ctx) {
        return;
    }
    cm_power_destroy(&ctx->power);
    cm_thermal_destroy(&ctx->thermal);
    cm_memory_destroy(&ctx->memory);
    free(ctx);
}
