import Foundation

/// Downloads catalog items into Documents/Downloads, with progress.
@MainActor
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    enum State: Equatable {
        case idle
        case checking
        case downloading(progress: Double, total: Int64)
        case downloaded(URL)
        case failed(String)
    }

    @Published private(set) var states: [String: State] = [:]
    @Published private(set) var assets: [String: ReleaseAsset] = [:]

    private var session: URLSession!
    private var tasks: [Int: String] = [:] // task id -> item id
    private var fileNames: [String: String] = [:] // item id -> file name

    override private init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 60 * 60 * 6
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        scanExisting()
    }

    func state(for item: CatalogItem) -> State { states[item.id] ?? .idle }

    /// Marks items as downloaded when their file is already in Documents/Downloads.
    func scanExisting() {
        let files = (try? FileManager.default.contentsOfDirectory(at: DeviceStore.downloadsRoot, includingPropertiesForKeys: nil)) ?? []
        for item in Catalog.items {
            if let file = files.first(where: { url in
                let lower = url.lastPathComponent.lowercased()
                return lower.hasSuffix(".zip") && item.assetWords.allSatisfy { lower.contains($0) }
            }) {
                states[item.id] = .downloaded(file)
            }
        }
    }

    func start(_ item: CatalogItem) {
        states[item.id] = .checking
        Task {
            do {
                let asset = try await ReleaseLookup.latestAsset(for: item)
                assets[item.id] = asset
                fileNames[item.id] = asset.name
                let task = session.downloadTask(with: asset.url)
                tasks[task.taskIdentifier] = item.id
                states[item.id] = .downloading(progress: 0, total: asset.size)
                task.resume()
            } catch {
                states[item.id] = .failed(error.localizedDescription)
            }
        }
    }

    func cancel(_ item: CatalogItem) {
        session.getAllTasks { tasks in
            Task { @MainActor in
                for task in tasks where self.tasks[task.taskIdentifier] == item.id { task.cancel() }
                self.states[item.id] = .idle
            }
        }
    }

    func removeDownload(_ item: CatalogItem) {
        if case .downloaded(let url) = state(for: item) {
            try? FileManager.default.removeItem(at: url)
        }
        states[item.id] = .idle
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        MainActor.assumeIsolated {
            guard let item = tasks[id] else { return }
            let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (assets[item]?.size ?? 0)
            let progress = total > 0 ? Double(totalBytesWritten) / Double(total) : 0
            states[item] = .downloading(progress: progress, total: total)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temporary file is removed when this method returns, so move it now.
        let id = downloadTask.taskIdentifier
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try? FileManager.default.moveItem(at: location, to: staging)
        MainActor.assumeIsolated {
            guard let item = tasks[id] else { return }
            let name = fileNames[item] ?? "\(item).zip"
            let destination = DeviceStore.downloadsRoot.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: staging, to: destination)
                states[item] = .downloaded(destination)
            } catch {
                states[item] = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier
        MainActor.assumeIsolated {
            guard let item = tasks.removeValue(forKey: id) else { return }
            if let error = error as NSError?, error.code != NSURLErrorCancelled {
                states[item] = .failed(error.localizedDescription)
            }
        }
    }
}
