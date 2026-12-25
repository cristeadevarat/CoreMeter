import CTelemetry
import Darwin
import Foundation

private func hasFlag(_ flags: UInt32, _ flag: cm_valid_flag_t) -> Bool {
    (flags & flag.rawValue) != 0
}

private func fmtWatts(_ flags: UInt32, _ flag: cm_valid_flag_t, _ value: Float) -> String {
    hasFlag(flags, flag) ? String(format: "%.2f W", value) : "N/A"
}

private func fmtTemp(_ flags: UInt32, _ flag: cm_valid_flag_t, _ value: Float) -> String {
    hasFlag(flags, flag) ? String(format: "%.1f C", value) : "N/A"
}

private func fmtPct(_ flags: UInt32, _ flag: cm_valid_flag_t, _ value: Float) -> String {
    hasFlag(flags, flag) ? String(format: "%.1f%%", value) : "N/A"
}

private func fmtGiB(_ bytes: UInt64) -> String {
    String(format: "%.2f GiB", Double(bytes) / 1_073_741_824.0)
}

private func fmtRate(_ bytesPerSec: Double) -> String {
    if bytesPerSec >= 1_048_576.0 {
        return String(format: "%.2f MB/s", bytesPerSec / 1_048_576.0)
    }
    return String(format: "%.1f KB/s", bytesPerSec / 1024.0)
}

private func diskName(_ disk: cm_disk_t) -> String {
    withUnsafeBytes(of: disk.name) { raw in
        let bytes = raw.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }
}

private let allFlags: [(String, cm_valid_flag_t)] = [
    ("CPU_POWER", CM_VALID_CPU_POWER),
    ("GPU_POWER", CM_VALID_GPU_POWER),
    ("ANE_POWER", CM_VALID_ANE_POWER),
    ("PKG_POWER", CM_VALID_PKG_POWER),
    ("CPU_TEMP", CM_VALID_CPU_TEMP),
    ("GPU_TEMP", CM_VALID_GPU_TEMP),
    ("SOC_TEMP", CM_VALID_SOC_TEMP),
    ("BATTERY_TEMP", CM_VALID_BATTERY_TEMP),
    ("CPU_USAGE", CM_VALID_CPU_USAGE),
    ("PE_USAGE", CM_VALID_PE_USAGE),
    ("MEMORY", CM_VALID_MEMORY),
    ("SWAP", CM_VALID_SWAP),
    ("DISK", CM_VALID_DISK),
]

guard let ctx = cm_create() else {
    fputs("error: cm_create() returned nil\n", stderr)
    exit(1)
}
defer { cm_destroy(ctx) }

for i in 1...3 {
    sleep(1)
    var snap = cm_snapshot_t()
    guard cm_sample(ctx, &snap) else {
        fputs("error: cm_sample() failed on sample \(i)\n", stderr)
        exit(1)
    }

    let f = snap.valid_flags
    print("=== Sample \(i)/3 (t=\(snap.timestamp_ns) ns) ===")
    print("Power:   CPU=\(fmtWatts(f, CM_VALID_CPU_POWER, snap.cpu_watts))  GPU=\(fmtWatts(f, CM_VALID_GPU_POWER, snap.gpu_watts))  ANE=\(fmtWatts(f, CM_VALID_ANE_POWER, snap.ane_watts))  Pkg=\(fmtWatts(f, CM_VALID_PKG_POWER, snap.package_watts))")
    print("Thermal: CPU=\(fmtTemp(f, CM_VALID_CPU_TEMP, snap.cpu_temp_c))  GPU=\(fmtTemp(f, CM_VALID_GPU_TEMP, snap.gpu_temp_c))  SoC=\(fmtTemp(f, CM_VALID_SOC_TEMP, snap.soc_temp_c))  Bat=\(fmtTemp(f, CM_VALID_BATTERY_TEMP, snap.battery_temp_c))")
    print("CPU:     Total=\(fmtPct(f, CM_VALID_CPU_USAGE, snap.cpu_total_pct))  P=\(fmtPct(f, CM_VALID_PE_USAGE, snap.p_core_pct))  E=\(fmtPct(f, CM_VALID_PE_USAGE, snap.e_core_pct))")

    if hasFlag(f, CM_VALID_MEMORY) {
        let swapStr = hasFlag(f, CM_VALID_SWAP) ? fmtGiB(snap.mem_swap_bytes) : "N/A"
        print("Memory:  Used=\(fmtGiB(snap.mem_used_bytes)) / \(fmtGiB(snap.mem_total_bytes))  Wired=\(fmtGiB(snap.mem_wired_bytes))  Comp=\(fmtGiB(snap.mem_compressed_bytes))  Swap=\(swapStr)")
    } else {
        print("Memory:  N/A")
    }

    if hasFlag(f, CM_VALID_DISK), snap.disk_count > 0 {
        withUnsafePointer(to: &snap.disks) { ptr in
            ptr.withMemoryRebound(to: cm_disk_t.self, capacity: Int(CM_MAX_DISKS)) { disks in
                for d in 0..<Int(snap.disk_count) {
                    let disk = disks[d]
                    let kind = disk.is_external ? "external" : "internal"
                    print("Disk[\(d)]: \(diskName(disk)) [\(kind)]  R=\(fmtRate(disk.read_bytes_per_sec))  W=\(fmtRate(disk.write_bytes_per_sec))")
                }
            }
        }
    } else {
        print("Disks:   N/A")
    }

    let active = allFlags.filter { hasFlag(f, $0.1) }.map(\.0)
    let unavailable = allFlags.filter { !hasFlag(f, $0.1) }.map(\.0)
    print("Active:      \(active.isEmpty ? "none" : active.joined(separator: ", "))")
    print("Unavailable: \(unavailable.isEmpty ? "none" : unavailable.joined(separator: ", "))")
    print()
}
