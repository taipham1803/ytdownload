import AppKit
import ClipSaveCore
import Observation

@MainActor @Observable
final class DownloadItem: Identifiable {
    enum State: Equatable {
        case waiting, processing, cancelled
        case downloading(fraction: Double?, speed: Double?, isAudio: Bool)
        case done(URL, size: Int64)
        case failed(String)
    }

    let id = UUID()
    let video: VideoInfo
    let format: OutputFormat
    var state = State.waiting
    @ObservationIgnored var task: Task<Void, Never>?

    init(video: VideoInfo, format: OutputFormat) {
        self.video = video
        self.format = format
    }

    var isActive: Bool {
        switch state {
        case .waiting, .downloading, .processing: true
        default: false
        }
    }
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    var link = ""
    private(set) var video: VideoInfo?
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var items: [DownloadItem] = []
    let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private let maxRunning = 2

    var hasActiveDownloads: Bool { items.contains(where: \.isActive) }
    var hasFinishedDownloads: Bool { items.contains { !$0.isActive } }

    private func downloader() throws -> Downloader {
        guard let resources = Bundle.main.resourceURL else { throw AppError("The app is damaged.") }
        return try Downloader(resources: resources)
    }

    func loadVideo() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        video = nil
        do { video = try await downloader().info(for: link) } catch { self.error = error.localizedDescription }
        isLoading = false
    }

    func download(_ video: VideoInfo, as format: OutputFormat) {
        // A second copy of a running download would write to the same file.
        guard !items.contains(where: { $0.isActive && $0.video.url == video.url && $0.format == format }) else { return }
        items.insert(DownloadItem(video: video, format: format), at: 0)
        startNext()
    }

    func cancel(_ item: DownloadItem) {
        item.state = .cancelled
        item.task?.cancel()
        startNext()
    }

    func cancelAll() { items.filter(\.isActive).forEach { $0.state = .cancelled; $0.task?.cancel() } }

    func clearFinished() { items.removeAll { !$0.isActive } }

    private func startNext() {
        let running = items.filter { $0.isActive && $0.task != nil }.count
        for item in items.reversed().filter({ $0.state == .waiting && $0.task == nil }).prefix(max(0, maxRunning - running)) {
            item.task = Task { await run(item) }
        }
    }

    private func run(_ item: DownloadItem) async {
        do {
            let file = try await downloader().download(item.video.url, as: item.format, to: folder) { event in
                Task { @MainActor in
                    guard item.isActive else { return }
                    switch event {
                    case .progress(let fraction, let speed, let isAudio):
                        item.state = .downloading(fraction: fraction, speed: speed, isAudio: isAudio)
                    case .processing: item.state = .processing
                    case .file: break
                    }
                }
            }
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            item.state = .done(file, size: Int64(size))
            NSApp.requestUserAttention(.informationalRequest)
        } catch {
            if item.state != .cancelled { item.state = .failed(error.localizedDescription) }
        }
        startNext()
    }
}
