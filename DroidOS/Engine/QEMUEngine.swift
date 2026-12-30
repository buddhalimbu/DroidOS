import Foundation
import Darwin

/// Runs QEMU inside the app. QEMU is a framework in the app bundle; its main loop runs on its own
/// thread until the device turns off. QEMU can only start once per app launch.
@MainActor
final class QEMUEngine: ObservableObject {
    /// A plain C callback for the exit trap; it can't capture anything.
    nonisolated static func handleEngineExit() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { QEMUEngine.shared.engineCalledExit() }
        }
    }

    static let shared = QEMUEngine()

    enum Status: Equatable {
        case idle
        case running(UUID)
        case stopped(code: Int32)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    /// The mode the running device started in.
    @Published private(set) var mode: EngineMode = .slow
    private(set) var hasStartedThisLaunch = false

    private typealias QemuInit = @convention(c) (Int32, UnsafeMutablePointer<UnsafePointer<CChar>?>?, UnsafeMutablePointer<UnsafePointer<CChar>?>?) -> Int32
    private typealias QemuMainLoop = @convention(c) () -> Void
    private typealias QemuCleanup = @convention(c) () -> Void

    /// QEMU's firmware and data files, copied from the engine build into the app.
    nonisolated static var dataDir: URL { Bundle.main.bundleURL.appendingPathComponent("qemu", isDirectory: true) }

    nonisolated static func frameworkURL(for arch: GuestArch, mode: EngineMode = .slow) -> URL {
        let name = "qemu-\(arch.rawValue)-softmmu" + (mode == .fast ? "-jit" : "")
        return Bundle.main.bundleURL
            .appendingPathComponent("Frameworks/\(name).framework/\(name)")
    }

    nonisolated static func isInstalled(for arch: GuestArch, mode: EngineMode = .slow) -> Bool {
        FileManager.default.fileExists(atPath: frameworkURL(for: arch, mode: mode).path)
    }

    nonisolated static func logURL(for folder: URL) -> URL { folder.appendingPathComponent("engine.log") }

    /// The last messages the engine wrote, for showing on screen.
    nonisolated static func logTail(for folder: URL, lines: Int = 8) -> String {
        guard let text = try? String(contentsOf: logURL(for: folder), encoding: .utf8) else { return "" }
        let useful = text.split(separator: "\n").filter { !$0.hasPrefix("DroidOS starting:") }
        return useful.suffix(lines).joined(separator: "\n")
    }

    /// QEMU needs the UEFI settings file to match the firmware's size. A raw file of the wrong
    /// size is set aside and replaced with a fresh one from the engine, which only resets
    /// UEFI boot settings, not Android or its data.
    nonisolated static func repairEFIVars(device: AndroidDevice, folder: URL) {
        guard let name = device.efiVarsFile else { return }
        let url = folder.appendingPathComponent(name)
        if ImportedImage.looksLikeQcow2(url) { return }
        let template = dataDir.appendingPathComponent(device.arch == .aarch64 ? "edk2-arm-vars.fd" : "edk2-i386-vars.fd")
        let fm = FileManager.default
        func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1 }
        let expected = size(template)
        guard expected > 0, size(url) != expected else { return }
        let backup = folder.appendingPathComponent(name + ".old")
        try? fm.removeItem(at: backup)
        try? fm.moveItem(at: url, to: backup)
        try? fm.copyItem(at: template, to: url)
    }

    /// The folder of the device that is running, for reading its log after the engine stops.
    private var runningFolder: URL?

    /// Called on the engine thread when QEMU calls exit(); the thread ends right after.
    fileprivate func engineCalledExit() {
        let folder = runningFolder
        Task { @MainActor in
            let tail = folder.map { Self.logTail(for: $0) } ?? ""
            self.status = .failed(tail.isEmpty ? "The engine stopped." : "The engine stopped:\n\(tail)")
        }
    }

    enum EngineError: LocalizedError {
        case notInstalled
        case alreadyUsed
        case loadFailed(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled:
                return "This copy of DroidOS has no Android engine yet. Install a newer build of the app."
            case .alreadyUsed:
                return "Close DroidOS and open it again to start another device. The engine can run once per launch."
            case .loadFailed(let reason):
                return "The Android engine didn't load: \(reason)"
            }
        }
    }

    func start(device: AndroidDevice, folder: URL) throws {
        guard Self.isInstalled(for: device.arch) else { throw EngineError.notInstalled }
        guard !hasStartedThisLaunch else { throw EngineError.alreadyUsed }

        // Use the JIT engine when iOS allows JIT right now, otherwise slow mode.
        let mode = EngineMode.current(for: device.arch)
        let path = Self.frameworkURL(for: device.arch, mode: mode).path
        guard let handle = dlopen(path, RTLD_LOCAL | RTLD_NOW) else {
            throw EngineError.loadFailed(String(cString: dlerror()))
        }
        guard let initSym = dlsym(handle, "qemu_init"),
              let loopSym = dlsym(handle, "qemu_main_loop"),
              let cleanupSym = dlsym(handle, "qemu_cleanup") else {
            throw EngineError.loadFailed("qemu_init was not found")
        }
        let qemuInit = unsafeBitCast(initSym, to: QemuInit.self)
        let qemuMainLoop = unsafeBitCast(loopSym, to: QemuMainLoop.self)
        let qemuCleanup = unsafeBitCast(cleanupSym, to: QemuCleanup.self)

        Self.repairEFIVars(device: device, folder: folder)
        let arguments = QEMUArguments.build(device: device, folder: folder, dataDir: Self.dataDir, mode: mode)
        self.mode = mode
        let logPath = Self.logURL(for: folder).path
        hasStartedThisLaunch = true
        status = .running(device.id)
        runningFolder = folder
        droidos_exit_trap_install { QEMUEngine.handleEngineExit() }

        let thread = Thread { [weak self] in
            // QEMU writes its messages to stderr; keep them beside the device for troubleshooting.
            freopen(logPath, "w", stderr)
            setvbuf(stderr, nil, _IONBF, 0)
            droidos_exit_trap_arm()
            fputs("DroidOS starting: \(arguments.joined(separator: " "))\n", stderr)

            var cStrings: [UnsafePointer<CChar>?] = arguments.map { UnsafePointer(strdup($0)) }
            cStrings.append(nil)
            var environment: [UnsafePointer<CChar>?] = [nil]
            let code: Int32 = cStrings.withUnsafeMutableBufferPointer { argv in
                environment.withUnsafeMutableBufferPointer { envp in
                    let result = qemuInit(Int32(arguments.count), argv.baseAddress, envp.baseAddress)
                    if result == 0 {
                        qemuMainLoop()
                        qemuCleanup()
                    }
                    return result
                }
            }
            fputs("DroidOS: engine stopped with code \(code)\n", stderr)
            Task { @MainActor in
                guard let self else { return }
                if code == 0 {
                    self.status = .stopped(code: 0)
                } else {
                    let tail = Self.logTail(for: folder)
                    self.status = .failed("The engine stopped with error \(code).\n\(tail)")
                }
            }
        }
        thread.name = "QEMU"
        thread.stackSize = 16 * 1024 * 1024
        thread.qualityOfService = .userInteractive
        thread.start()
    }
}
