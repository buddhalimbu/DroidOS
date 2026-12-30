import Foundation

/// Ports QEMU listens on, on the iPhone itself only.
enum EnginePorts {
    static let vncDisplay = 0          // VNC display :0 is TCP port 5900
    static var vnc: UInt16 { UInt16(5900 + vncDisplay) }
    static let qmp: UInt16 = 4444
}

enum QEMUArguments {
    /// The command line for one device. The first item is the program name.
    static func build(device: AndroidDevice, folder: URL, dataDir: URL, mode: EngineMode) -> [String] {
        let res = device.screen.resolution
        var args: [String] = ["qemu-system-\(device.arch.rawValue)", "-L", dataDir.path, "-nodefaults"]

        switch device.arch {
        case .aarch64:
            args += ["-machine", "virt", "-cpu", "max"]
        case .x86_64:
            args += ["-machine", "q35", "-cpu", "max", "-vga", "none"]
        }

        // A smaller code cache keeps memory use down on iPhone. In fast mode, iOS needs the
        // JIT code mapped twice (one writable, one executable copy), which split-wx does.
        switch mode {
        // Slow mode lets QEMU pick its threading, because the interpreter may not support
        // one thread per core.
        case .slow: args += ["-accel", "tcg,tb-size=256"]
        case .fast: args += ["-accel", "tcg,thread=multi,tb-size=256,split-wx=on"]
        }
        args += ["-smp", "\(device.cores)", "-m", "\(device.ramMB)"]
        args += ["-name", device.name]

        // UEFI firmware, then the device's own variable store.
        let code = device.arch == .aarch64 ? "edk2-aarch64-code.fd" : "edk2-x86_64-code.fd"
        args += ["-drive", "if=pflash,unit=0,format=raw,readonly=on,file=\(dataDir.appendingPathComponent(code).path)"]
        if let vars = device.efiVarsFile {
            // UTM bundles, such as the LineageOS one, often keep this file as a small qcow2 image.
            let url = folder.appendingPathComponent(vars)
            let format = ImportedImage.looksLikeQcow2(url) ? "qcow2" : "raw"
            args += ["-drive", "if=pflash,unit=1,format=\(format),file=\(url.path)"]
        }

        var bootIndex = 0
        for (index, disk) in device.disks.enumerated() {
            let id = "drive\(index)"
            let path = folder.appendingPathComponent(disk.fileName).path
            switch disk.kind {
            case .disk:
                args += ["-drive", "file=\(path),if=none,id=\(id),format=\(disk.format),discard=unmap,detect-zeroes=unmap"]
                args += ["-device", "virtio-blk-pci,drive=\(id),bootindex=\(bootIndex)"]
            case .cdrom:
                args += ["-drive", "file=\(path),if=none,id=\(id),format=raw,media=cdrom,readonly=on"]
                if device.arch == .x86_64 {
                    args += ["-device", "ide-cd,drive=\(id),bootindex=\(bootIndex)"]
                } else {
                    args += ["-device", "virtio-scsi-pci,id=scsi0", "-device", "scsi-cd,bus=scsi0.0,drive=\(id),bootindex=\(bootIndex)"]
                }
            }
            bootIndex += 1
        }

        // Screen, touch and keys.
        args += ["-device", "virtio-gpu-pci,xres=\(res.width),yres=\(res.height)"]
        args += ["-device", "qemu-xhci,id=usb-bus", "-device", "usb-tablet,bus=usb-bus.0"]
        args += ["-device", "virtio-keyboard-pci"]

        // Internet through the iPhone's connection, and randomness for Android.
        args += ["-device", "virtio-net-pci,netdev=net0", "-netdev", "user,id=net0"]
        args += ["-device", "virtio-rng-pci"]

        // The app draws the screen through VNC and controls power through QMP, both on 127.0.0.1.
        args += ["-display", "none", "-vnc", "127.0.0.1:\(EnginePorts.vncDisplay)"]
        args += ["-qmp", "tcp:127.0.0.1:\(EnginePorts.qmp),server=on,wait=off"]
        args += ["-serial", "file:\(folder.appendingPathComponent("serial.log").path)"]
        args += ["-monitor", "none"]
        return args
    }
}
