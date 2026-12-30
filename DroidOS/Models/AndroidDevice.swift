import Foundation

enum GuestArch: String, Codable, CaseIterable, Identifiable {
    case aarch64
    case x86_64

    var id: String { rawValue }
    var label: String { self == .aarch64 ? "ARM64" : "x86_64" }
}

enum ScreenMode: String, Codable, CaseIterable, Identifiable {
    case phone
    case tablet

    var id: String { rawValue }
    var label: String { self == .phone ? "Phone, portrait" : "Tablet, landscape" }
    var resolution: (width: Int, height: Int) { self == .phone ? (720, 1440) : (1280, 800) }
}

struct DeviceDisk: Codable, Hashable {
    enum Kind: String, Codable { case disk, cdrom }
    var fileName: String
    var kind: Kind = .disk
    var format: String // "qcow2" or "raw"
}

struct AndroidDevice: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// What the user sees, such as "LineageOS · ARM64".
    var systemLabel: String
    var arch: GuestArch
    var ramMB: Int
    var cores: Int
    var screen: ScreenMode
    var disks: [DeviceDisk]
    /// UEFI variable store, kept in the device folder.
    var efiVarsFile: String?
    var imported: Bool = false
    var createdAt = Date()
    var lastStarted: Date?

    var summary: String {
        "\(ramMB / 1024) GB RAM · \(cores) cores · \(arch.label)"
    }
}
