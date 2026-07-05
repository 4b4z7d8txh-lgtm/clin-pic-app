import XCTest
import CoreGraphics
@testable import ClinPic

final class EyeOpennessTests: XCTestCase {

    /// Synthesises an eye contour with a given width/height ratio.
    private func contour(width: CGFloat, height: CGFloat) -> [CGPoint] {
        [
            CGPoint(x: 0, y: height / 2),
            CGPoint(x: width / 2, y: 0),
            CGPoint(x: width, y: height / 2),
            CGPoint(x: width / 2, y: height),
        ]
    }

    func testOpenEyeGeometryYieldsHighEAR() {
        let ear = EyeOpenness.aspectRatio(eyeContour: contour(width: 10, height: 3))
        XCTAssertEqual(ear!, 0.3, accuracy: 0.0001)
        XCTAssertEqual(EyeOpenness.confidence(leftEAR: ear, rightEAR: ear), 1.0)
    }

    func testClosedEyeGeometryYieldsLowEAR() {
        let ear = EyeOpenness.aspectRatio(eyeContour: contour(width: 10, height: 0.8))
        XCTAssertEqual(ear!, 0.08, accuracy: 0.0001)
        XCTAssertEqual(EyeOpenness.confidence(leftEAR: ear, rightEAR: ear), 0.0)
    }

    func testHalfOpenEyeFallsBetween() {
        let ear = EyeOpenness.aspectRatio(eyeContour: contour(width: 10, height: 2))
        let confidence = EyeOpenness.confidence(leftEAR: ear, rightEAR: ear)
        XCTAssertGreaterThan(confidence, 0.0)
        XCTAssertLessThan(confidence, 1.0)
    }

    func testDegenerateContoursReturnNil() {
        XCTAssertNil(EyeOpenness.aspectRatio(eyeContour: []))
        XCTAssertNil(EyeOpenness.aspectRatio(eyeContour: [CGPoint(x: 1, y: 1)]))
        // Zero width (all points stacked vertically).
        XCTAssertNil(EyeOpenness.aspectRatio(eyeContour: [
            CGPoint(x: 5, y: 0), CGPoint(x: 5, y: 1),
            CGPoint(x: 5, y: 2), CGPoint(x: 5, y: 3),
        ]))
    }

    func testMissingContoursGiveNeutralConfidence() {
        // Profile shots where landmarks fail must not read as "blinking".
        XCTAssertEqual(EyeOpenness.confidence(leftEAR: nil, rightEAR: nil), 0.5)
    }

    func testOneVisibleEyeIsEnough() {
        let open = EyeOpenness.aspectRatio(eyeContour: contour(width: 10, height: 3))
        XCTAssertEqual(EyeOpenness.confidence(leftEAR: open, rightEAR: nil), 1.0)
    }
}
