import CTelemetry
import Darwin
import Testing

@Suite("Ring Buffer")
struct RingBufferTests {
    @Test("Empty and out-of-bounds reads")
    func emptyRing() {
        var ring = cm_ring_t()
        cm_ring_init(&ring, 4)
        #expect(cm_ring_count(&ring) == 0)
        #expect(cm_ring_get(&ring, 0) == 0)
        #expect(cm_ring_get(&ring, 99) == 0)
    }

    @Test("Partial and exact capacity fill preserves oldest-to-newest order")
    func partialAndExactFill() {
        var ring = cm_ring_t()
        cm_ring_init(&ring, 4)

        cm_ring_push(&ring, 10)
        cm_ring_push(&ring, 20)
        #expect(cm_ring_count(&ring) == 2)
        #expect(cm_ring_get(&ring, 0) == 10)
        #expect(cm_ring_get(&ring, 1) == 20)
        #expect(cm_ring_get(&ring, 2) == 0)

        cm_ring_push(&ring, 30)
        cm_ring_push(&ring, 40)
        #expect(cm_ring_count(&ring) == 4)
        #expect((0..<4).map { cm_ring_get(&ring, $0) } == [10, 20, 30, 40])
    }

    @Test("Single and multiple wraparounds keep newest entries in order")
    func wraparoundOrdering() {
        var ring = cm_ring_t()
        cm_ring_init(&ring, 3)

        for v in 1...8 {
            cm_ring_push(&ring, Float(v))
        }
        #expect(cm_ring_count(&ring) == 3)
        #expect((0..<3).map { cm_ring_get(&ring, $0) } == [6, 7, 8])
        #expect(cm_ring_get(&ring, 3) == 0)
    }

    @Test("Edge capacities and nil pointer safety")
    func edgeCases() {
        var zero = cm_ring_t()
        cm_ring_init(&zero, 0)
        cm_ring_push(&zero, 42)
        #expect(cm_ring_count(&zero) == 0)
        #expect(cm_ring_get(&zero, 0) == 0)

        var one = cm_ring_t()
        cm_ring_init(&one, 1)
        cm_ring_push(&one, 1)
        cm_ring_push(&one, 2)
        #expect(cm_ring_count(&one) == 1)
        #expect(cm_ring_get(&one, 0) == 2)

        var clamped = cm_ring_t()
        cm_ring_init(&clamped, Int(CM_RING_MAX_CAP) + 100)
        #expect(clamped.cap == Int(CM_RING_MAX_CAP))
        for i in 0..<(Int(CM_RING_MAX_CAP) + 5) {
            cm_ring_push(&clamped, Float(i))
        }
        #expect(cm_ring_count(&clamped) == Int(CM_RING_MAX_CAP))
        #expect(cm_ring_get(&clamped, 0) == 5)
        #expect(cm_ring_get(&clamped, Int(CM_RING_MAX_CAP) - 1) == Float(Int(CM_RING_MAX_CAP) + 4))

        cm_ring_init(nil, 4)
        cm_ring_push(nil, 1)
        #expect(cm_ring_get(nil, 0) == 0)
        #expect(cm_ring_count(nil) == 0)
    }
}

@Suite("Delta Power Math")
struct DeltaPowerMathTests {
    @Test("Unit scaling for nJ, uJ, mJ, and J")
    func unitScaling() {
        var w: Float = 0

        #expect(cm_compute_delta_watts(0, 2_000_000_000, CM_ENERGY_UNIT_NJ, 1_000_000_000, &w))
        #expect(abs(w - 2.0) < 0.0001)

        #expect(cm_compute_delta_watts(1_000_000, 3_500_000, CM_ENERGY_UNIT_UJ, 500_000_000, &w))
        #expect(abs(w - 5.0) < 0.0001)

        #expect(cm_compute_delta_watts(100, 1_600, CM_ENERGY_UNIT_MJ, 1_000_000_000, &w))
        #expect(abs(w - 1.5) < 0.0001)

        #expect(cm_compute_delta_watts(10, 16, CM_ENERGY_UNIT_J, 2_000_000_000, &w))
        #expect(abs(w - 3.0) < 0.0001)
    }

