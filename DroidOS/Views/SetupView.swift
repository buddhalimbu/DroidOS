import SwiftUI

struct SetupView: View {
    let source: InstallSource

    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    @State private var name = "My Android"
    @State private var arch: GuestArch = .aarch64
    @State private var ramMB = 2048
    @State private var cores = 2
    @State private var storageGB = 16
    @State private var screen: ScreenMode = .phone
    @State private var installing = false
    @State private var error: String?

    private let ramChoices = [2048, 3072, 4096]
    private let coreChoices = [2, 4, 6]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("You can change these later in device settings.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondary)

                VStack(spacing: 0) {
                    HStack {
                        Text("Name")
                        TextField("Name", text: $name)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Color(white: 0.8))
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 14)
                    Divider().overlay(Theme.cardBorder).padding(.leading, 14)
                    Picker("Screen", selection: $screen) {
                        ForEach(ScreenMode.allCases) { Text($0.label).tag($0) }
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 14)
                    if source.arch == nil {
                        Divider().overlay(Theme.cardBorder).padding(.leading, 14)
                        Picker("Processor type", selection: $arch) {
                            ForEach(GuestArch.allCases) { Text($0.label).tag($0) }
                        }
                        .frame(minHeight: 48)
                        .padding(.horizontal, 14)
                    }
                }
                .font(.system(size: 15))
                .card(radius: 18)

                Group {
                    SectionLabel("Memory (RAM)")
                    Picker("Memory", selection: $ramMB) {
                        ForEach(ramChoices, id: \.self) { Text("\($0 / 1024) GB").tag($0) }
                    }
                    .pickerStyle(.segmented)

                    SectionLabel("Processor cores")
                    Picker("Cores", selection: $cores) {
                        ForEach(coreChoices, id: \.self) { Text("\($0) cores").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                if source.needsBlankDisk {
                    HStack {
                        SectionLabel("Storage")
                        Spacer()
                        Text("\(storageGB) GB").font(.system(size: 13, weight: .semibold))
                    }
                    Slider(value: Binding(get: { Double(storageGB) }, set: { storageGB = Int($0) }), in: 8...64, step: 4)
                }
                if let free = DeviceStore.freeSpace {
                    Text("Free on this iPhone: \(free.byteText)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }

                EngineModeNote(mode: router.engineMode)

                if let error {
                    Text(error).font(.system(size: 13)).foregroundStyle(Theme.amber)
                }

                Button {
                    install()
                } label: {
                    if installing {
                        HStack(spacing: 10) { ProgressView().tint(.black); Text("Installing…") }
                    } else {
                        Text("Install")
                    }
                }
                .buttonStyle(BigButtonStyle())
                .disabled(installing || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Set up \(shortTitle)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            name = uniqueName(base: "My Android")
            if let detected = source.arch { arch = detected }
            if case .catalog(let item, _) = source { ramMB = item.recommendedRAMMB }
        }
    }

    /// "My Android", or "My Android 2" when that name is taken, so two devices are easy to tell apart.
    private func uniqueName(base: String) -> String {
        let taken = Set(store.devices.map(\.name))
        if !taken.contains(base) { return base }
        var number = 2
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    private var shortTitle: String {
        switch source {
        case .catalog: return "LineageOS"
        case .imported: return "your image"
        }
    }

    private func install() {
        installing = true
        error = nil
        let options = DeviceOptions(name: name.trimmingCharacters(in: .whitespaces), arch: arch, ramMB: ramMB,
                                    cores: cores, storageGB: storageGB, screen: screen)
        let source = self.source
        Task.detached {
            do {
                _ = try Installer.install(source: source, options: options)
                await MainActor.run {
                    // The disks were unpacked into the device, so the download isn't needed anymore.
                    if case .catalog(let item, _) = source { DownloadManager.shared.removeDownload(item) }
                    store.reload()
                    installing = false
                    router.tab = .devices
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    installing = false
                }
            }
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondary)
    }
}
