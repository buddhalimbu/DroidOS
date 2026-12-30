import Foundation

/// One Android build people can download in the Library.
struct CatalogItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let badge: String
    let arch: GuestArch
    let recommendedRAMMB: Int
    let recommended: Bool
    /// GitHub repository whose latest release holds the file.
    let repository: String
    /// Every word must appear in the release file's name.
    let assetWords: [String]
    let projectPage: URL
}

enum Catalog {
    /// LineageOS builds for QEMU virtual machines by jqssun, made for UTM on iPhone and Mac.
    /// They boot on QEMU's "virt" machine with UEFI, which is what the DroidOS engine runs.
    static let items: [CatalogItem] = [
        CatalogItem(
            id: "lineage-arm64",
            title: "LineageOS for iPhone",
            subtitle: "Android, ARM64 · best for iPhone",
            badge: "ARM",
            arch: .aarch64,
            recommendedRAMMB: 2048,
            recommended: true,
            repository: "jqssun/android-lineage-qemu",
            assetWords: ["utm", "arm64"],
            projectPage: URL(string: "https://github.com/jqssun/android-lineage-qemu")!
        ),
        CatalogItem(
            id: "lineage-x86_64",
            title: "LineageOS x86_64",
            subtitle: "Android, x86_64 · much slower on iPhone",
            badge: "x86",
            arch: .x86_64,
            recommendedRAMMB: 2048,
            recommended: false,
            repository: "jqssun/android-lineage-qemu",
            assetWords: ["utm", "x86_64"],
            projectPage: URL(string: "https://github.com/jqssun/android-lineage-qemu")!
        ),
    ]
}

/// The file that the newest release offers for a catalog item.
struct ReleaseAsset: Hashable {
    let name: String
    let size: Int64
    let url: URL
    let releaseName: String
}

enum ReleaseLookup {
    struct Release: Decodable {
        let tag_name: String
        let name: String?
        let assets: [Asset]
    }
    struct Asset: Decodable {
        let name: String
        let size: Int64
        let browser_download_url: URL
    }

    enum LookupError: LocalizedError {
        case noMatchingFile
        case badResponse(Int)
        var errorDescription: String? {
            switch self {
            case .noMatchingFile: return "The newest release has no matching file."
            case .badResponse(let code): return "GitHub answered with error \(code). Try again later."
            }
        }
    }

    static func latestAsset(for item: CatalogItem) async throws -> ReleaseAsset {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(item.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DroidOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw LookupError.badResponse(http.statusCode)
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        let match = release.assets.first { asset in
            let lower = asset.name.lowercased()
            return lower.hasSuffix(".zip") && item.assetWords.allSatisfy { lower.contains($0) }
        }
        guard let asset = match else { throw LookupError.noMatchingFile }
        return ReleaseAsset(name: asset.name, size: asset.size, url: asset.browser_download_url,
                            releaseName: release.name ?? release.tag_name)
    }
}
