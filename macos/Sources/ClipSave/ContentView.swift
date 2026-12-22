import ClipSaveCore
import SwiftUI

enum Theme {
    static let background = Color(red: 0.067, green: 0.078, blue: 0.075)
    static let card = Color(red: 0.106, green: 0.125, blue: 0.118)
    static let control = Color(red: 0.145, green: 0.172, blue: 0.161)
    static let line = Color.white.opacity(0.09)
    static let accent = Color(red: 0.30, green: 0.78, blue: 0.60)
    static let onAccent = Color(red: 0.02, green: 0.15, blue: 0.10)
    static let error = Color(red: 1.0, green: 0.62, blue: 0.58)
}

struct ContentView: View {
    @Bindable var model: AppModel
    @FocusState private var linkFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("ClipSave").font(.system(size: 28, weight: .bold))
                Text("Paste a YouTube link, then pick a format.").foregroundStyle(.secondary)
            }
            linkBar
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.error)
                    .textSelection(.enabled)
            }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    if let video = model.video { VideoCard(video: video) { model.download(video, as: $0) } }
                    if !model.items.isEmpty { downloads }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if model.video == nil && model.items.isEmpty && !model.isLoading {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 44, weight: .light))
                            .foregroundStyle(Theme.accent)
                        Text("Your downloads will appear here")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            Text("Saved to Downloads. Only download content you own or have permission to use.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .onAppear { linkFocused = true }
    }

    private var linkBar: some View {
        HStack(spacing: 10) {
            TextField("YouTube link", text: $model.link, prompt: Text("https://www.youtube.com/watch?v=…"))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($linkFocused)
                .onSubmit(load)
                .padding(.horizontal, 14)
                .frame(height: 42)
                .background(Theme.card, in: .rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).stroke(linkFocused ? Theme.accent : Theme.line, lineWidth: 1.5)
                }
            Button(action: load) {
                ZStack {
                    Text("Get Video").opacity(model.isLoading ? 0 : 1)
                    if model.isLoading { ProgressView().controlSize(.small) }
                }
                .fontWeight(.semibold)
                .foregroundStyle(canLoad ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 18)
                .frame(height: 42)
                .background(canLoad ? Theme.accent : Theme.control, in: .rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(!canLoad)
        }
    }

    private var downloads: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Downloads").font(.headline)
                Spacer()
                if model.hasFinishedDownloads {
                    Button("Clear Finished", action: model.clearFinished)
                        .buttonStyle(.plain).foregroundStyle(Theme.accent)
                }
            }
            ForEach(model.items) { item in DownloadRow(item: item) { model.cancel(item) } }
        }
    }

    private var canLoad: Bool { !model.isLoading && !model.link.trimmingCharacters(in: .whitespaces).isEmpty }

    private func load() {
        guard canLoad else { return }
        Task { await model.loadVideo() }
    }
}

private struct VideoCard: View {
    let video: VideoInfo
    let onPick: (OutputFormat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                AsyncImage(url: video.thumbnail) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Theme.control }
                    .frame(width: 176, height: 99)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title).font(.headline).lineLimit(3).textSelection(.enabled)
                    Text(details).foregroundStyle(.secondary)
                }
            }
            if !video.resolutions.isEmpty { section("Video (MP4)", video.resolutions.map(OutputFormat.mp4)) }
            section("Audio", [.mp3(320), .mp3(192), .mp3(128), .m4a])
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Theme.line) }
    }

    private var details: String {
        let length = video.duration.map {
            Duration.seconds($0).formatted(.time(pattern: $0 >= 3600 ? .hourMinuteSecond : .minuteSecond))
        }
        return [video.channel, length].compactMap { $0 }.joined(separator: " · ")
    }

    private func section(_ title: String, _ formats: [OutputFormat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                ForEach(formats, id: \.self) { format in FormatButton(format: format) { onPick(format) } }
            }
        }
    }
}

private struct FormatButton: View {
    let format: OutputFormat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(format.label)
                .fontWeight(.medium)
                .foregroundStyle(hovering ? Theme.accent : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Theme.control, in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(hovering ? Theme.accent : Theme.line) }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel("Download \(format.label)")
    }

    private var help: String {
        if case .mp4(let height) = format, height > 1080 { return "Some players, like QuickTime, may not open this. VLC does." }
        return "Download \(format.label)"
    }
}

private struct DownloadRow: View {
    let item: DownloadItem
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(item.video.title).fontWeight(.medium).lineLimit(1)
                Text("\(item.format.label) · \(status)")
                    .font(.callout).monospacedDigit()
                    .foregroundStyle(isFailed ? AnyShapeStyle(Theme.error) : AnyShapeStyle(.secondary))
                    .textSelection(.enabled)
                if item.isActive { ProgressView(value: fraction).progressViewStyle(.linear) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if case .done(let file, _) = item.state {
                Button("Open") { NSWorkspace.shared.open(file) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } else if item.isActive {
                Button("Cancel", action: onCancel)
            }
        }
        .padding(14)
        .background(Theme.card, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.line) }
    }

    private var isFailed: Bool { if case .failed = item.state { true } else { false } }

    private var fraction: Double? {
        switch item.state {
        case .waiting: 0
        case .downloading(let fraction, _, _): fraction
        default: nil
        }
    }

    private var status: String {
        switch item.state {
        case .waiting: "Waiting"
        case .processing: "Processing"
        case .cancelled: "Cancelled"
        case .failed(let message): message
        case .done(_, let size): "Done · \(size.formatted(.byteCount(style: .file)))"
        case .downloading(let fraction, let speed, let isAudio):
            ["Downloading \(isAudio ? "audio" : "video")",
             fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) },
             speed.map { Int64($0).formatted(.byteCount(style: .file)) + "/s" }]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }
}
