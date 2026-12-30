import SwiftUI
import UIKit

struct RunningView: View {
    let device: AndroidDevice

    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var router: AppRouter
    @ObservedObject private var engine = QEMUEngine.shared
    @StateObject private var client = VNCClient()
    @State private var startError: String?
    @State private var memoryWarning: String?
    @State private var keyboard = false
    @State private var landscape = false
    @State private var showStopOptions = false
    @State private var showSettings = false
    @State private var startedAt = Date()

    var body: some View {
        VStack(spacing: 12) {
            header
            screen
            if startError == nil { toolbar }
            Text(runningMode == .fast ? "Running in fast mode with JIT." : "Running in slow mode. Turn on JIT to make apps open and scroll faster.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color.black.ignoresSafeArea())
        .background(KeyboardCatcher(active: $keyboard, client: client).frame(width: 1, height: 1).opacity(0.01))
        .onAppear { start(force: false) }
        .onDisappear { client.disconnect() }
        .confirmationDialog("Stop \(device.name)?", isPresented: $showStopOptions, titleVisibility: .visible) {
            Button("Press power button") { QMPClient.send(.powerButton) }
            Button("Turn off now", role: .destructive) {
                QMPClient.send(.quit)
                close()
            }
            Button("Hide, keep running") { close() }
        } message: {
            Text("Turning off now is like pulling the plug. Android may lose unsaved work.")
        }
        .sheet(isPresented: $showSettings) {
            RunningSettings(device: device, folder: store.folder(for: device))
                .presentationDetents([.medium])
        }
    }

    private var header: some View {
        HStack {
            Button("Done") {
                if isRunning { showStopOptions = true } else { close() }
            }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.blue)
                .frame(minWidth: 44, minHeight: 44)
            Spacer()
            VStack(spacing: 0) {
                Text(device.name).font(.system(size: 15, weight: .bold))
                Text(device.systemLabel).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            EngineModePill(mode: runningMode, short: true)
        }
    }

    @ViewBuilder private var screen: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(red: 0.07, green: 0.09, blue: 0.13))
            if let memoryWarning {
                VStack(spacing: 12) {
                    Image(systemName: "memorychip").font(.system(size: 34)).foregroundStyle(Theme.amber)
                    Text(memoryWarning).font(.system(size: 15)).multilineTextAlignment(.center)
                    HStack {
                        Button("Close") { close() }.buttonStyle(PillButtonStyle(color: Theme.blue))
                        Button("Start anyway") {
                            self.memoryWarning = nil
                            start(force: true)
                        }
                        .buttonStyle(PillButtonStyle(color: Theme.amber))
                    }
                }
                .padding(24)
            } else if let startError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 34)).foregroundStyle(Theme.amber)
                    Text(startError).font(.system(size: 15)).multilineTextAlignment(.center)
                    Button("Close") { close() }.buttonStyle(PillButtonStyle(color: Theme.blue))
                }
                .padding(24)
            } else if client.frame != nil {
                FramebufferView(client: client, image: client.frame, size: client.size)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            } else {
                BootingView(startedAt: startedAt, engineStatus: engine.status, clientState: client.state)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            ToolButton(title: "Back", symbol: "chevron.left") { client.tap(KeyMap.escape) }
            ToolButton(title: "Home", symbol: "circle") { client.tap(KeyMap.homePage) }
            ToolButton(title: "Recents", symbol: "square") { client.recents() }
            ToolButton(title: "Keyboard", symbol: "keyboard") { keyboard.toggle() }
            ToolButton(title: "Rotate", symbol: "rotate.right") { rotate() }
            ToolButton(title: "Settings", symbol: "slider.horizontal.3") { showSettings = true }
        }
        .padding(.horizontal, 6)
        .frame(height: 70)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    /// The mode the engine started in, or the mode it would start in now.
    private var runningMode: EngineMode { isRunning ? engine.mode : router.engineMode }

    private var isRunning: Bool {
        if case .running(let id) = engine.status { return id == device.id }
        return false
    }

    private func start(force: Bool) {
        if isRunning {
            client.connect(port: EnginePorts.vnc)
            return
        }
        router.refreshEngineMode()
        // iOS closes apps that use more memory than it allows, so check before starting.
        let available = Int64(droidos_available_memory())
        let needed = Int64(device.ramMB + 500) * 1_048_576
        if !force, available > 0, available < needed {
            memoryWarning = "iOS lets DroidOS use about \(available.byteText) right now, and \(device.name) needs about \(needed.byteText). iOS may close DroidOS. Lower its memory in Edit settings on My Devices, then start again."
            return
        }
        do {
            try engine.start(device: device, folder: store.folder(for: device))
            store.markStarted(device)
            startedAt = Date()
            client.connect(port: EnginePorts.vnc)
        } catch {
            startError = error.localizedDescription
        }
    }

    private func close() {
        client.disconnect()
        router.running = nil
    }

    private func rotate() {
        landscape.toggle()
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

private struct ToolButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .foregroundStyle(Color(red: 0.9, green: 0.93, blue: 0.96))
        }
        .accessibilityLabel(title)
    }
}

private struct BootingView: View {
    let startedAt: Date
    let engineStatus: QEMUEngine.Status
    let clientState: VNCClient.State

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(Theme.green)
                Text(message).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
                Text("Started \(elapsed(context.date)) ago. In slow mode the first start can take 10 minutes or more.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
    }

    private var message: String {
        switch engineStatus {
        case .failed(let reason): return reason
        case .stopped: return "Android turned off."
        default:
            if case .disconnected(let reason) = clientState { return reason }
            return "Starting Android…"
        }
    }

    private func elapsed(_ now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(startedAt))
        return seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s"
    }
}

private struct RunningSettings: View {
    let device: AndroidDevice
    let folder: URL
    @State private var log = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Device") {
                    InfoRow(label: "Android", value: device.systemLabel)
                    InfoRow(label: "Memory", value: "\(device.ramMB / 1024) GB")
                    InfoRow(label: "Cores", value: "\(device.cores)")
                    InfoRow(label: "Screen", value: device.screen.label)
                }
                Section {
                    Button("Restart Android") { QMPClient.send(.reset) }
                    Button("Press power button") { QMPClient.send(.powerButton) }
                }
                Section("Engine log") {
                    Text(log.isEmpty ? "No messages yet." : log)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                let text = (try? String(contentsOf: QEMUEngine.logURL(for: folder), encoding: .utf8)) ?? ""
                log = String(text.suffix(4000))
            }
        }
    }
}
