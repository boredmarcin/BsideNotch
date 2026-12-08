import AppKit
import Darwin

/// Finds the app an agent session runs in (terminal, editor) and brings it to the front.
enum AgentJump {
    private static let processNames = ["Claude Code": "claude", "Codex": "codex"]

    /// App that hosts the agent's process working in `cwd`; any process of that agent when the folder matches none.
    static func host(agent: String, cwd: String) -> NSRunningApplication? {
        guard let name = processNames[agent] else { return nil }
        let wanted = URL(fileURLWithPath: cwd).standardizedFileURL.path
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let agents = pids.prefix(max(0, count)).filter { runs($0, name) }
        let match = agents.first { workingFolder($0) == wanted } ?? agents.first
        var pid = match ?? 0
        // Up the parents until one is a regular app (shell -> terminal, or the editor's helper -> editor).
        for _ in 0..<32 where pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
            pid = parent(pid)
        }
        return nil
    }

    /// Brings the hosting app forward and, when Accessibility is allowed, raises its window titled after the folder.
    @MainActor @discardableResult static func focus(agent: String, cwd: String) -> Bool {
        guard let app = host(agent: agent, cwd: cwd), let bundle = app.bundleURL else { return false }
        if AXIsProcessTrusted() {
            let project = URL(fileURLWithPath: cwd).lastPathComponent
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &value)
            for window in value as? [AXUIElement] ?? [] {
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
                guard (title as? String)?.localizedCaseInsensitiveContains(project) == true else { continue }
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                break
            }
        }
        NSWorkspace.shared.openApplication(at: bundle, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// The process was started as `name` (argv[0], or argv[1] when a runtime such as node runs the script).
    /// The kernel's process name is no help: Claude Code's is its version number.
    private static func runs(_ pid: pid_t, _ name: String) -> Bool {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return false }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return false }
        // Layout: argc, executable path, zero padding, then the arguments, each zero-terminated.
        let fields = buffer[MemoryLayout<Int32>.size..<size].split(separator: 0, omittingEmptySubsequences: true)
        return fields.dropFirst().prefix(2).contains { field in
            URL(fileURLWithPath: String(decoding: field, as: UTF8.self)).lastPathComponent == name
        }
    }

    private static func workingFolder(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// Through sysctl, which also answers for root-owned parents such as `login`.
    private static func parent(_ pid: pid_t) -> pid_t {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }
}
