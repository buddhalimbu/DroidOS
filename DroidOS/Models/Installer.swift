import Foundation
import ZIPFoundation

/// Where a new device's disks come from.
enum InstallSource: Hashable {
    /// A UTM bundle zip downloaded from the Library.
    case catalog(CatalogItem, zip: URL)
    /// A file the person imported, already copied into Documents/Imports.
    case imported(ImportedImage)

    var arch: GuestArch? {
        switch self {
        case .catalog(let item, _): return item.arch
        case .imported(let image): return image.detectedArch
        }
    }

    var systemLabel: String {
        switch self {
        case .catalog(let item, _): return item.title
        case .imported(let image): return image.displayName
        }
    }

    var needsBlankDisk: Bool {
        if case .imported(let image) = self { return image.kind == .iso }
        return false
    }
}

struct ImportedImage: Hashable {
    enum Kind: String { case utmZip, qcow2, rawDisk, iso }
    let url: URL
    let kind: Kind
    let size: Int64
    let detectedArch: GuestArch?
    var displayName: String { url.deletingPathExtension().lastPathComponent }

    var kindLabel: String {
        switch kind {
        case .utmZip: return "UTM bundle (zip)"
        case .qcow2: return "QEMU disk (qcow2)"
        case .rawDisk: return "Raw disk image"
        case .iso: return "Install disc (ISO)"
        }
    }

    /// Copies a picked file into the app and works out what it is.
    static func importFile(from picked: URL) throws -> ImportedImage {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        let destination = DeviceStore.importsRoot.appendingPathComponent(picked.lastPathComponent)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.copyItem(at: picked, to: destination)
        return try inspect(destination)
    }

    static func inspect(_ url: URL) throws -> ImportedImage {
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let ext = url.pathExtension.lowercased()
        let lowerName = url.lastPathComponent.lowercased()
        var arch: GuestArch?
        if lowerName.contains("x86_64") || lowerName.contains("amd64") || lowerName.contains("x86") {
            arch = .x86_64
        } else if lowerName.contains("arm64") || lowerName.contains("aarch64") {
            arch = .aarch64
        }
        let kind: Kind
        switch ext {
        case "zip": kind = .utmZip
        case "qcow2": kind = .qcow2
        case "iso": kind = .iso
        default:
            kind = Self.looksLikeQcow2(url) ? .qcow2 : .rawDisk
        }
        return ImportedImage(url: url, kind: kind, size: size, detectedArch: arch)
    }

    static func looksLikeQcow2(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let magic = (try? handle.read(upToCount: 4)) ?? Data()
        return magic == Data([0x51, 0x46, 0x49, 0xfb]) // "QFI\xfb"
    }
}

struct DeviceOptions {
    var name: String
    var arch: GuestArch
    var ramMB: Int
    var cores: Int
    var storageGB: Int
    var screen: ScreenMode
}

enum InstallError: LocalizedError {
    case noDisksInBundle
    case notEnoughSpace
    var errorDescription: String? {
        switch self {
        case .noDisksInBundle: return "This zip has no Android disks inside (no .qcow2 or .img files)."
        case .notEnoughSpace: return "Your iPhone doesn't have enough free space for this device."
        }
    }
}

enum Installer {
    /// Builds a device folder with its disks and settings. Runs off the main thread.
    static func install(source: InstallSource, options: DeviceOptions, progress: Progress? = nil) throws -> AndroidDevice {
        let fm = FileManager.default
        var device = AndroidDevice(name: options.name, systemLabel: source.systemLabel, arch: options.arch,
                                   ramMB: options.ramMB, cores: options.cores, screen: options.screen, disks: [])
        let folder = DeviceStore.devicesRoot.appendingPathComponent(device.id.uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        do {
            switch source {
            case .catalog(_, let zip):
                try installBundle(zip: zip, into: folder, device: &device, progress: progress)
            case .imported(let image):
                device.imported = true
                switch image.kind {
                case .utmZip:
                    try installBundle(zip: image.url, into: folder, device: &device, progress: progress)
                case .qcow2, .rawDisk:
                    let name = "disk0." + (image.kind == .qcow2 ? "qcow2" : "img")
                    try fm.moveItem(at: image.url, to: folder.appendingPathComponent(name))
                    device.disks = [DeviceDisk(fileName: name, format: image.kind == .qcow2 ? "qcow2" : "raw")]
                case .iso:
                    try fm.moveItem(at: image.url, to: folder.appendingPathComponent("install.iso"))
                    try createSparseDisk(at: folder.appendingPathComponent("disk0.img"), gigabytes: options.storageGB)
                    device.disks = [
                        DeviceDisk(fileName: "disk0.img", format: "raw"),
                        DeviceDisk(fileName: "install.iso", kind: .cdrom, format: "raw"),
                    ]
                }
            }
            // A device without its own UEFI settings store gets a fresh one from the engine.
            if device.efiVarsFile == nil {
                let template = device.arch == .aarch64 ? "edk2-arm-vars.fd" : "edk2-i386-vars.fd"
                let source = QEMUEngine.dataDir.appendingPathComponent(template)
                if fm.fileExists(atPath: source.path) {
                    try fm.copyItem(at: source, to: folder.appendingPathComponent("efi_vars.fd"))
                    device.efiVarsFile = "efi_vars.fd"
                }
            }
            let data = try JSONEncoder().encode(device)
            try data.write(to: folder.appendingPathComponent("device.json"), options: .atomic)
            return device
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    /// A UTM bundle zip holds Something.utm/Data/*.qcow2 plus efi_vars.fd.
    private static func installBundle(zip: URL, into folder: URL, device: inout AndroidDevice, progress: Progress?) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("unzip-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.unzipItem(at: zip, to: staging, progress: progress)

        var diskFiles: [URL] = []
        var efiVars: URL?
        var configPlist: URL?
        if let walker = fm.enumerator(at: staging, includingPropertiesForKeys: nil) {
            for case let url as URL in walker {
                let name = url.lastPathComponent.lowercased()
                if name.hasPrefix("._") { continue }
                if name.hasSuffix(".qcow2") || name.hasSuffix(".img") { diskFiles.append(url) }
                if name == "efi_vars.fd" { efiVars = url }
                if name == "config.plist", url.deletingLastPathComponent().pathExtension.lowercased() == "utm" { configPlist = url }
            }
        }
        guard !diskFiles.isEmpty else { throw InstallError.noDisksInBundle }
        // vda before vdb, the order the bundle boots in.
        diskFiles.sort { $0.lastPathComponent < $1.lastPathComponent }
        for file in diskFiles {
            let name = file.lastPathComponent
            try fm.moveItem(at: file, to: folder.appendingPathComponent(name))
            let format = ImportedImage.looksLikeQcow2(folder.appendingPathComponent(name)) ? "qcow2" : "raw"
            device.disks.append(DeviceDisk(fileName: name, format: format))
        }
        if let efiVars {
            try fm.moveItem(at: efiVars, to: folder.appendingPathComponent("efi_vars.fd"))
            device.efiVarsFile = "efi_vars.fd"
        }
        if let configPlist, let arch = bundleArch(configPlist) {
            device.arch = arch
        }
    }

    private static func bundleArch(_ plist: URL) -> GuestArch? {
        guard let data = try? Data(contentsOf: plist),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let system = root["System"] as? [String: Any],
              let arch = system["Architecture"] as? String else { return nil }
        return GuestArch(rawValue: arch)
    }

    static func createSparseDisk(at url: URL, gigabytes: Int) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(gigabytes) * 1024 * 1024 * 1024)
    }
}
