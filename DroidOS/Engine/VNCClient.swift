import Foundation
import Network
import CoreGraphics

/// A small VNC (RFB 3.8) client for QEMU's built-in VNC server on 127.0.0.1.
/// It handles raw, CopyRect and desktop-size updates, absolute pointer events
/// and QEMU's extended key events, which carry real key codes.
final class VNCClient: ObservableObject {
    enum State: Equatable {
        case connecting
        case connected
        case disconnected(String)
    }

    @MainActor @Published private(set) var state: State = .connecting
    @MainActor @Published private(set) var frame: CGImage?
    @MainActor @Published private(set) var size: CGSize = .zero

    private let queue = DispatchQueue(label: "app.droidos.vnc")
    private var connection: NWConnection?
    private var buffer = Data()
    private var readIndex = 0
    private var width = 0
    private var height = 0
    private var pixels: UnsafeMutablePointer<UInt8>?
    private var extendedKeys = false
    private var stopped = false
    private var lastFrameSent = Date.distantPast
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    deinit {
        pixels?.deallocate()
    }

    /// Connects, retrying while QEMU starts its VNC server.
    func connect(port: UInt16, attempts: Int = 600) {
        stopped = false
        Task.detached { [weak self] in
            var tries = 0
            while let self, !self.stopped, tries < attempts {
                tries += 1
                do {
                    try await self.session(port: port)
                    return
                } catch {
                    if tries >= attempts {
                        await MainActor.run { self.state = .disconnected(error.localizedDescription) }
                        return
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
    }

    func disconnect() {
        stopped = true
        connection?.cancel()
        connection = nil
    }

    // MARK: Session

    private func session(port: UInt16) async throws {
        let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        connection = conn
        buffer = Data()
        readIndex = 0
        try await open(conn)
        try await handshake()
        await MainActor.run { self.state = .connected }
        requestUpdate(incremental: false)
        try await messageLoop()
    }

    private func open(_ conn: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            conn.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    cont.resume()
                case .failed(let error), .waiting(let error):
                    resumed = true
                    conn.cancel()
                    cont.resume(throwing: error)
                case .cancelled:
                    resumed = true
                    cont.resume(throwing: VNCError.closed)
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
    }

    enum VNCError: LocalizedError {
        case closed
        case protocolError(String)
        var errorDescription: String? {
            switch self {
            case .closed: return "The Android screen connection closed."
            case .protocolError(let text): return "Screen connection error: \(text)"
            }
        }
    }

    private func handshake() async throws {
        let version = try await read(12)
        guard String(data: version, encoding: .ascii)?.hasPrefix("RFB ") == true else {
            throw VNCError.protocolError("not a VNC server")
        }
        send(Data("RFB 003.008\n".utf8))
        let count = Int(try await readU8())
        if count == 0 {
            let reasonLength = Int(try await readU32())
            let reason = String(data: try await read(reasonLength), encoding: .utf8) ?? "refused"
            throw VNCError.protocolError(reason)
        }
        let types = try await read(count)
        guard types.contains(1) else { throw VNCError.protocolError("server needs a password") }
        send(Data([1])) // no authentication: QEMU only listens on 127.0.0.1
        let result = try await readU32()
        guard result == 0 else { throw VNCError.protocolError("security handshake failed") }
        send(Data([1])) // shared session

        let w = Int(try await readU16())
        let h = Int(try await readU16())
        _ = try await read(16) // server pixel format, replaced below
        let nameLength = Int(try await readU32())
        _ = try await read(nameLength)
        resize(width: w, height: h)

        // 32-bit little-endian BGRX, which CoreGraphics draws directly.
        var format = Data([0, 0, 0, 0])
        format += Data([32, 24, 0, 1])
        format += be16(255) + be16(255) + be16(255)
        format += Data([16, 8, 0, 0, 0, 0])
        send(format)

        // Raw, CopyRect, DesktopSize, QEMU extended key event.
        let encodings: [Int32] = [1, 0, -223, -258]
        var message = Data([2, 0]) + be16(UInt16(encodings.count))
        for encoding in encodings { message += be32(UInt32(bitPattern: encoding)) }
        send(message)
    }

    private func messageLoop() async throws {
        while !stopped {
            let type = try await readU8()
            switch type {
            case 0:
                try await framebufferUpdate()
            case 1:
                _ = try await read(1)
                _ = try await readU16()
                let count = Int(try await readU16())
                _ = try await read(count * 6)
            case 2:
                break // bell
            case 3:
                _ = try await read(3)
                let length = Int(try await readU32())
                _ = try await read(length)
            default:
                throw VNCError.protocolError("unknown message \(type)")
            }
        }
    }

    private func framebufferUpdate() async throws {
        _ = try await read(1)
        let rects = Int(try await readU16())
        for _ in 0..<rects {
            let x = Int(try await readU16())
            let y = Int(try await readU16())
            let w = Int(try await readU16())
            let h = Int(try await readU16())
            let encoding = Int32(bitPattern: try await readU32())
            switch encoding {
            case 0:
                let data = try await read(w * h * 4)
                blit(data, x: x, y: y, w: w, h: h)
            case 1:
                let sx = Int(try await readU16())
                let sy = Int(try await readU16())
                copyRect(fromX: sx, fromY: sy, toX: x, toY: y, w: w, h: h)
            case -223:
                resize(width: w, height: h)
            case -258:
                extendedKeys = true
            default:
                throw VNCError.protocolError("unsupported encoding \(encoding)")
            }
        }
        publishFrame()
        // About 25 screen updates a second, so the screen doesn't take CPU time from Android.
        try await Task.sleep(nanoseconds: 40_000_000)
        requestUpdate(incremental: true)
    }

    // MARK: Framebuffer

    private func resize(width: Int, height: Int) {
        pixels?.deallocate()
        self.width = width
        self.height = height
        let count = max(width * height * 4, 4)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        buffer.initialize(repeating: 0, count: count)
        pixels = buffer
        let newSize = CGSize(width: width, height: height)
        Task { @MainActor in self.size = newSize }
    }

    private func blit(_ data: Data, x: Int, y: Int, w: Int, h: Int) {
        guard let pixels, x + w <= width, y + h <= height else { return }
        data.withUnsafeBytes { raw in
            guard let src = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for row in 0..<h {
                let dst = pixels + ((y + row) * width + x) * 4
                memcpy(dst, src + row * w * 4, w * 4)
            }
        }
    }

    private func copyRect(fromX: Int, fromY: Int, toX: Int, toY: Int, w: Int, h: Int) {
        guard let pixels, w > 0, h > 0 else { return }
        let rowBytes = w * 4
        let temp = UnsafeMutablePointer<UInt8>.allocate(capacity: rowBytes * h)
        defer { temp.deallocate() }
        for row in 0..<h { memcpy(temp + row * rowBytes, pixels + ((fromY + row) * width + fromX) * 4, rowBytes) }
        for row in 0..<h { memcpy(pixels + ((toY + row) * width + toX) * 4, temp + row * rowBytes, rowBytes) }
    }

    private func publishFrame() {
        guard let pixels, width > 0, height > 0 else { return }
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        guard let context = CGContext(data: pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo.rawValue),
              let image = context.makeImage() else { return }
        Task { @MainActor in self.frame = image }
    }

    private func requestUpdate(incremental: Bool) {
        var message = Data([3, incremental ? 1 : 0])
        message += be16(0) + be16(0) + be16(UInt16(clamping: width)) + be16(UInt16(clamping: height))
        send(message)
    }

    // MARK: Input

    /// Absolute pointer. buttons: bit 0 = touch, bits 3/4 = wheel up/down.
    func pointer(x: Int, y: Int, buttons: UInt8) {
        queue.async {
            let px = UInt16(clamping: max(0, min(x, self.width - 1)))
            let py = UInt16(clamping: max(0, min(y, self.height - 1)))
            self.send(Data([5, buttons]) + self.be16(px) + self.be16(py))
        }
    }

    /// Sends one key press or release. keycode is a PC (XT) scan code, with 0x80 added for E0 keys.
    func key(keysym: UInt32, keycode: UInt32, down: Bool) {
        queue.async {
            if self.extendedKeys, keycode != 0 {
                var message = Data([255, 0]) + self.be16(down ? 1 : 0)
                message += self.be32(keysym) + self.be32(keycode)
                self.send(message)
            } else {
                self.send(Data([4, down ? 1 : 0, 0, 0]) + self.be32(keysym))
            }
        }
    }

    // MARK: Reading and writing

    private func send(_ data: Data) {
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    private func fill() async throws {
        guard let conn = connection else { throw VNCError.closed }
        let chunk: Data = try await withCheckedThrowingContinuation { cont in
            conn.receive(minimumIncompleteLength: 1, maximumLength: 4 << 20) { data, _, complete, error in
                if let error { cont.resume(throwing: error); return }
                if let data, !data.isEmpty { cont.resume(returning: data); return }
                if complete { cont.resume(throwing: VNCError.closed); return }
                cont.resume(returning: Data())
            }
        }
        if readIndex > 0 && readIndex > buffer.count / 2 {
            buffer = buffer.subdata(in: (buffer.startIndex + readIndex)..<buffer.endIndex)
            readIndex = 0
        }
        buffer.append(chunk)
    }

    private func read(_ count: Int) async throws -> Data {
        if count == 0 { return Data() }
        while buffer.count - readIndex < count { try await fill() }
        let start = buffer.startIndex + readIndex
        let out = buffer.subdata(in: start..<(start + count))
        readIndex += count
        return out
    }

    private func readU8() async throws -> UInt8 { try await read(1).first ?? 0 }
    private func readU16() async throws -> UInt16 {
        let d = try await read(2)
        return UInt16(d[d.startIndex]) << 8 | UInt16(d[d.startIndex + 1])
    }
    private func readU32() async throws -> UInt32 {
        let d = try await read(4)
        return d.reduce(0) { $0 << 8 | UInt32($1) }
    }

    private func be16(_ value: UInt16) -> Data { Data([UInt8(value >> 8), UInt8(value & 0xff)]) }
    private func be32(_ value: UInt32) -> Data {
        Data([UInt8(value >> 24), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff)])
    }
}
