import Foundation

/// Keeps every device in Documents/Devices/<id>/ with a device.json beside its disks.
/// The Documents folder shows in the Files app, so people can back up or remove disks there too.
@MainActor
final class DeviceStore: ObservableObject {
    static let shared = DeviceStore()

    @Published private(set) var devices: [AndroidDevice] = []

    nonisolated static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    nonisolated static var devicesRoot: URL { documents.appendingPathComponent("Devices", isDirectory: true) }
    nonisolated static var downloadsRoot: URL { documents.appendingPathComponent("Downloads", isDirectory: true) }
    nonisolated static var importsRoot: URL { documents.appendingPathComponent("Imports", isDirectory: true) }

    private init() {
        for url in [Self.devicesRoot, Self.downloadsRoot, Self.importsRoot] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        reload()
    }

    func folder(for device: AndroidDevice) -> URL {
        Self.devicesRoot.appendingPathComponent(device.id.uuidString, isDirectory: true)
    }

    func reload() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: Self.devicesRoot, includingPropertiesForKeys: nil)) ?? []
        var loaded: [AndroidDevice] = []
        for folder in folders {
            let file = folder.appendingPathComponent("device.json")
            guard let data = try? Data(contentsOf: file),
                  let device = try? JSONDecoder().decode(AndroidDevice.self, from: data) else { continue }
            loaded.append(device)
        }
        devices = loaded.sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ device: AndroidDevice) throws {
        let folder = folder(for: device)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(device).write(to: folder.appendingPathComponent("device.json"), options: .atomic)
        reload()
    }

    func delete(_ device: AndroidDevice) {
        try? FileManager.default.removeItem(at: folder(for: device))
        reload()
    }

    func markStarted(_ device: AndroidDevice) {
        var copy = device
        copy.lastStarted = Date()
        try? save(copy)
    }

    func diskUsage(of device: AndroidDevice) -> Int64 {
        let folder = folder(for: device)
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in items {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    nonisolated static var freeSpace: Int64? {
        let values = try? documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}
