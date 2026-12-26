import AVFoundation
import Speech
import SwiftUI

/// Match the latest phrase near the reading guide. Revisions of partial transcriptions
/// can't pull the reader backwards or jump to a repeated phrase far ahead.
struct ScriptFollower {
    private let words: [String]
    private(set) var cursor: Int

    init(script: String, fraction: Double) {
        words = Self.tokens(script)
        cursor = Int(min(1, max(0, fraction)) * Double(words.count))
    }

    private static func tokens(_ string: String) -> [String] {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    mutating func follow(_ transcript: String) -> Double? {
        let spoken = Self.tokens(String(transcript.suffix(180)))
        guard spoken.count >= 2, cursor < words.count else { return nil }
        let low = max(0, cursor - 6)
        let high = min(words.count, cursor + 28)
        for length in stride(from: min(6, spoken.count), through: 2, by: -1) {
            let target = spoken.suffix(length)
            for start in low..<high where start + length <= high {
                let end = start + length
                if words[start..<end].elementsEqual(target) {
                    guard end > cursor else { return nil }
                    cursor = end
                    return Double(cursor) / Double(words.count)
                }
            }
        }
        return nil
    }
}

@MainActor
final class VoicePrompter: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var message: String?
    @Published private(set) var position: Double?
    @Published private(set) var transcript = ""
    private var token = UUID()
    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var follower: ScriptFollower?

    func start(script: String? = nil, fraction: Double = 0) {
        stop()
        guard let speech = SFSpeechRecognizer(), speech.supportsOnDeviceRecognition, speech.isAvailable else {
            message = "On-device speech is unavailable for the current language."
            return
        }
        let session = token
        active = true
        position = nil
        transcript = ""
        message = "Waiting for microphone and speech access…"
        Task { [weak self] in
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard self?.token == session else { return }
            guard status == .authorized else { self?.stop("Allow Speech Recognition in System Settings."); return }
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard let self, self.token == session else { return }
            guard allowed else { self.stop("Allow Microphone access in System Settings."); return }
            self.follower = script.map { ScriptFollower(script: $0, fraction: fraction) }
            self.listen(speech, session: session)
        }
    }

    private func listen(_ speech: SFSpeechRecognizer, session: UUID) {
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { stop("No microphone available."); return }
        let stream = SFSpeechAudioBufferRecognitionRequest()
        stream.requiresOnDeviceRecognition = true
        stream.shouldReportPartialResults = true
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in stream.append(buffer) }
        engine = audio
        request = stream
        recognizer = speech
        recognition = speech.recognitionTask(with: stream) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let finished = result?.isFinal == true
            Task { @MainActor in
                guard let self, self.token == session else { return }
                if let text {
                    if self.follower == nil { self.transcript = text }
                    else if let match = self.follower?.follow(text) { self.position = match }
                }
                if error != nil { self.stop("Speech stopped. Check the microphone and try again.") }
                else if finished || self.position == 1 { self.stop() }
            }
        }
        do {
            try audio.start()
            message = "Listening on device"
        } catch {
            stop("Couldn’t start the microphone.")
        }
    }

    func stop(_ reason: String? = nil) {
        token = UUID()
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        recognition?.cancel()
        recognition = nil
        request = nil
        recognizer = nil
        engine = nil
        follower = nil
        active = false
        message = reason
    }
}

struct NoteDictation: View {
    @StateObject private var speech = VoicePrompter()
    let finish: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Dictate", systemImage: speech.active ? "waveform" : "mic").font(UI.title(14))
                Spacer()
                PillButton(title: "Cancel", small: true) { speech.stop(); finish(nil) }
                if speech.active {
                    PillButton(title: "Stop", symbol: "stop.fill", small: true) { speech.stop() }
                } else if speech.transcript.isEmpty {
                    PillButton(title: "Retry", small: true) { speech.start() }
                }
                PillButton(title: "Add to note", prominent: true, small: true) {
                    speech.stop()
                    finish(speech.transcript)
                }.disabled(speech.transcript.isEmpty)
            }
            ScrollView {
                Text(verbatim: speech.transcript.isEmpty ? "Start speaking when the microphone is ready." : speech.transcript)
                    .font(UI.body(14)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.frame(height: 104)
            Text(speech.message ?? "Check the text before adding it to your note.")
                .font(UI.caption(11)).foregroundStyle(UI.secondaryText)
        }
        .islandCard(padding: 12)
        .onAppear { speech.start() }
        .onDisappear { speech.stop() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in speech.stop() }
    }
}
