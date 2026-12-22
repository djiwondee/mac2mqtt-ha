import AppKit
import SwiftUI

/// The steps of an update the progress window shows.
enum UpdateStage: Equatable {
    case downloading(received: Int64, total: Int64)
    case checking
    case installing
    case failed(String)
}

@MainActor @Observable
final class UpdateProgressModel {
    let version: String
    var stage: UpdateStage = .downloading(received: 0, total: 0)
    var onCancel: () -> Void = {}
    var onRetry: () -> Void = {}
    var onClose: () -> Void = {}

    init(version: String) { self.version = version }
}

/// A small window that stays in front while an update downloads, is checked and installed.
/// It closes by itself when the app quits for the restart.
@MainActor
final class UpdateProgressWindow {
    let model: UpdateProgressModel
    private let window: NSPanel

    init(version: String) {
        model = UpdateProgressModel(version: version)
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                         styleMask: [.titled], backing: .buffered, defer: false)
        window.title = String(localized: "Software Update")
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        let host = NSHostingController(rootView: UpdateProgressView(model: model))
        host.sizingOptions = .preferredContentSize   // the window follows the height of each step
        window.contentViewController = host
    }

    func show() {
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }
}

private struct UpdateProgressView: View {
    let model: UpdateProgressModel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(width: 400)
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .downloading(let received, let total):
            Text("Downloading Mac2MQTT for Home Assistant \(model.version)…").font(.headline)
            if total > 0 {
                ProgressView(value: Double(received), total: Double(total))
                Text("\(megabytes(received)) of \(megabytes(total))")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            } else {
                ProgressView().progressViewStyle(.linear)
            }
            buttons { Button("Cancel", action: model.onCancel).keyboardShortcut(.cancelAction) }
        case .checking:
            spinner("Checking the downloaded app…")
        case .installing:
            spinner("Installing. The app restarts in a moment.")
        case .failed(let message):
            Text("Update failed").font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            buttons {
                Button("Close", action: model.onClose).keyboardShortcut(.cancelAction)
                Button("Try Again", action: model.onRetry).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func spinner(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack { Spacer(); content() }
    }

    private func megabytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Reports the bytes of a download as they arrive, from the task's own progress.
final class DownloadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onChange: @Sendable (Int64, Int64) -> Void
    private var observation: NSKeyValueObservation?

    init(onChange: @escaping @Sendable (Int64, Int64) -> Void) { self.onChange = onChange }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.completedUnitCount) { [onChange] _, _ in
            onChange(task.countOfBytesReceived, task.countOfBytesExpectedToReceive)
        }
    }
}
