import SwiftUI

@main
struct ClipSaveApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("ClipSave", id: "main") {
            ContentView(model: .shared)
                .frame(minWidth: 560, minHeight: 480)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 720, height: 720)
        .windowStyle(.hiddenTitleBar)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        #if DEBUG
        DebugRun.startIfRequested()
        #endif
    }

    // Downloads keep running when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.hasActiveDownloads else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Downloads are still running"
        alert.informativeText = "Quitting now cancels them."
        alert.addButton(withTitle: "Keep Downloading")
        alert.addButton(withTitle: "Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        AppModel.shared.cancelAll()
        return .terminateNow
    }
}

#if DEBUG
/// Drives the real app for checks: CLIPSAVE_URL loads a link, CLIPSAVE_SHOTS is where window images go.
@MainActor
enum DebugRun {
    static func startIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["CLIPSAVE_URL"], let shots = env["CLIPSAVE_SHOTS"] else { return }
        let model = AppModel.shared
        Task {
            try? await Task.sleep(for: .seconds(1))
            snapshot(shots + "/1-empty.png")
            model.link = "https://example.com"
            await model.loadVideo()
            try? await Task.sleep(for: .milliseconds(300))
            snapshot(shots + "/2-error.png")
            model.link = url
            await model.loadVideo()
            print("loaded:", model.video?.title ?? model.error ?? "-")
            guard let video = model.video else { return }
            model.download(video, as: .mp4(144))
            model.download(video, as: .mp3(128))
            model.download(video, as: .m4a)
            try? await Task.sleep(for: .seconds(6))
            snapshot(shots + "/3-downloading.png")
            model.items.filter { $0.format != .mp4(144) }.forEach(model.cancel)
            while model.hasActiveDownloads { try? await Task.sleep(for: .milliseconds(300)) }
            try? await Task.sleep(for: .milliseconds(500))
            snapshot(shots + "/4-done.png")
            for item in model.items { print(item.format.label, item.state) }
            NSApp.terminate(nil)
        }
    }

    private static func snapshot(_ path: String) {
        guard let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("no window") }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}
#endif
