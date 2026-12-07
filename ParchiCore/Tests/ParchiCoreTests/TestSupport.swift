import Foundation
import Synchronization
@testable import ParchiCore

let london = TimeZone(identifier: "Europe/London")!

/// A moment given as London wall time, e.g. `at("2026-12-03T10:15")`.
func at(_ local: String, _ timeZone: TimeZone = london) -> Date {
    LocalDateTime.parse(local, in: timeZone)!.date
}

func makeItem(
    title: String = "Thing",
    type: ItemType = .task,
    createdAt: Date = at("2026-12-01T09:00"),
    due: String? = nil,
    remindAt: String? = nil,
    needsClarification: Bool = false,
    zeroContext: Bool = false,
    timesAsked: Int = 0,
    lastAskedAt: Date? = nil,
    label: String? = nil,
    state: ItemState = .open
) -> Item {
    let parsedDue = due.flatMap { LocalDateTime.parse($0, in: london) }
    return Item(
        captureId: UUID(), createdAt: createdAt, type: type, title: title,
        dueDate: parsedDue?.date, dueHasTime: parsedDue?.hasTime ?? false,
        remindAt: remindAt.map { at($0) }, timeZone: london.identifier,
        label: label, needsClarification: needsClarification, zeroContext: zeroContext,
        clarificationQuestion: needsClarification ? "What is \(title)?" : nil,
        timesAsked: timesAsked, lastAskedAt: lastAskedAt, state: state
    )
}

/// Stands in for the network: records requests and returns a canned reply.
final class StubTransport: HTTPTransport {
    enum Reply: Sendable {
        case response(status: Int, body: String)
        case failure(URLError.Code)
    }

    private let replies: [Reply]
    private let recorded = Mutex<[URLRequest]>([])

    init(_ reply: Reply) {
        self.replies = [reply]
    }

    /// Returns the replies in order, one per request; the last one repeats.
    init(sequence: [Reply]) {
        self.replies = sequence
    }

    var requests: [URLRequest] { recorded.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = recorded.withLock { list in
            list.append(request)
            return list.count - 1
        }
        switch replies[min(index, replies.count - 1)] {
        case .failure(let code):
            throw URLError(code)
        case .response(let status, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    /// A completed Responses API reply whose output text is `json`, after a
    /// reasoning item like real reasoning models return.
    static func reply(_ json: String) -> StubTransport {
        StubTransport(ok(json))
    }

    /// The `Reply` form of `reply(_:)`, for building a sequence.
    static func ok(_ json: String) -> Reply {
        let text = String(data: try! JSONEncoder().encode(json), encoding: .utf8)!
        return .response(status: 200, body: """
        {"id": "resp_1", "object": "response", "status": "completed", "model": "gpt-6.2-sol",
         "incomplete_details": null,
         "output": [
           {"id": "rs_1", "type": "reasoning", "summary": []},
           {"id": "msg_1", "type": "message", "role": "assistant", "status": "completed",
            "content": [{"type": "output_text", "text": \(text), "annotations": []}]}
         ],
         "usage": {"input_tokens": 10, "output_tokens": 10, "output_tokens_details": {"reasoning_tokens": 4}}}
        """)
    }
}
