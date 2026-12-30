import SwiftUI

struct DevicesView: View {
    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var router: AppRouter
    @ObservedObject private var engine = QEMUEngine.shared
    @State private var deleting: AndroidDevice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Slow mode · JIT off", systemImage: "circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .labelStyle(SlowLabelStyle())
                    Spacer()
                }

                if store.devices.isEmpty {
                    EmptyDevices()
                } else {
                    if let first = store.devices.first {
                        FeaturedDevice(device: first, onStart: start, onDelete: { deleting = first })
                    }
                    let rest = Array(store.devices.dropFirst())
                    if !rest.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(rest.enumerated()), id: \.element.id) { index, device in
                                DeviceRow(device: device, onStart: start, onDelete: { deleting = device })
                                if index < rest.count - 1 {
                                    Divider().overlay(Theme.cardBorder).padding(.leading, 68)
                                }
                            }
                        }
                        .card()
                    }
                    Label("Run one device at a time. iOS may close Android if you leave the app for long.", systemImage: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("My Devices")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { router.tab = .library } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a device")
            }
        }
        .confirmationDialog("Delete this device?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { device in
            Button("Delete \(device.name)", role: .destructive) { store.delete(device) }
        } message: { device in
            Text("This removes \(device.name) and everything saved inside it. This can't be undone.")
        }
        .onAppear { store.reload() }
    }

    private func start(_ device: AndroidDevice) {
        router.running = device
    }
}

private struct SlowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.amber).frame(width: 7, height: 7)
            configuration.title
        }
        .foregroundStyle(Theme.amber)
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Theme.amberDark, in: Capsule())
    }
}

private struct EmptyDevices: View {
    @EnvironmentObject var router: AppRouter
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "iphone").font(.system(size: 40)).foregroundStyle(Theme.green)
            Text("No devices yet").font(.system(size: 20, weight: .bold))
            Text("Get Android from the Library, or import your own image.")
                .font(.system(size: 14)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            HStack {
                Button("Library") { router.tab = .library }.buttonStyle(PillButtonStyle(filled: true))
                Button("Import") { router.tab = .importImage }.buttonStyle(PillButtonStyle(color: Theme.blue))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .card(radius: 24)
    }
}

private struct FeaturedDevice: View {
    let device: AndroidDevice
    let onStart: (AndroidDevice) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.06, green: 0.09, blue: 0.12))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(white: 0.2), lineWidth: 2))
                .overlay(Image(systemName: "play.fill").foregroundStyle(Theme.green.opacity(0.8)))
                .frame(width: 72, height: 132)
            VStack(alignment: .leading, spacing: 4) {
                Label("Ready", systemImage: "circle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.green)
                    .labelStyle(.titleAndIcon)
                    .imageScale(.small)
                Text(device.name).font(.system(size: 19, weight: .bold))
                Text(device.systemLabel).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                Text(device.summary).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Button { onStart(device) } label: {
                        Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(filled: true))
                    Menu {
                        Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 40, height: 40)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("More options for \(device.name)")
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}

private struct DeviceRow: View {
    let device: AndroidDevice
    let onStart: (AndroidDevice) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VersionBadge(text: device.arch == .aarch64 ? "ARM" : "x86", color: device.imported ? Theme.green : Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.system(size: 16, weight: .semibold))
                Text(device.systemLabel + (device.imported ? " · imported" : ""))
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer()
            Button("Start") { onStart(device) }.buttonStyle(PillButtonStyle())
        }
        .padding(14)
        .contextMenu {
            Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
        }
    }
}
