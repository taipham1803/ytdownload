import Foundation
import Testing
@testable import ClipSaveCore

@Test func acceptsOnlyYouTubeLinks() throws {
    #expect(try VideoLink.normalize(" youtu.be/abc ") == "https://youtu.be/abc")
    for bad in ["", "hello", "https://example.com/x", "https://youtube.com.evil.com/a", "file:///etc/passwd"] {
        #expect(throws: AppError.self) { try VideoLink.normalize(bad) }
    }
}

@Test func readsVideoDetails() throws {
    let json = #"{"webpage_url":"u","title":"T","duration":61,"formats":[{"vcodec":"none"},{"vcodec":"avc1","width":1080,"height":1920},{"vcodec":"vp9","width":1080,"height":1920},{"vcodec":"avc1","width":256,"height":144},{"vcodec":"avc1","width":null,"height":null}]}"#
    #expect(try VideoInfo(json: Data(json.utf8)).resolutions == [1080, 144])
}

@Test func rejectsPlaylistsAndLive() {
    for json in [#"{"_type":"playlist"}"#, #"{"webpage_url":"u","live_status":"is_live"}"#] {
        #expect(throws: AppError.self) { try VideoInfo(json: Data(json.utf8)) }
    }
}

@Test func parsesProgressLines() {
    #expect(DownloadEvent(line: "CLIP|downloading|50|200|NA|10.5|avc1") == .progress(fraction: 0.25, speed: 10.5, isAudio: false))
    #expect(DownloadEvent(line: "CLIP|downloading|50|NA|100|NA|none") == .progress(fraction: 0.5, speed: nil, isAudio: true))
    #expect(DownloadEvent(line: "CLIP|downloading|50|NA|NA|NA|none") == .progress(fraction: nil, speed: nil, isAudio: true))
    #expect(DownloadEvent(line: "CLIPFILE|/a/b|c.mp4") == .file("/a/b|c.mp4"))
    #expect(DownloadEvent(line: "[download] something") == nil)
}
