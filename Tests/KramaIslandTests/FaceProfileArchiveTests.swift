import CoreImage
import Vision
import XCTest
@testable import KramaIsland

final class FaceProfileArchiveTests: XCTestCase {
    func testPairedProfileRoundTripAndIncompleteProfiles() throws {
        // Exercise Vision and NSSecureCoding with a synthetic image, without the camera or login keychain.
        let image = CIImage(color: CIColor(red: 0.3, green: 0.4, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 224, height: 224))
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(ciImage: image).perform([request])
        let print = try XCTUnwrap(request.results?.first as? VNFeaturePrintObservation)
        let geometry: [Float] = [0.6, 1, 0.4, 0.7, 0.5, 0.4]
        func profile(_ prints: Int, _ vectors: Int) -> StoredFaceProfile {
            StoredFaceProfile(revision: request.revision, observations: Array(repeating: print, count: prints),
                              geometryVectors: Array(repeating: geometry, count: vectors))
        }
        XCTAssertFalse(profile(1, 1).usable)
        XCTAssertFalse(profile(8, 0).usable)
        XCTAssertFalse(profile(8, 7).usable)
        let data = try NSKeyedArchiver.archivedData(withRootObject: profile(8, 8), requiringSecureCoding: true)
        let restored = try XCTUnwrap(NSKeyedUnarchiver.unarchivedObject(ofClass: StoredFaceProfile.self, from: data))
        XCTAssertTrue(restored.usable)
    }
}
