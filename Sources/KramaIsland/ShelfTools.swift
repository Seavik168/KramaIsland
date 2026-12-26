import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import PDFKit
import AVFoundation

/// Files are staged under a fresh directory, then moved into the user's visible Pocket.
/// Inputs are read only. Moving a file out of Pocket never affects the original.
enum ShelfAction: String, CaseIterable, Identifiable {
    case keep = "Keep a copy", zip = "ZIP", png = "PNG", jpeg = "JPEG", heic = "HEIC"
    case pdf = "PDF", text = "Text", mp4 = "MP4", m4a = "M4A"
    var id: String { rawValue }

    static var pocket: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads/KramaIsland Pocket", directoryHint: .isDirectory)
    }

    static func available(for url: URL) -> [Self] {
        var options: [Self] = [.keep, .zip]
        guard !url.hasDirectoryPath, let type = UTType(filenameExtension: url.pathExtension) else { return options }
        if type.conforms(to: .image) {
            options += [.png, .jpeg, .heic, .pdf]
        } else if type.conforms(to: .pdf) || type.conforms(to: .rtf) {
            options.append(.text)
        } else if type.conforms(to: .movie) {
            options += [.mp4, .m4a]
        } else if type.conforms(to: .audio) {
            options.append(.m4a)
        }
        return options
    }

    private var suffix: String {
        switch self {
        case .text: return "txt"
        case .jpeg: return "jpg"
        default: return rawValue.lowercased()
        }
    }

    enum Failure: LocalizedError {
        case unsupported, recursive, export
        var errorDescription: String? {
            switch self {
            case .unsupported: return "Choose a compatible file for this format."
            case .recursive: return "Choose a folder that doesn’t contain the Pocket."
            case .export: return "Couldn’t convert this file. The original is unchanged."
            }
        }
    }

    func perform(_ source: URL, in root: URL = Self.pocket) async throws -> URL {
        try Task.checkCancellation()
        let fm = FileManager.default
        guard source.isFileURL, root.isFileURL, Self.available(for: source).contains(self) else { throw Failure.unsupported }
        let resolved = source.resolvingSymlinksInPath().standardizedFileURL
        let destination = root.resolvingSymlinksInPath().standardizedFileURL
        guard !destination.pathComponents.starts(with: resolved.pathComponents) else { throw Failure.recursive }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let work = destination.appending(path: ".staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: work) }
        let name = self == .keep ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent + "." + suffix
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { throw Failure.unsupported }
        let staged = work.appendingPathComponent(name)
        switch self {
        case .keep:
            try fm.copyItem(at: source, to: staged)
        case .zip:
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--keepParent", source.path, staged.path]
            try await withCheckedThrowingContinuation { (result: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { p in
                    if p.terminationStatus == 0 { result.resume() }
                    else { result.resume(throwing: Failure.export) }
                }
                do { try process.run() } catch { result.resume(throwing: error) }
            }
        case .mp4, .m4a:
            let preset = self == .mp4 ? AVAssetExportPresetHighestQuality : AVAssetExportPresetAppleM4A
            let type: AVFileType = self == .mp4 ? .mp4 : .m4a
            guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: preset),
                  session.supportedFileTypes.contains(type) else { throw Failure.unsupported }
            if #available(macOS 15.0, *) {
                try await session.export(to: staged, as: type)
            } else {
                session.outputURL = staged
                session.outputFileType = type
                await session.export()
                guard session.status == .completed else { throw session.error ?? Failure.export }
            }
        case .text:
            let text: String?
            if source.pathExtension.lowercased() == "pdf" {
                text = PDFDocument(url: source)?.string
            } else {
                text = try NSAttributedString(url: source, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                              documentAttributes: nil).string
            }
            guard let text, !text.isEmpty else { throw Failure.export }
            try text.write(to: staged, atomically: true, encoding: .utf8)
        case .png, .jpeg, .heic, .pdf:
            try encodeImage(source, to: staged)
        }
        try Task.checkCancellation()
        // A concurrent export may have acquired our preferred name. Never replace it.
        for index in 1...10000 {
            let base = staged.deletingPathExtension().lastPathComponent
            let ext = staged.pathExtension.isEmpty ? "" : "." + staged.pathExtension
            let output = destination.appendingPathComponent(index == 1 ? name : "\(base) \(index)\(ext)")
            do {
                try fm.moveItem(at: staged, to: output)
                return output
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw Failure.export
    }

    private func encodeImage(_ url: URL, to output: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = meta[kCGImagePropertyPixelWidth] as? Int, let h = meta[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 64_000_000 / h else { throw Failure.unsupported }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceThumbnailMaxPixelSize: max(w, h)]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Failure.export }
        if self == .pdf {
            var rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            guard let context = CGContext(output as CFURL, mediaBox: &rect, nil) else { throw Failure.export }
            context.beginPDFPage(nil)
            context.draw(image, in: rect)
            context.endPDFPage()
            context.closePDF()
        } else {
            let type: UTType = self == .png ? .png : self == .jpeg ? .jpeg : .heic
            guard let sink = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
                throw Failure.export
            }
            CGImageDestinationAddImage(sink, image, nil)
            guard CGImageDestinationFinalize(sink) else { throw Failure.export }
        }
    }
}

