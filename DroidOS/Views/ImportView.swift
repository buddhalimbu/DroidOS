import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @State private var picking = false
    @State private var copying = false
    @State private var image: ImportedImage?
    @State private var error: String?
    @State private var setupSource: InstallSource?

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.zip, .diskImage, .data]
        for ext in ["qcow2", "img", "iso", "raw"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Bring your own Android build, like a custom ROM or a test image.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.secondary)

                Button { picking = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.blue)
                            .frame(width: 52, height: 52)
                            .background(Theme.blue.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Choose from Files").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            Text("iCloud Drive, On My iPhone or USB · .zip .qcow2 .img .iso")
                                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(Theme.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.blue.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                }
                .buttonStyle(.plain)
                .disabled(copying)

                if copying {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Copying the file into DroidOS…").font(.system(size: 14)).foregroundStyle(Theme.secondary)
                    }
                }

                if let image {
                    ImportedCard(image: image)
                    if image.detectedArch == .x86_64 {
                        Text("x86_64 images work, but they run much slower than ARM64 on iPhone.")
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    Button("Continue") { setupSource = .imported(image) }
                        .buttonStyle(BigButtonStyle())
                        .padding(.top, 4)
                }

                if let error {
                    Text(error).font(.system(size: 13)).foregroundStyle(Theme.amber)
                }

                Text("Android images must be made for virtual machines (QEMU \"virt\" or a PC). Phone firmware, like a ROM for a Samsung or Pixel, won't start.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Import image")
        .fileImporter(isPresented: $picking, allowedContentTypes: allowedTypes) { result in
            switch result {
            case .success(let url): copy(url)
            case .failure(let err): error = err.localizedDescription
            }
        }
        .navigationDestination(item: $setupSource) { source in
            SetupView(source: source)
        }
    }

    private func copy(_ url: URL) {
        copying = true
        error = nil
        image = nil
        Task.detached {
            do {
                let imported = try ImportedImage.importFile(from: url)
                await MainActor.run { image = imported; copying = false }
            } catch {
                await MainActor.run { self.error = error.localizedDescription; copying = false }
            }
        }
    }
}

private struct ImportedCard: View {
    let image: ImportedImage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "doc")
                    .foregroundStyle(Theme.green)
                    .frame(width: 42, height: 42)
                    .background(Theme.greenDark, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(image.url.lastPathComponent).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text("Checked just now · \(image.size.byteText)").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
            }
            InfoRow(label: "Type", value: image.kindLabel)
            InfoRow(label: "Processor type", value: image.detectedArch.map { $0 == .aarch64 ? "ARM64, runs best" : "x86_64" } ?? "Choose in the next step",
                    highlight: image.detectedArch == .aarch64)
            if image.kind == .iso {
                InfoRow(label: "Setup", value: "Installs onto a new empty disk")
            }
        }
        .padding(14)
        .card()
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var highlight = false
    var body: some View {
        HStack {
            Text(label).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(highlight ? Theme.green : .white)
        }
        .font(.system(size: 14))
    }
}
