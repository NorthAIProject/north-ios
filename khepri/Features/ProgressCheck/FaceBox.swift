import CoreGraphics
import UIKit
import Vision

/// The box that hides a face, as fractions of the photo, so it means the same
/// place on the preview, on the copy that is read and on the copy that is kept.
nonisolated struct FaceBox: Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    private static let smallest = 0.06
    private static let largest = 0.9

    /// Where a head usually is when someone fills the frame, as wide as its
    /// height needs on a photo of this shape. The person moves it from there.
    static func usual(for size: CGSize) -> FaceBox {
        let width = min(0.4, 0.26 * 0.75 * size.height / size.width)
        return FaceBox(x: (1 - width) / 2, y: 0.03, width: width, height: 0.17)
    }

    /// Around a found face. The detector's box runs from the brow to the
    /// chin, so this one grows to take in hair, ears and beard.
    static func around(_ face: CGRect) -> FaceBox {
        let width = min(largest, face.width * 1.5)
        let height = min(largest, face.height * 1.7)
        return FaceBox(
            x: face.midX - width / 2, y: face.midY - height * 0.56, width: width, height: height
        ).moved(x: 0, y: 0)
    }

    /// Moves the box, keeping all of it on the photo.
    func moved(x deltaX: Double, y deltaY: Double) -> FaceBox {
        var box = self
        box.x = min(max(x + deltaX, 0), 1 - width)
        box.y = min(max(y + deltaY, 0), 1 - height)
        return box
    }

    /// Grows or shrinks the box around its middle, keeping its shape and all
    /// of it on the photo.
    func scaled(by factor: Double) -> FaceBox {
        let low = min(Self.smallest / width, 1)
        let high = max(min(Self.largest / width, Self.largest / height), 1)
        let by = min(max(factor, low), high)
        let size = (width: width * by, height: height * by)
        return FaceBox(
            x: x + (width - size.width) / 2, y: y + (height - size.height) / 2, width: size.width, height: size.height
        ).moved(x: 0, y: 0)
    }

    func rect(in size: CGSize) -> CGRect {
        CGRect(x: x * size.width, y: y * size.height, width: width * size.width, height: height * size.height)
    }

    /// The largest face in a photo, looked for on the phone. nil when none
    /// was found or the detector could not run: the person places the box.
    @concurrent static func find(in image: CGImage) async -> FaceBox? {
        guard let faces = try? await DetectFaceRectanglesRequest().perform(on: image) else { return nil }
        let boxes = faces.map { face in
            let box = face.boundingBox.cgRect
            // Vision counts up from the bottom.
            return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        }
        return boxes.max { $0.width * $0.height < $1.width * $1.height }.map(around)
    }
}

/// A photo chosen for a check: upright, already without its location, and held
/// in memory only.
struct CheckPhoto: Equatable, Identifiable {
    /// Two photos never count as the same one, even from the same file.
    let id = UUID()
    let image: UIImage
    var box: FaceBox
    /// False when no face was found, so the person is told to check the box.
    let foundFace: Bool

    /// The longest side of a photo that is kept, as the web sends it.
    static let keepSide: CGFloat = 1600
    /// The longest side of the copy that is read for an estimate.
    static let readSide: CGFloat = 1024

    static func == (lhs: CheckPhoto, rhs: CheckPhoto) -> Bool { lhs.id == rhs.id && lhs.box == rhs.box }

    static func make(from file: ImportFile) async -> CheckPhoto? {
        guard let image = UIImage(data: file.data), let pixels = image.cgImage else { return nil }
        let found = await FaceBox.find(in: pixels)
        return CheckPhoto(image: image, box: found ?? .usual(for: image.size), foundFace: found != nil)
    }

    /// The bytes that leave the phone. The face is painted over in the photo
    /// itself, so there is nothing under the box to recover.
    func jpeg(hidingFace: Bool, longestSide: CGFloat) async -> Data? {
        await Self.encode(image, box: hidingFace ? box : nil, longestSide: longestSide)
    }

    @concurrent nonisolated private static func encode(
        _ image: UIImage, box: FaceBox?, longestSide: CGFloat
    ) async -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let shrink = min(1, longestSide / max(pixels.width, pixels.height))
        let size = CGSize(width: (pixels.width * shrink).rounded(), height: (pixels.height * shrink).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            image.draw(in: CGRect(origin: .zero, size: size))
            guard let box else { return }
            UIColor.darkGray.setFill()
            context.fill(box.rect(in: size))
        }
    }
}
