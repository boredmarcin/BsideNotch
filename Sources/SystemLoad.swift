import Foundation

/// Processor and memory load of the Mac, read from the kernel's own counters. No permission is needed.
enum SystemLoad {
    /// Processor tick counters: user, system, idle, nice.
    static func cpuTicks() -> [UInt32]? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
    }

    /// Bytes received and sent so far by each network interface, loopback left out. The counters are 32-bit and wrap.
    static func networkBytes() -> [String: NetBytes] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [:] }
        defer { freeifaddrs(list) }
        var result: [String: NetBytes] = [:]
        var next = list
        while let entry = next?.pointee {
            if entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                let name = String(cString: entry.ifa_name)
                if !name.hasPrefix("lo") { result[name] = NetBytes(down: data.ifi_ibytes, up: data.ifi_obytes) }
            }
            next = entry.ifa_next
        }
        return result
    }

    /// Bytes of memory in use and installed.
    static func memory() -> (used: UInt64, total: UInt64)? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let used = memoryUsed(internalPages: UInt64(info.internal_page_count), purgeable: UInt64(info.purgeable_count), wired: UInt64(info.wire_count),
                              compressed: UInt64(info.compressor_page_count), pageSize: UInt64(getpagesize()))
        return (used, ProcessInfo.processInfo.physicalMemory)
    }
}
