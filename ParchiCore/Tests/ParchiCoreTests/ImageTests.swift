import AppKit
import Foundation
import Testing
@testable import ParchiCore

/// Draws text into a PNG file, like a photo of a printed notice.
func renderTextImage(_ text: String, size: NSSize = NSSize(width: 900, height: 300)) throws -> URL {
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    (text as NSString).draw(
        in: NSRect(x: 20, y: 20, width: size.width - 40, height: size.height - 40),
        withAttributes: [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black]
    )
    image.unlockFocus()
    let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    let url = FileManager.default.temporaryDirectory.appending(path: "parchi-test-\(UUID().uuidString).png")
    try png.write(to: url)
    return url
}

@Suite struct ImagePreparationTests {
    @Test func shrinksToAJPEG() throws {
        let url = try renderTextImage("Hello", size: NSSize(width: 3000, height: 1000))
        let jpeg = try #require(ImagePreparation.jpegData(from: url, maxPixelSize: 600))
        let image = try #require(NSBitmapImageRep(data: jpeg))
        #expect(max(image.pixelsWide, image.pixelsHigh) <= 600)
        #expect(jpeg.starts(with: [0xFF, 0xD8]))
    }

    @Test func readsTextOnTheDevice() async throws {
        let url = try renderTextImage("PENALTY CHARGE NOTICE\nAmount due 70 pounds")
        let text = try #require(await ImagePreparation.recognizeText(in: url))
        #expect(text.localizedCaseInsensitiveContains("penalty charge notice"))
    }

    @Test func preparesADataURL() async throws {
        let url = try renderTextImage("Pay by 15 December")
        let input = try #require(await ImagePreparation.prepare(url))
        #expect(input.dataURL.hasPrefix("data:image/jpeg;base64,"))
        #expect(input.recognizedText?.contains("15 December") == true)
    }

    @Test func recognisesImageFiles() {
        #expect(ImagePreparation.isImage(URL(fileURLWithPath: "/tmp/a.HEIC")))
        #expect(ImagePreparation.isImage(URL(fileURLWithPath: "/tmp/a.png")))
        #expect(!ImagePreparation.isImage(URL(fileURLWithPath: "/tmp/a.pdf")))
        #expect(!ImagePreparation.isImage(URL(fileURLWithPath: "/tmp/a.txt")))
    }

    @Test func returnsNilForAMissingFile() async {
        #expect(await ImagePreparation.prepare(URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID()).png")) == nil)
    }

    @Test func copiesAttachmentsUnderTheCaptureId() throws {
        let source = try renderTextImage("x")
        let folder = FileManager.default.temporaryDirectory.appending(path: "parchi-attachments-\(UUID().uuidString)")
        let id = UUID()
        let path = try Attachments.copy(source, id: id, into: folder)
        #expect(path.hasSuffix("\(id.uuidString).png"))
        #expect(FileManager.default.fileExists(atPath: path))
    }
}

@Suite struct ImageRequestTests {
    @Test func sendsTheImageAfterTheText() async throws {
        let transport = StubTransport.reply(#"{"items": [], "completed_item_ids": [], "question": null, "question_could_be_note": false}"#)
        let ai = ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: transport))
        _ = try await ai.interpret("", image: ImageInput(dataURL: "data:image/jpeg;base64,AAAA", recognizedText: "PAY BY 15/12"),
                                   openItems: [], now: at("2026-12-03T10:00"), timeZone: london)

        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(transport.requests.first?.httpBody))
        guard case .object(let fields) = body, case .array(let input) = fields["input"],
              case .object(let message) = input.first, case .array(let parts) = message["content"],
              parts.count == 2, case .object(let text) = parts[0], case .object(let image) = parts[1]
        else { Issue.record("Unexpected body \(body)"); return }
        #expect(text["type"] == "input_text")
        #expect(image == ["type": "input_image", "image_url": "data:image/jpeg;base64,AAAA"])
        guard case .string(let prompt) = text["text"] else { Issue.record("No text"); return }
        #expect(prompt.contains("(nothing typed, only the attached image)"))
        #expect(prompt.contains("<image_text>\nPAY BY 15/12\n</image_text>"))
    }

    @MainActor
    @Test func processesAPhotoCapture() async throws {
        let ticket = try renderTextImage("PENALTY CHARGE NOTICE\nPay 35 pounds by 15/12/2026")
        let transport = StubTransport.reply("""
        {"items": [{"type": "task", "title": "Pay parking ticket", "details": "£35 if paid by 15 Dec", "due": "2026-12-15", "remind_at": "2026-12-13T09:00",
          "entities": {"people": [], "phones": [], "emails": [], "urls": [], "places": [], "amounts": ["£35"]},
          "needs_clarification": false, "zero_context": false, "clarification_question": null, "confidence": 0.9}],
         "completed_item_ids": [], "question": null, "question_could_be_note": false}
        """)
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        let processor = CaptureProcessor(store: store, ai: ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: transport)))

        let outcome = try await processor.submit("", source: .image, attachmentPath: ticket.path, now: at("2026-12-03T10:00"), timeZone: london)
        guard case .processed(let result) = outcome else { Issue.record("Got \(outcome)"); return }
        #expect(result.added.map(\.title) == ["Pay parking ticket"])
        let capture = try #require(try store.capture(result.captureId))
        #expect(capture.source == .image && capture.attachmentPath == ticket.path)
        #expect(try store.photoPaths() == [result.captureId: ticket.path])
        let body = String(decoding: try #require(transport.requests.first?.httpBody), as: UTF8.self)
        #expect(body.contains("input_image"))
        #expect(body.localizedCaseInsensitiveContains("penalty charge notice"))
    }

    @MainActor
    @Test func failsAnEmptyCaptureWhosePhotoIsGone() async throws {
        let store = ParchiStore(container: try ParchiStore.makeContainer(inMemory: true))
        let processor = CaptureProcessor(store: store, ai: ParchiAI(client: OpenAIClient(configuration: OpenAIConfiguration(apiKey: "k"), transport: StubTransport.reply("{}"))))
        let outcome = try await processor.submit("", source: .image, attachmentPath: "/tmp/gone-\(UUID()).png", now: at("2026-12-03T10:00"), timeZone: london)
        guard case .failed = outcome else { Issue.record("Got \(outcome)"); return }
    }
}
