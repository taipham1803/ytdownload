import Foundation

/// Runs the yt-dlp, Python, ffmpeg and Node that ship in the app's Resources folder.
/// Development builds made without scripts/vendor.sh use the Homebrew tools instead.
public struct Downloader: Sendable {
    let library: URL
    let python: String
    let ffmpeg: String
    let node: String

    public init(resources: URL) throws {
        let library = resources.appending(path: "pylib")
        guard FileManager.default.fileExists(atPath: library.appending(path: "yt_dlp/__main__.py").path) else {
            throw AppError("The download component is missing. Rebuild the app.")
        }
        self.library = library
        let runtime = resources.appending(path: "runtime").path
        if FileManager.default.fileExists(atPath: runtime) {
            python = runtime + "/python/bin/python3"
            ffmpeg = runtime + "/ffmpeg"
            node = runtime + "/node"
        } else {
            python = try Self.find("python3")
            ffmpeg = try Self.find("ffmpeg")
            node = try Self.find("node")
        }
    }

    /// Apps opened from Finder do not get the shell's PATH, so look in the usual places.
    static func find(_ tool: String) throws -> String {
        for folder in ["/opt/homebrew/bin", "/usr/local/bin"] {
            let path = "\(folder)/\(tool)"
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        let package = tool == "python3" ? "python" : tool
        throw AppError("\(tool) was not found. Install it with: brew install \(package)")
    }

    public func info(for link: String) async throws -> VideoInfo {
        let url = try VideoLink.normalize(link)
        let output = OutputBuffer()
        try await run(["--no-playlist", "--flat-playlist", "-I", "1", "-J", "--", url]) { output.append($0) }
        return try VideoInfo(json: Data(output.text.utf8))
    }

    /// Returns the finished file. Partial files stay in a temporary folder that is always removed.
    public func download(
        _ url: String, as format: OutputFormat, to folder: URL,
        onEvent: @escaping @Sendable (DownloadEvent) -> Void
    ) async throws -> URL {
        let temp = FileManager.default.temporaryDirectory.appending(path: "ClipSave-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let file = OutputBuffer()
        try await run([
            "--no-playlist", "--progress", "--newline",
            "--progress-template", DownloadEvent.progressTemplate,
            "--progress-template", DownloadEvent.processingTemplate,
            "--print", DownloadEvent.fileTemplate,
            "-P", "home:\(folder.path)", "-P", "temp:\(temp.path)",
            "-o", "%(title).150B\(format.filenameSuffix).%(ext)s",
        ] + format.arguments + ["--", url]) { line in
            guard let event = DownloadEvent(line: line) else { return }
            if case .file(let path) = event { file.append(path) }
            onEvent(event)
        }
        guard let path = file.lines.last, FileManager.default.fileExists(atPath: path) else {
            throw AppError("Could not create the file.")
        }
        return URL(filePath: path)
    }

    private func run(_ arguments: [String], onLine: @escaping @Sendable (String) -> Void) async throws {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "ClipSave")
        let process = Process()
        process.executableURL = URL(filePath: python)
        process.arguments = [
            library.appending(path: "yt_dlp/__main__.py").path,
            "--ignore-config", "--no-warnings", "--ffmpeg-location", ffmpeg, "--js-runtimes", "node:\(node)",
            "--cache-dir", caches.appending(path: "yt-dlp").path,
        ] + arguments
        process.environment = [
            "HOME": NSHomeDirectory(),
            "PATH": "/usr/bin:/bin",
            "TMPDIR": NSTemporaryDirectory(),
            "PYTHONUTF8": "1",
            "PYTHONNOUSERSITE": "1",
            // Keeps compiled files out of the signed app bundle.
            "PYTHONPYCACHEPREFIX": caches.appending(path: "python").path,
        ]
        let out = Pipe(), err = Pipe(), errors = OutputBuffer()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err

        try Task.checkCancellation()
        try process.run()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let group = DispatchGroup()
                for (pipe, handler) in [(out, onLine), (err, { errors.append($0) })] {
                    DispatchQueue.global().async(group: group) { Self.readLines(pipe.fileHandleForReading, handler) }
                }
                group.notify(queue: .global()) {
                    process.waitUntilExit()
                    done.resume()
                }
            }
        } onCancel: {
            process.terminate()
        }
        try Task.checkCancellation()
        if process.terminationStatus != 0 {
            let message = errors.lines.last { $0.hasPrefix("ERROR:") } ?? errors.lines.last ?? "Something went wrong."
            throw AppError(String(message.replacingOccurrences(of: "ERROR: ", with: "").prefix(400)))
        }
    }

    private static func readLines(_ handle: FileHandle, _ onLine: (String) -> Void) {
        var buffer = Data()
        while case let chunk = handle.availableData, !chunk.isEmpty {
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 10) {
                onLine(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
                buffer = Data(buffer[(end + 1)...])
            }
        }
        if !buffer.isEmpty { onLine(String(decoding: buffer, as: UTF8.self)) }
    }
}

final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    func append(_ line: String) { lock.withLock { stored.append(line) } }
    var lines: [String] { lock.withLock { stored } }
    var text: String { lines.joined(separator: "\n") }
}
