import Foundation

public struct AppError: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct VideoInfo: Equatable, Sendable {
    public let url: String
    public let title: String
    public let channel: String?
    public let duration: Double?
    public let thumbnail: URL?
    public let resolutions: [Int]

    private struct Raw: Decodable {
        struct Format: Decodable {
            let vcodec: String?
            let width: Double?
            let height: Double?
        }
        let _type: String?
        let live_status: String?
        let webpage_url: String?
        let title: String?
        let channel: String?
        let uploader: String?
        let duration: Double?
        let thumbnail: String?
        let formats: [Format]?
    }

    public init(json: Data) throws {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: json) else {
            throw AppError("Could not read the video details.")
        }
        if raw._type == "playlist" {
            throw AppError("Playlists and channels are not supported yet. Paste a single video link.")
        }
        if raw.live_status == "is_live" || raw.live_status == "is_upcoming" {
            throw AppError("Live and upcoming streams are not supported yet.")
        }
        guard let url = raw.webpage_url else { throw AppError("Could not read the video details.") }
        self.url = url
        title = raw.title ?? "Untitled"
        channel = raw.channel ?? raw.uploader
        duration = raw.duration
        thumbnail = raw.thumbnail.flatMap(URL.init(string:))
        // The short side, so a vertical 1080x1920 video counts as 1080p.
        let sizes = (raw.formats ?? [])
            .filter { ($0.vcodec ?? "none") != "none" }
            .map { Int(min($0.width ?? 0, $0.height ?? 0)) }
        resolutions = Set(sizes).filter { $0 >= 144 }.sorted(by: >)
    }
}

public enum OutputFormat: Hashable, Sendable {
    case mp4(Int)
    case mp3(Int)
    case m4a

    public var label: String {
        switch self {
        case .mp4(let height): "\(height)p"
        case .mp3(let kbps): "MP3 \(kbps)k"
        case .m4a: "M4A original"
        }
    }

    /// Keeps two qualities of one video from overwriting each other.
    var filenameSuffix: String {
        switch self {
        case .mp4(let height): " (\(height)p)"
        case .mp3(let kbps): " (\(kbps)k)"
        case .m4a: ""
        }
    }

    var arguments: [String] {
        switch self {
        case .mp4(let height):
            // At equal resolution prefer H.264 + AAC, which plays everywhere.
            return ["-f", "bv*+ba/b", "-S", "res:\(height),vcodec:h264,acodec:aac",
                    "--merge-output-format", "mp4", "--remux-video", "mp4"]
        case .mp3(let kbps):
            return ["-f", "ba/b", "-x", "--audio-format", "mp3", "--audio-quality", "\(kbps)K"] + Self.tags
        case .m4a:
            return ["-f", "ba[ext=m4a]/ba/b", "-x", "--audio-format", "m4a"] + Self.tags
        }
    }

    private static let tags = ["--embed-metadata", "--embed-thumbnail", "--convert-thumbnails", "jpg"]
}

public enum DownloadEvent: Equatable, Sendable {
    case progress(fraction: Double?, speed: Double?, isAudio: Bool)
    case processing
    case file(String)

    static let progressTemplate = "download:CLIP|%(progress.status)s|%(progress.downloaded_bytes)s|"
        + "%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(info.vcodec)s"
    static let processingTemplate = "postprocess:CLIPPP|"
    static let fileTemplate = "after_move:CLIPFILE|%(filepath)s"

    public init?(line: String) {
        if line.hasPrefix("CLIPFILE|") {
            self = .file(String(line.dropFirst("CLIPFILE|".count)))
        } else if line.hasPrefix("CLIPPP|") {
            self = .processing
        } else if line.hasPrefix("CLIP|") {
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 7 else { return nil }
            let total = Double(f[3]) ?? Double(f[4])
            let fraction = total.flatMap { t in t > 0 ? Double(f[2]).map { min($0 / t, 1) } : nil }
            self = .progress(fraction: fraction, speed: Double(f[5]), isAudio: f[6] == "none")
        } else {
            return nil
        }
    }
}

public enum VideoLink {
    static let hosts: Set = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"]

    public static func normalize(_ text: String) throws -> String {
        var link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.contains("://") { link = "https://" + link }
        guard let parts = URLComponents(string: link), ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.host?.lowercased(), hosts.contains(host)
        else { throw AppError("Please paste a valid YouTube link.") }
        return link
    }
}
