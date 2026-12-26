import AppKit
import CoreAudio
import QuartzCore

/// A four-band envelope for the tiny island meter. Carries just filter and peak state
/// between callbacks, never the underlying samples.
struct BandMeter {
    private let factors: SIMD3<Float>
    private var low = SIMD3<Float>.zero
    private var levels = SIMD4<Float>.zero

    init(sampleRate: Double) {
        func factor(_ frequency: Double) -> Float { Float(1 - exp(-2 * .pi * frequency / sampleRate)) }
        factors = SIMD3(factor(180), factor(1000), factor(4500))
    }

    mutating func measure(_ samples: UnsafeBufferPointer<Float>) -> SIMD4<Float> {
        var energy = SIMD4<Float>.zero
        for sample in samples where sample.isFinite {
            low += factors * (SIMD3(repeating: sample) - low)
            let channels = SIMD4(low.x, low.y - low.x, low.z - low.y, sample - low.z)
            energy += channels * channels
        }
        for i in 0..<4 {
            let rms = (energy[i] / Float(max(1, samples.count))).squareRoot()
            levels[i] = min(1, max(levels[i] * 0.88, (rms * 4).squareRoot()))
        }
        return levels
    }
}

/// Views register only when playing with the preference enabled. One private, unmuted
/// Core Audio tap serves all displays. No capture is started by preview or render tests.
final class PlaybackSpectrum {
    static let shared = PlaybackSpectrum()
    private var subscribers = Set<UUID>()
    private var hidden = false
    private var requested = false
    private let queue = DispatchQueue(label: "KramaIsland.spectrum.control")
    private var stopCapture: (() -> Void)?
    private let lock = NSLock()
    private var bands: SIMD4<Float>?
    private var updatedAt: TimeInterval = 0

    func update(_ id: UUID, active: Bool) {
        if active { subscribers.insert(id) } else { subscribers.remove(id) }
        reconcile()
    }

    func setHidden(_ value: Bool) {
        hidden = value
        reconcile()
    }

    private func reconcile() {
        guard #available(macOS 14.2, *) else { return }
        let needed = !subscribers.isEmpty && !hidden && ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] != "1"
        guard needed != requested else { return }
        requested = needed
        queue.async { [self] in
            stopCapture?()
            stopCapture = nil
            lock.withLock { bands = nil }
            if needed {
                let capture = AudioMeterTap()
                if capture.start() { stopCapture = { capture.stop() } }
            }
        }
    }

    func read() -> SIMD4<Float>? {
        lock.withLock { CACurrentMediaTime() - updatedAt < 0.5 ? bands : nil }
    }

    fileprivate func record(_ value: SIMD4<Float>) {
        guard lock.try() else { return }
        bands = value
        updatedAt = CACurrentMediaTime()
        lock.unlock()
    }
}

@available(macOS 14.2, *)
private final class AudioMeterTap {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var io: AudioDeviceIOProcID?
    private var meter = BandMeter(sampleRate: 48000)
    private let audioQueue = DispatchQueue(label: "KramaIsland.spectrum.audio", qos: .userInteractive)

    func start() -> Bool {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "KramaIsland music bars"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return false }
        var started = false
        defer { if !started { stop() } }
        var property = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: format))
        guard AudioObjectGetPropertyData(tap, &property, 0, nil, &size, &format) == noErr,
              format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0 else { return false }
        meter = BandMeter(sampleRate: format.mSampleRate)
        let descriptor: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: "com.kramaisland.spectrum." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                             kAudioSubTapDriftCompensationKey: true] as [String: Any]]
        ]
        guard AudioHardwareCreateAggregateDevice(descriptor as CFDictionary, &aggregate) == noErr else { return false }
        let result = AudioDeviceCreateIOProcIDWithBlock(&io, aggregate, audioQueue) { [weak self] _, input, _, _, _ in
            guard let self, input.pointee.mNumberBuffers > 0 else { return }
            let buffer = input.pointee.mBuffers
            guard let data = buffer.mData, buffer.mNumberChannels == 1 else { return }
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self),
                                              count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            PlaybackSpectrum.shared.record(self.meter.measure(samples))
        }
        guard result == noErr, let io, AudioDeviceStart(aggregate, io) == noErr else { return false }
        started = true
        return true
    }

    func stop() {
        if let io {
            AudioDeviceStop(aggregate, io)
            AudioDeviceDestroyIOProcID(aggregate, io)
            self.io = nil
        }
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = kAudioObjectUnknown }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = kAudioObjectUnknown }
    }
}