    @Test("Rejects zero dt and nil output pointer")
    func invalidInputs() {
        var w: Float = -1
        #expect(!cm_compute_delta_watts(0, 1000, CM_ENERGY_UNIT_MJ, 0, &w))
        #expect(!cm_compute_delta_watts(0, 1000, CM_ENERGY_UNIT_MJ, 1_000_000_000, nil))
    }

    @Test("Handles 32-bit unsigned and 64-bit signed counter wraparound")
    func wraparoundGuards() {
        var w: Float = 0

        #expect(cm_compute_delta_watts(0xFFFF_FF00, 0x0000_0100, CM_ENERGY_UNIT_MJ, 1_000_000_000, &w))
        #expect(abs(w - 0.512) < 0.001)

        let prev64 = Int64.max - 99
        let curr64 = Int64.min + 100
        // (INT64_MAX - prev64) + 1 + (curr64 - INT64_MIN) = 200 mJ over 1s = 0.2 W
        #expect(cm_compute_delta_watts(prev64, curr64, CM_ENERGY_UNIT_MJ, 1_000_000_000, &w))
        #expect(abs(w - 0.2) < 0.0001)
    }

    @Test("Clamps backward counter spikes and handles zero delta")
    func negativeSpikeAndZeroDelta() {
        var w: Float = -1
        #expect(cm_compute_delta_watts(5000, 4000, CM_ENERGY_UNIT_MJ, 1_000_000_000, &w))
        #expect(w == 0)

        w = -1
        #expect(cm_compute_delta_watts(1234, 1234, CM_ENERGY_UNIT_MJ, 1_000_000_000, &w))
        #expect(w == 0)
    }
}

@Suite("Telemetry Engine Smoke")
struct TelemetrySmokeTests {
    @Test("Create, sample, reset, sample, destroy twice with valid memory")
    func lifecycleSmoke() {
        for _ in 0..<2 {
            let ctx = cm_create()
            #expect(ctx != nil)
            guard let ctx else { return }

            usleep(100_000)
            var s1 = cm_snapshot_t()
            #expect(cm_sample(ctx, &s1))
            #expect(s1.timestamp_ns > 0)
            #expect((s1.valid_flags & CM_VALID_MEMORY.rawValue) != 0)
            #expect(s1.mem_total_bytes >= (1 << 30))
            #expect(s1.mem_used_bytes > 0)

            cm_reset_deltas(ctx)
            usleep(50_000)
            var s2 = cm_snapshot_t()
            #expect(cm_sample(ctx, &s2))
            #expect(s2.timestamp_ns >= s1.timestamp_ns)
            #expect((s2.valid_flags & CM_VALID_MEMORY.rawValue) != 0)

            cm_destroy(ctx)
        }
    }
}

@Suite("Process Scanner")
struct ProcessScannerTests {
    @Test("Delta CPU percent respects Mach timebase, negative clamp, and PID reuse")
    func cpuDeltaMath() {
        var pct: Float = -1

        // Apple Silicon timebase 125/3: 1s = 24,000,000 ticks -> 100% of 1 core.
        #expect(cm_proc_compute_cpu_pct(1000, 24_001_000, 500, 500, 1_000_000_000, 125, 3, &pct))
        #expect(abs(pct - 100.0) < 0.05)

        // 1/1 timebase: 2s worth of CPU ticks over 1s -> 200%.
        #expect(cm_proc_compute_cpu_pct(0, 2_000_000_000, 77, 77, 1_000_000_000, 1, 1, &pct))
        #expect(abs(pct - 200.0) < 0.05)

        // Negative delta clamps to 0.
        #expect(cm_proc_compute_cpu_pct(5000, 4000, 10, 10, 1_000_000_000, 125, 3, &pct))
        #expect(pct == 0)

        // PID reuse (start_abstime mismatch), zero dt, zero denom, nil out rejected.
        #expect(!cm_proc_compute_cpu_pct(100, 200, 10, 20, 1_000_000_000, 125, 3, &pct))
        #expect(!cm_proc_compute_cpu_pct(100, 200, 10, 10, 0, 125, 3, &pct))
        #expect(!cm_proc_compute_cpu_pct(100, 200, 10, 10, 1_000_000_000, 125, 0, &pct))
        #expect(!cm_proc_compute_cpu_pct(100, 200, 10, 10, 1_000_000_000, 125, 3, nil))
    }

