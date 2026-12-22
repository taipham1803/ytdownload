import Foundation
import Testing
@testable import ClipSaveCore

/// Real downloads. Run with CLIPSAVE_RESOURCES=<app>/Contents/Resources swift test --filter downloadsFile
private let resources = ProcessInfo.processInfo.environment["CLIPSAVE_RESOURCES"]

@Test(.enabled(if: resources != nil), arguments: [OutputFormat.mp4(144), .mp3(128), .m4a])
func downloadsFile(format: OutputFormat) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ClipSaveTest-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = try await Downloader(resources: URL(filePath: resources!))
        .download("https://www.youtube.com/watch?v=aqz-KE-bpKQ", as: format, to: folder) { _ in }

    let probe = Process(), pipe = Pipe()
    probe.executableURL = URL(filePath: try Downloader.find("ffprobe"))
    probe.arguments = ["-v", "error", "-show_entries", "stream=codec_name:format=duration", "-of", "compact", file.path]
    probe.standardOutput = pipe
    try probe.run()
    let report = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    print(file.lastPathComponent, report)
    #expect(report.contains(format == .mp3(128) ? "codec_name=mp3" : "codec_name=aac"))
    #expect(report.contains(format == .mp4(144) ? "codec_name=h264" : "codec_name=mjpeg"), "picture or cover art")
    #expect(report.contains("duration=634"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
}
