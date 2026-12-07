import Foundation

/// Sends an HTTP request. The real app uses `URLSessionTransport`; tests pass
/// a stub so they never touch the network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

public struct OpenAIConfiguration: Sendable {
    /// GPT-6 Luna, OpenAI's fastest and cheapest model, used while developing
    /// to keep token costs down. For the demo, switch to a stronger model such
    /// as `gpt-6.2-sol` or `gpt-6.2-astra`.
    public static let defaultModel = "gpt-6-luna"

    public var apiKey: String
    public var model: String
    /// How much the model reasons before answering. Extraction and short
    /// answers do well at "low". Allowed values depend on the model: GPT-6
    /// Luna also accepts "none"; GPT-6.2 Sol and Astra accept "low", "medium",
    /// "high", "xhigh" and "max".
    public var reasoningEffort: String
    public var endpoint: URL

    public init(
        apiKey: String,
        model: String = OpenAIConfiguration.defaultModel,
        reasoningEffort: String = "low",
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!
    ) {
        self.apiKey = apiKey
        self.model = model
        self.reasoningEffort = reasoningEffort
        self.endpoint = endpoint
    }
}

public enum AIError: Error, Equatable, Sendable {
    case missingAPIKey
    /// Couldn't reach the API (offline, DNS, timeout).
    case network(String)
    /// The API answered with an error status. `code` is OpenAI's error code
    /// (or type) when it gave one, e.g. "rate_limit_exceeded".
    case http(status: Int, code: String?, message: String)
    /// The model declined, or a content filter stopped the reply.
    case refusal(String?)
    /// The reply was cut off by the output token limit.
    case truncated
    /// The response had no text to read.
    case emptyResponse
    /// The text wasn't the JSON shape we asked for.
    case invalidOutput(String)

    /// Whether trying again later might work. The app keeps the capture
    /// queued for these, and marks it failed otherwise.
    public var isRetryable: Bool {
        switch self {
        case .network:
            return true
        case .http(let status, let code, _):
            if status == 429 {
                // A 429 is usually a rate limit, worth retrying. But an empty
                // balance or a spend limit also returns 429, and retrying
                // won't fix those.
                let billing = ["quota", "credit", "spend", "billing"]
                return !billing.contains { code?.contains($0) == true }
            }
            // 408 timeout, 409 conflict, 5xx server errors.
            return status == 408 || status == 409 || status >= 500
        case .missingAPIKey, .refusal, .truncated, .emptyResponse, .invalidOutput:
            return false
        }
    }
}

/// A minimal client for OpenAI's Responses API (`POST /v1/responses`),
/// talking HTTPS directly so the app needs no third-party package.
///
/// Every call uses structured output: we send a JSON schema with
/// `strict: true`, and the API guarantees the reply's text is JSON matching
/// it, so the app never parses free text.
public struct OpenAIClient: Sendable {
    public var configuration: OpenAIConfiguration
    private let transport: HTTPTransport

    public init(configuration: OpenAIConfiguration, transport: HTTPTransport = URLSessionTransport()) {
        self.configuration = configuration
        self.transport = transport
    }

    /// Sends one request and decodes the JSON reply into `Output`.
    /// - Parameters:
    ///   - instructions: Stable instructions (the system prompt). OpenAI caches
    ///     repeated request prefixes automatically, so keeping these identical
    ///     between calls makes them cheaper and faster.
    ///   - userText: The per-request part: current time, items, the input.
    ///   - schemaName: A short name for the schema, required by the API.
    ///   - schema: The JSON schema the reply must follow.
    public func structured<Output: Decodable>(
        instructions: String,
        userText: String,
        schemaName: String,
        schema: JSONValue,
        images: [String] = [],
        tools: [JSONValue] = [],
        as type: Output.Type,
        maxOutputTokens: Int = 25_000
    ) async throws -> Output {
        let request = try makeRequest(
            instructions: instructions, userText: userText, images: images, tools: tools, schemaName: schemaName,
            schema: schema, maxOutputTokens: maxOutputTokens
        )

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw AIError.network(error.localizedDescription)
        }

