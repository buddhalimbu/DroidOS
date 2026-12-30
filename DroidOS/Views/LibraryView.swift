import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var downloads: DownloadManager
    @State private var search = ""
    @State private var setupSource: InstallSource?

    private var items: [CatalogItem] {
        guard !search.isEmpty else { return Catalog.items }
        return Catalog.items.filter { "\($0.title) \($0.subtitle)".localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let featured = Catalog.items.first(where: \.recommended), search.isEmpty {
                    FeaturedCard(item: featured, onInstall: install)
                }

                Text("All versions")
                    .font(.system(size: 20, weight: .bold))

                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        CatalogRow(item: item, onInstall: install)
                        if index < items.count - 1 {
                            Divider().overlay(Theme.cardBorder).padding(.leading, 68)
                        }
                    }
                }
                .card()

                Text("These Android builds come from the LineageOS for QEMU project on GitHub. DroidOS downloads the newest release. For other Android versions, use Import with your own image.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Library")
        .searchable(text: $search, prompt: "Search Android versions")
        .navigationDestination(item: $setupSource) { source in
            SetupView(source: source)
        }
        .onAppear { downloads.scanExisting() }
    }

    private func install(_ item: CatalogItem, _ zip: URL) {
        setupSource = .catalog(item, zip: zip)
    }
}

private struct FeaturedCard: View {
    @EnvironmentObject var downloads: DownloadManager
    let item: CatalogItem
    let onInstall: (CatalogItem, URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Best for iPhone", systemImage: "bolt.fill")
                .font(.system(size: 12, weight: .bold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.green)
            Text(item.title).font(.system(size: 22, weight: .bold))
            Text("ARM64 builds run best on iPhone. Lighter Android setups start faster and feel smoother.")
                .font(.system(size: 14))
                .foregroundStyle(Color(red: 0.72, green: 0.76, blue: 0.74))
            HStack {
                Text("ARM64 · \(item.recommendedRAMMB / 1024) GB RAM suggested")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                DownloadButton(item: item, filled: true, onInstall: onInstall)
            }
            .padding(.top, 6)
            DownloadProgress(item: item)
        }
        .padding(16)
        .background(Theme.greenDark, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.green.opacity(0.35), lineWidth: 1))
    }
}

private struct CatalogRow: View {
    let item: CatalogItem
    let onInstall: (CatalogItem, URL) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VersionBadge(text: item.badge, color: item.arch == .aarch64 ? Theme.green : Theme.amber)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.system(size: 16, weight: .semibold))
                Text(item.subtitle).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                DownloadProgress(item: item)
            }
            Spacer(minLength: 8)
            DownloadButton(item: item, filled: false, onInstall: onInstall)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contextMenu {
            Link(destination: item.projectPage) { Label("Open project page", systemImage: "safari") }
        }
    }
}

private struct DownloadButton: View {
    @EnvironmentObject var downloads: DownloadManager
    let item: CatalogItem
    let filled: Bool
    let onInstall: (CatalogItem, URL) -> Void

    var body: some View {
        switch downloads.state(for: item) {
        case .idle, .failed:
            Button("Get") { downloads.start(item) }
                .buttonStyle(PillButtonStyle(filled: filled))
        case .checking:
            ProgressView().frame(width: 44)
        case .downloading:
            Button {
                downloads.cancel(item)
            } label: {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(PillButtonStyle(color: .white))
            .accessibilityLabel("Stop download")
        case .downloaded(let url):
            Button("Install") { onInstall(item, url) }
                .buttonStyle(PillButtonStyle(color: Theme.blue, filled: false))
                .contextMenu {
                    Button(role: .destructive) { downloads.removeDownload(item) } label: {
                        Label("Delete download", systemImage: "trash")
                    }
                }
        }
    }
}

private struct DownloadProgress: View {
    @EnvironmentObject var downloads: DownloadManager
    let item: CatalogItem

    var body: some View {
        switch downloads.state(for: item) {
        case .downloading(let progress, let total):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: progress).tint(Theme.green)
                Text("Downloading · \(Int(progress * 100))% of \(total.byteText). Keep DroidOS open.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        case .downloaded:
            Text("Downloaded · ready to install").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        case .failed(let message):
            Text(message).font(.system(size: 12)).foregroundStyle(Theme.amber)
        default:
            EmptyView()
        }
    }
}