/// Owned by ShelfStore so work can continue with the island closed.
final class ShelfJobs: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var failed = false
    @Published private(set) var outputs: [URL] = []
    private var task: Task<Void, Never>?

    @MainActor func start(_ action: ShelfAction, files: [URL], shelf: ShelfStore) {
        guard !busy, !files.isEmpty else { return }
        busy = true
        failed = false
        outputs = []
        task = Task { [weak shelf] in
            var failures = 0
            var errorText: String?
            for (i, url) in files.enumerated() {
                if Task.isCancelled { break }
                message = "\(action.rawValue) · \(i + 1) of \(files.count)"
                do {
                    let output = try await action.perform(url)
                    outputs.append(output)
                    shelf?.add([output])
                } catch {
                    if !Task.isCancelled { failures += 1; errorText = error.localizedDescription }
                }
            }
            failed = failures > 0
            if Task.isCancelled { message = "Stopped · \(outputs.count) saved" }
            else if failures == files.count { message = errorText }
            else if failed { message = "\(outputs.count) saved · \(failures) failed" }
            else { message = outputs.count == 1 ? outputs[0].lastPathComponent : "\(outputs.count) saved in Pocket" }
            task = nil
            busy = false
        }
    }

    func dismiss() {
        if busy {
            task?.cancel()
            if let shortcut, shortcut.isRunning { shortcut.terminate() }
        } else { message = nil; outputs = [] }
    }

    @MainActor func runShortcut(_ name: String, file: URL) {
        guard !busy, file.isFileURL, !name.isEmpty, !name.hasPrefix("-"),
              AppSettings.shared.pinnedShortcuts.contains(name) else { return }
        let alert = NSAlert()
        alert.messageText = "Run “\(name)” on \(file.lastPathComponent)?"
        alert.informativeText = "This Shortcut receives the original file and can change or share it."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Run Shortcut")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name, "--input-path", file.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        failed = false
        busy = true
        outputs = []
        message = "Running \(name)…"
        process.terminationHandler = { [weak self] p in
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.failed = p.terminationStatus != 0
                self.message = self.failed ? "Shortcut failed" : "Shortcut finished"
                self.shortcut = nil
            }
        }
        shortcut = process
        do { try process.run() } catch { shortcut = nil; busy = false; failed = true; message = error.localizedDescription }
    }

    private var shortcut: Process?

    @MainActor func showPocket() {
        do {
            try FileManager.default.createDirectory(at: ShelfAction.pocket, withIntermediateDirectories: true)
            NSWorkspace.shared.open(ShelfAction.pocket)
        } catch { if !busy { failed = true; message = error.localizedDescription } }
    }
}

struct ShelfActions: View {
    let shelf: ShelfStore
    @ObservedObject var jobs: ShelfJobs
    @State private var format = ShelfAction.pdf
    @State private var pocketHover = false
    @State private var convertHover = false

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                dropButton("Pocket", symbol: "folder.badge.plus", action: .keep, hovered: $pocketHover)
                    .help("Choose or drop files to copy into Downloads/KramaIsland Pocket")
                dropButton("Convert", symbol: "arrow.triangle.2.circlepath", action: format, hovered: $convertHover)
                    .help("Choose or drop compatible files to convert them into Pocket")
                Menu {
                    ForEach(ShelfAction.allCases.filter { $0 != .keep }) { option in
                        Button(option.rawValue) { format = option }
                    }
                } label: {
                    Text(format.rawValue).font(UI.title(11)).frame(width: 40)
                }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Output format")
                IconButton(symbol: "folder", size: 26, help: "Open Pocket in Finder") { jobs.showPocket() }
            }
            if let message = jobs.message {
                HStack(spacing: 7) {
                    if jobs.busy { ProgressView().controlSize(.small) }
                    else { Image(systemName: jobs.failed ? "exclamationmark.triangle" : "checkmark.circle.fill")
                        .foregroundStyle(jobs.failed ? UI.warning : UI.success) }
                    Text(message).font(UI.caption(11)).lineLimit(1).truncationMode(.middle).help(message)
                    Spacer(minLength: 0)
                    if !jobs.outputs.isEmpty {
                        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting(jobs.outputs) }
                            .buttonStyle(.plain).font(UI.title(11))
                    }
                    IconButton(symbol: "xmark", size: 20, help: jobs.busy ? "Stop after current file" : "Dismiss",
                               action: jobs.dismiss)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func dropButton(_ title: String, symbol: String, action: ShelfAction, hovered: Binding<Bool>) -> some View {
        Button {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = action == .keep || action == .zip
            panel.allowsMultipleSelection = true
            panel.prompt = action == .keep ? "Copy to Pocket" : "Convert to \(action.rawValue)"
            panel.message = "Save new files in Downloads/KramaIsland Pocket. Originals stay in place."
            panel.begin { [shelf, jobs] response in
                guard response == .OK else { return }
                jobs.start(action, files: panel.urls, shelf: shelf)
                IslandState.shared?.openShade(tab: .shelf)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(hovered.wrappedValue ? .white : UI.info)
                Text(title).lineLimit(1)
            }
            .font(UI.title(11)).frame(maxWidth: .infinity).frame(height: 30)
            .background(hovered.wrappedValue ? UI.info.opacity(0.35) : UI.controlFill, in: Capsule())
            .overlay(Capsule().strokeBorder(hovered.wrappedValue ? UI.info : Color.white.opacity(0.13), lineWidth: 0.7))
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .disabled(jobs.busy)
        .onDrop(of: ShelfStore.acceptedDropTypes, isTargeted: hovered) { providers in
            guard !jobs.busy else { return false }
            ShelfStore.resolveDroppedURLs(from: providers) { urls, _ in
                jobs.start(action, files: urls, shelf: shelf)
            }
            return true
        }
    }
}