        guard (200..<300).contains(response.statusCode) else {
            let detail = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw AIError.http(
                status: response.statusCode,
                code: detail?.code ?? detail?.type,
                message: detail?.message ?? String(decoding: data, as: UTF8.self)
            )
        }

        let body: ResponseBody
        do {
            body = try JSONDecoder().decode(ResponseBody.self, from: data)
        } catch {
            throw AIError.invalidOutput("Unexpected response: \(error)")
        }

        // Check whether the reply finished before reading it: a cut-off or
        // filtered reply may not match the schema.
        if body.status == "incomplete" {
            switch body.incompleteDetails?.reason {
            case "content_filter":
                throw AIError.refusal("content_filter")
            default:
                throw AIError.truncated
            }
        }

        // `output` can hold reasoning items before the message, so look for
        // the message's content by type rather than taking the first item.
        let parts = body.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        if let refusal = parts.first(where: { $0.type == "refusal" }) {
            throw AIError.refusal(refusal.refusal)
        }
        guard let text = parts.first(where: { $0.type == "output_text" })?.text else {
            throw AIError.emptyResponse
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(Output.self, from: Data(text.utf8))
        } catch {
            throw AIError.invalidOutput("\(error)")
        }
    }

    func makeRequest(
        instructions: String, userText: String, images: [String] = [], tools: [JSONValue] = [], schemaName: String,
        schema: JSONValue, maxOutputTokens: Int
    ) throws -> URLRequest {
        guard !configuration.apiKey.isEmpty else { throw AIError.missingAPIKey }

        // Plain text is sent as a string. With images, the message becomes a
        // list of parts: the text, then each image as a data URL.
        let content: JSONValue = images.isEmpty
            ? .string(userText)
            : .array([["type": "input_text", "text": .string(userText)]]
                + images.map { ["type": "input_image", "image_url": .string($0)] })

        var body: [String: JSONValue] = [
            "model": .string(configuration.model),
            "instructions": .string(instructions),
            "input": [
                ["role": "user", "content": content],
            ],
            "text": [
                "format": [
                    "type": "json_schema",
                    "name": .string(schemaName),
                    "schema": schema,
                    "strict": true,
                ],
            ],
            "reasoning": ["effort": .string(configuration.reasoningEffort)],
            "max_output_tokens": .number(Double(maxOutputTokens)),
            // OpenAI keeps responses for 30 days unless told not to. These are
            // personal notes, and we never need the stored copy.
            "store": false,
        ]
        if !tools.isEmpty {
            // Tools the model may use while answering, e.g. OpenAI's own
            // web search, which runs on OpenAI's side.
            body["tools"] = .array(tools)
        }

        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "authorization")

        let encoder = JSONEncoder()
        // Sorted keys keep the request bytes identical between calls, which
        // helps prompt caching.
        encoder.outputFormatting = [.sortedKeys]
        request.httpBody = try encoder.encode(JSONValue.object(body))
        return request
    }
}

// MARK: - Response shapes (only the fields we read)

private struct ResponseBody: Decodable {
    struct OutputItem: Decodable {
        let type: String
        let content: [ContentPart]?
    }

    struct ContentPart: Decodable {
        let type: String
        let text: String?
        let refusal: String?
    }

    struct IncompleteDetails: Decodable {
        let reason: String?
    }

    let status: String?
    let incompleteDetails: IncompleteDetails?
    let output: [OutputItem]

    enum CodingKeys: String, CodingKey {
        case status
        case incompleteDetails = "incomplete_details"
        case output
    }
}

private struct ErrorBody: Decodable {
    struct Detail: Decodable {
        let message: String?
        let type: String?
        let code: String?
    }

    let error: Detail
}
