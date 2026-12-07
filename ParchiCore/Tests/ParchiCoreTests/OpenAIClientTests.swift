import Foundation
import Testing
@testable import ParchiCore

private struct Echo: Decodable, Equatable {
    var someValue: String
}

private let echoSchema = JSONSchema.object(["some_value": JSONSchema.string()])

private func client(_ transport: StubTransport, key: String = "test-key") -> OpenAIClient {
    OpenAIClient(configuration: OpenAIConfiguration(apiKey: key), transport: transport)
}

private func ask(_ client: OpenAIClient) async throws -> Echo {
    try await client.structured(instructions: "sys", userText: "user", schemaName: "echo", schema: echoSchema, as: Echo.self)
}

private func body(of request: URLRequest) throws -> [String: JSONValue] {
    guard case .object(let fields) = try JSONDecoder().decode(JSONValue.self, from: request.httpBody!) else {
        throw CocoaError(.coderReadCorrupt)
    }
    return fields
}

@Suite struct OpenAIClientTests {
    @Test func sendsTheRequestShape() async throws {
        let transport = StubTransport.reply(#"{"some_value": "hi"}"#)
        _ = try await ask(client(transport))

        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer test-key")
        #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")

        let fields = try body(of: request)
        #expect(fields["model"] == "gpt-6-luna")
        #expect(fields["instructions"] == "sys")
        #expect(fields["input"] == [["role": "user", "content": "user"]])
        #expect(fields["text"] == ["format": ["type": "json_schema", "name": "echo", "schema": echoSchema, "strict": true]])
        #expect(fields["reasoning"] == ["effort": "low"])
        #expect(fields["max_output_tokens"] == 25_000)
        #expect(fields["store"] == false)
        #expect(fields["temperature"] == nil)
    }

    @Test func readsTheTextAfterAReasoningItem() async throws {
        #expect(try await ask(client(.reply(#"{"some_value": "hi"}"#))) == Echo(someValue: "hi"))
    }

    @Test func failsWithoutAnAPIKeyBeforeSending() async {
        let transport = StubTransport.reply("{}")
        await #expect(throws: AIError.missingAPIKey) { try await ask(client(transport, key: "")) }
        #expect(transport.requests.isEmpty)
    }

    @Test func reportsARefusal() async {
        let transport = StubTransport(.response(status: 200, body: """
        {"status": "completed", "output": [{"type": "message", "role": "assistant",
          "content": [{"type": "refusal", "refusal": "I can't help with that."}]}]}
        """))
        await #expect(throws: AIError.refusal("I can't help with that.")) { try await ask(client(transport)) }
    }

    @Test func reportsAContentFilterStop() async {
        let transport = StubTransport(.response(status: 200, body: """
        {"status": "incomplete", "incomplete_details": {"reason": "content_filter"}, "output": []}
        """))
        await #expect(throws: AIError.refusal("content_filter")) { try await ask(client(transport)) }
    }

    @Test func reportsATruncatedReply() async {
        let transport = StubTransport(.response(status: 200, body: """
        {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"},
         "output": [{"type": "message", "content": [{"type": "output_text", "text": "{\\"some_va"}]}]}
        """))
        await #expect(throws: AIError.truncated) { try await ask(client(transport)) }
    }

    @Test func reportsOutputThatDoesNotMatch() async throws {
        let error = await #expect(throws: AIError.self) { try await ask(client(.reply(#"{"other": 1}"#))) }
        guard case .invalidOutput = error else { Issue.record("Expected invalidOutput, got \(String(describing: error))"); return }
    }

    @Test func reportsAMissingMessage() async {
        let transport = StubTransport(.response(status: 200, body: """
        {"status": "completed", "output": [{"type": "reasoning", "summary": []}]}
        """))
        await #expect(throws: AIError.emptyResponse) { try await ask(client(transport)) }
    }

    @Test func readsAPIErrors() async {
        let transport = StubTransport(.response(status: 429, body: """
        {"error": {"message": "Rate limit reached", "type": "requests", "param": null, "code": "rate_limit_exceeded"}}
        """))
        let expected = AIError.http(status: 429, code: "rate_limit_exceeded", message: "Rate limit reached")
        await #expect(throws: expected) { try await ask(client(transport)) }
    }

    @Test func fallsBackToTheErrorTypeAndRawBody() async {
        let typed = StubTransport(.response(status: 400, body: #"{"error": {"message": "Bad", "type": "invalid_request_error"}}"#))
        await #expect(throws: AIError.http(status: 400, code: "invalid_request_error", message: "Bad")) { try await ask(client(typed)) }

        let raw = StubTransport(.response(status: 502, body: "Bad Gateway"))
        await #expect(throws: AIError.http(status: 502, code: nil, message: "Bad Gateway")) { try await ask(client(raw)) }
    }

    @Test func wrapsNetworkFailures() async throws {
        let error = await #expect(throws: AIError.self) { try await ask(client(StubTransport(.failure(.notConnectedToInternet)))) }
        #expect(error?.isRetryable == true)
    }

    @Test(arguments: [
        (AIError.network("offline"), true),
        (.http(status: 429, code: "rate_limit_exceeded", message: ""), true),
        (.http(status: 429, code: nil, message: ""), true),
        (.http(status: 429, code: "insufficient_quota", message: ""), false),
        (.http(status: 429, code: "credit_balance_exhausted", message: ""), false),
        (.http(status: 500, code: nil, message: ""), true),
        (.http(status: 503, code: "server_is_overloaded", message: ""), true),
        (.http(status: 408, code: nil, message: ""), true),
        (.http(status: 400, code: nil, message: ""), false),
        (.http(status: 401, code: nil, message: ""), false),
        (.http(status: 403, code: nil, message: ""), false),
        (.refusal(nil), false),
        (.truncated, false),
        (.invalidOutput(""), false),
        (.missingAPIKey, false),
    ])
    func knowsWhatIsRetryable(_ error: AIError, _ retryable: Bool) {
        #expect(error.isRetryable == retryable)
    }
}