    @Test("Delta disk rate respects negative clamp and PID reuse")
    func diskDeltaMath() {
        var bps: Double = -1

        #expect(cm_proc_compute_disk_rate(1024, 1_049_600, 42, 42, 1_000_000_000, &bps))
        #expect(abs(bps - 1_048_576.0) < 0.1)

        #expect(cm_proc_compute_disk_rate(5000, 4000, 42, 42, 1_000_000_000, &bps))
        #expect(bps == 0)

        #expect(!cm_proc_compute_disk_rate(0, 1000, 1, 2, 1_000_000_000, &bps))
        #expect(!cm_proc_compute_disk_rate(0, 1000, 1, 1, 0, &bps))
        #expect(!cm_proc_compute_disk_rate(0, 1000, 1, 1, 1_000_000_000, nil))
    }

    @Test("Extracts outer .app bundle and rolls nested helpers into parent app")
    func appBundleExtraction() {
        var bundle = [CChar](repeating: 0, count: Int(CM_PROC_PATH_LEN))
        var name = [CChar](repeating: 0, count: Int(CM_PROC_NAME_LEN))

        let standard = "/Applications/Safari.app/Contents/MacOS/Safari"
        #expect(cm_proc_extract_app_bundle(standard, &bundle, bundle.count, &name, name.count))
        #expect(String(decoding: bundle.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "/Applications/Safari.app")
        #expect(String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "Safari")

        let nested = "/Applications/MyApp.app/Contents/Frameworks/MyApp Helper (GPU).app/Contents/MacOS/MyApp Helper (GPU)"
        #expect(cm_proc_extract_app_bundle(nested, &bundle, bundle.count, &name, name.count))
        #expect(String(decoding: bundle.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "/Applications/MyApp.app")
        #expect(String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "MyApp")

        let bare = "/System/Library/CoreServices/Finder.app"
        #expect(cm_proc_extract_app_bundle(bare, &bundle, bundle.count, &name, name.count))
        #expect(String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == "Finder")

        #expect(!cm_proc_extract_app_bundle("/usr/libexec/mds", &bundle, bundle.count, &name, name.count))
        #expect(!cm_proc_extract_app_bundle("", &bundle, bundle.count, &name, name.count))
        #expect(!cm_proc_extract_app_bundle(nil, &bundle, bundle.count, &name, name.count))
    }

    @Test("Live cm_proc lifecycle runs twice cleanly in grouped and raw modes")
    func liveProcessSmoke() {
        for _ in 0..<2 {
            let ctx = cm_proc_create()
            #expect(ctx != nil)
            guard let ctx else { return }

            usleep(120_000)
            var grouped = cm_proc_snapshot_t()
            #expect(cm_proc_sample(ctx, CM_PROC_SORT_MEM, true, &grouped))
            #expect(grouped.accessible_pids > 0)
            #expect(grouped.count > 0)
            #expect(grouped.entries.0.mem_bytes > 0)

            var raw = cm_proc_snapshot_t()
            #expect(cm_proc_sample(ctx, CM_PROC_SORT_CPU, false, &raw))
            #expect(raw.count > 0)

            cm_proc_reset_deltas(ctx)
            var afterReset = cm_proc_snapshot_t()
            #expect(cm_proc_sample(ctx, CM_PROC_SORT_DISK, true, &afterReset))
            #expect(afterReset.count > 0)

            cm_proc_destroy(ctx)
        }
    }
}
