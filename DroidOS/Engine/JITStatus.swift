import Foundation
import Darwin

@_silgen_name("csops")
private func csops(_ pid: pid_t, _ ops: UInt32, _ useraddr: UnsafeMutableRawPointer?, _ usersize: Int) -> Int32

/// Whether iOS lets DroidOS use JIT right now. A tool like StikDebug turns it on by attaching
/// a debugger to the app, which iOS marks as CS_DEBUGGED. UTM checks the same way.
enum JITStatus {
    private static let csOpsStatus: UInt32 = 0
    private static let csDebugged: UInt32 = 0x1000_0000

    static var isEnabled: Bool {
        var flags: UInt32 = 0
        let result = csops(getpid(), csOpsStatus, &flags, MemoryLayout<UInt32>.size)
        return result == 0 && (flags & csDebugged) != 0
    }

    /// Fast mode needs both JIT turned on and the JIT engine inside this build.
    static func canUseFastMode(for arch: GuestArch) -> Bool {
        isEnabled && QEMUEngine.isInstalled(for: arch, mode: .fast)
    }
}

enum EngineMode: String {
    /// Threaded interpreter: works on every iPhone.
    case slow
    /// QEMU's JIT: needs JIT turned on by a sideload or debugging tool.
    case fast

    var label: String { self == .fast ? "Fast mode · JIT on" : "Slow mode · JIT off" }
    var short: String { self == .fast ? "Fast" : "Slow" }

    static func current(for arch: GuestArch = .aarch64) -> EngineMode {
        JITStatus.canUseFastMode(for: arch) ? .fast : .slow
    }
}
