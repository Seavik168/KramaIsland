import AVFoundation
import AppKit
import XCTest
@testable import KramaIsland

/// Optional silent review clip. Only the offscreen test view is sampled, never the user's display.
@MainActor
enum MotionPreview {
    static func write(host: NSView, state: IslandState, directory: URL) throws {
        guard ProcessInfo.processInfo.environment["ISLAND_REVIEW_MOVIE"] == "1",
              ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" else { return }
        let url = directory.appendingPathComponent("KramaIsland-\(UUID().uuidString.prefix(8)).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let width = 1536, height = 540
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000]
        ])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        writer.add(video)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let pool = try XCTUnwrap(pixels.pixelBufferPool)
        let rect = NSRect(x: host.bounds.midX - 512, y: host.isFlipped ? 0 : host.bounds.height - 360,
                          width: 1024, height: 360)
        let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: rect))
        let start = CACurrentMediaTime()
        var next = 0
        while next < 210 {
            let deadline = start + Double(next) / 30
            RunLoop.main.run(until: Date().addingTimeInterval(max(0.001, deadline - CACurrentMediaTime())))
            let timeout = CACurrentMediaTime() + 2
            while !video.isReadyForMoreMediaData {
                guard writer.status == .writing, CACurrentMediaTime() < timeout else {
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.004))
            }
            // Preserve wall time when an offscreen readback takes longer than one frame.
            // Dispatch each interaction exactly once even if a sample had to be skipped.
            let index = next == 0 ? 0 : min(209, max(next, Int((CACurrentMediaTime() - start) * 30)))
            for step in next...index {
                switch step {
                case 12: state.setHovering(true)
                case 42: state.openShade(tab: .home)
                case 54: state.openShade(tab: .music)
                case 90: state.openShade(tab: .shelf)
                case 126: state.openShade(tab: .home)
                case 158: state.closeShade()
                case 170: state.demoBanner()
                case 198: state.dismissBanner()
                default: break
                }
            }
            next = index + 1
            try autoreleasepool {
                host.layoutSubtreeIfNeeded()
                host.cacheDisplay(in: rect, to: rep)
                let frame = try XCTUnwrap(rep.cgImage)
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                let pixelBuffer = try XCTUnwrap(buffer)
                CVPixelBufferLockBaseAddress(pixelBuffer, [])
                do {
                    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
                    let context = try XCTUnwrap(CGContext(data: CVPixelBufferGetBaseAddress(pixelBuffer),
                        width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer), space: rgb, bitmapInfo: flags))
                    context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
                guard pixels.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(index), timescale: 30))
                else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            }
        }
        writer.endSession(atSourceTime: CMTime(value: 210, timescale: 30))
        video.markAsFinished()
        let finished = XCTestExpectation(description: "Finish the demo clip")
        writer.finishWriting { finished.fulfill() }
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 15), .completed)
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "Movie incomplete")
        NSLog("KramaIsland motion preview saved to %@", url.path)
    }
}
