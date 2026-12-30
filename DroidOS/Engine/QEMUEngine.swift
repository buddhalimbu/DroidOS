import Foundation
import Darwin

/// Runs QEMU inside the app. QEMU is a framework in the app bundle; its main loop runs on its own
/// thread until the device turns off. QEMU can only start once per app launch.
@MainActor
final class QEMUEngine: ObservableObject {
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

        let arguments = QEMUArguments.build(device: device, folder: folder, dataDir: Self.dataDir, mode: mode)
        self.mode = mode
        let logPath = Self.logURL(for: folder).path
        hasStartedThisLaunch = true
        status = .running(device.id)

        let thread = Thread { [weak self] in
            // QEMU writes its messages to stderr; keep them beside the device for troubleshooting.
            freopen(logPath, "w", stderr)
            setvbuf(stderr, nil, _IONBF, 0)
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
                self?.status = code == 0 ? .stopped(code: 0) : .failed("The engine stopped with error \(code). See engine.log in the device's folder.")
            }
        }
        thread.name = "QEMU"
        thread.stackSize = 16 * 1024 * 1024
        thread.qualityOfService = .userInteractive
        thread.start()
    }
}
