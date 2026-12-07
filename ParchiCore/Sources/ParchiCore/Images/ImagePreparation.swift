import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// An image ready to send to the AI: a small JPEG as a data URL, plus the text
/// read from it on the device.
public struct ImageInput: Equatable, Sendable {
    /// "data:image/jpeg;base64,…", the form OpenAI accepts for an image.
    public var dataURL: String
    /// Text found in the image by on-device OCR, if any. Sent along to help
    /// the AI with small print; the AI still sees the image itself.
    public var recognizedText: String?

    public init(dataURL: String, recognizedText: String?) {
        self.dataURL = dataURL
        self.recognizedText = recognizedText
    }
}

/// Turns a photo or screenshot file into an `ImageInput`.
public enum ImagePreparation {
    /// Photos are shrunk to this many pixels on the long side: plenty to read
    /// a ticket, and much smaller and faster to send.
    public static let maxPixelSize = 1600

    public static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image)
    }

    public static func prepare(_ url: URL) async -> ImageInput? {
        guard let jpeg = jpegData(from: url) else { return nil }
        let text = await recognizeText(in: url)
        return ImageInput(dataURL: "data:image/jpeg;base64," + jpeg.base64EncodedString(), recognizedText: text)
    }

    /// Reads any image format macOS understands (including iPhone HEIC
    /// photos), shrinks it, applies its rotation, and saves it as JPEG.
    /// Uses ImageIO, Apple's low-level image library.
    public static func jpegData(from url: URL, maxPixelSize: Int = maxPixelSize) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Finds text in the image with Apple's Vision framework, on the device.
    /// Returns nil when there's no text or it can't be read.
    public static func recognizeText(in url: URL) async -> String? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        guard let observations = try? await request.perform(on: url) else { return nil }
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// Where dropped files are kept: a copy in Parchi's own folder, so the capture
/// can be reprocessed later even if the original is moved or deleted.
public enum Attachments {
    public static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Parchi/Attachments", directoryHint: .isDirectory)
    }

    /// Copies the file in, named after the capture. Returns the new path.
    public static func copy(_ url: URL, id: UUID, into folder: URL = Attachments.folder) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = url.pathExtension.isEmpty ? "" : "." + url.pathExtension.lowercased()
        let destination = folder.appending(path: id.uuidString + ext)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return destination.path
    }
}
