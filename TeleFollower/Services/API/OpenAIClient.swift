import Foundation

struct LLMAnnotatedScript: Codable {
    struct Sentence: Codable {
        var id: String
        var startChar: Int
        var endChar: Int
        var isAnchor: Bool
        var beatIndex: Int
        var groups: [Group]
    }

    struct Group: Codable {
        var id: String
        var kind: StructuralGroupKind
        var startChar: Int
        var endChar: Int
        var isOptional: Bool
        var items: [Item]
        var exitStartChar: Int?
        var exitEndChar: Int?
    }

    struct Item: Codable {
        var id: String
        var startChar: Int
        var endChar: Int
        var markerTokens: [String]
        var distinguishingTokens: [String]
        var isOptional: Bool
    }

    var sentences: [Sentence]
    var keyterms: [String]
}

final class OpenAIClient {
    private let apiKey: String
    private let httpClient: RetryingHTTPClient
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(apiKey: String, httpClient: RetryingHTTPClient = RetryingHTTPClient()) {
        self.apiKey = apiKey
        self.httpClient = httpClient
    }

    func preprocess(script: String, model: String) async throws -> LLMAnnotatedScript {
        let url = URL(string: "https://api.openai.com/v1/responses")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: responsesBody(script: script, model: model))

        let data = try await httpClient.data(for: request, retries: 2)
        let root = try decoder.decode(JSONValue.self, from: data)
        guard let text = firstOutputText(in: root) else { throw NetworkError.noOutputText }
        guard let payload = text.data(using: .utf8) else { throw NetworkError.malformedPayload("Model output was not UTF-8 JSON.") }
        return try decoder.decode(LLMAnnotatedScript.self, from: payload)
    }

    func embeddings(for texts: [String], model: String) async throws -> [[Double]] {
        guard !texts.isEmpty else { return [] }
        let url = URL(string: "https://api.openai.com/v1/embeddings")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(EmbeddingRequest(model: model, input: texts))
        let data = try await httpClient.data(for: request, retries: 3)
        let response = try decoder.decode(EmbeddingResponse.self, from: data)
        return response.data.sorted { $0.index < $1.index }.map(\.embedding)
    }

    private func responsesBody(script: String, model: String) -> [String: Any] {
        [
            "model": model,
            "input": [
                [
                    "role": "system",
                    "content": [
                        [
                            "type": "input_text",
                            "text": preprocessingSystemPrompt
                        ]
                    ]
                ],
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "input_text",
                            "text": script
                        ]
                    ]
                ]
            ],
            "text": [
                "format": [
                    "type": "json_schema",
                    "name": "script_structure",
                    "strict": true,
                    "schema": jsonSchema
                ]
            ]
        ]
    }

    private var preprocessingSystemPrompt: String {
        """
        You are a script-structure annotator for a macOS teleprompter that follows spoken delivery.
        Return only JSON matching the schema. All character offsets are zero-based UTF-16 offsets into the exact user script.
        Segment sentences robustly: handle em dashes, parenthetical asides, ellipses, fragments, and unconventional punctuation.
        Mark enumerations, parenthetical asides, repeated rhetorical patterns, and parallel constructions as groups.
        For every group item, include markerTokens such as repeated lead words and distinguishingTokens that uniquely identify the item.
        Distinguishing tokens must exclude repeated structural markers. Example: "through meditation, through psychedelics" has marker "through" and distinguishing tokens "meditation" and "psychedelics".
        Mark beat openers and return points as anchors. Extract up to 50 keyterms suitable for Deepgram Nova-3 keyterm prompting.
        """
    }

    private var jsonSchema: [String: Any] {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["sentences", "keyterms"],
            "properties": [
                "keyterms": [
                    "type": "array",
                    "items": ["type": "string"],
                    "maxItems": 50
                ],
                "sentences": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["id", "startChar", "endChar", "isAnchor", "beatIndex", "groups"],
                        "properties": [
                            "id": ["type": "string"],
                            "startChar": ["type": "integer"],
                            "endChar": ["type": "integer"],
                            "isAnchor": ["type": "boolean"],
                            "beatIndex": ["type": "integer"],
                            "groups": [
                                "type": "array",
                                "items": [
                                    "type": "object",
                                    "additionalProperties": false,
                                    "required": ["id", "kind", "startChar", "endChar", "isOptional", "items", "exitStartChar", "exitEndChar"],
                                    "properties": [
                                        "id": ["type": "string"],
                                        "kind": [
                                            "type": "string",
                                            "enum": StructuralGroupKind.allCases.map(\.rawValue)
                                        ],
                                        "startChar": ["type": "integer"],
                                        "endChar": ["type": "integer"],
                                        "isOptional": ["type": "boolean"],
                                        "exitStartChar": ["type": ["integer", "null"]],
                                        "exitEndChar": ["type": ["integer", "null"]],
                                        "items": [
                                            "type": "array",
                                            "items": [
                                                "type": "object",
                                                "additionalProperties": false,
                                                "required": ["id", "startChar", "endChar", "markerTokens", "distinguishingTokens", "isOptional"],
                                                "properties": [
                                                    "id": ["type": "string"],
                                                    "startChar": ["type": "integer"],
                                                    "endChar": ["type": "integer"],
                                                    "markerTokens": ["type": "array", "items": ["type": "string"]],
                                                    "distinguishingTokens": ["type": "array", "items": ["type": "string"]],
                                                    "isOptional": ["type": "boolean"]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
    }

    private func firstOutputText(in value: JSONValue) -> String? {
        switch value {
        case .string:
            return nil
        case .number, .bool, .null:
            return nil
        case .array(let values):
            for value in values {
                if let found = firstOutputText(in: value) { return found }
            }
            return nil
        case .object(let object):
            if let outputText = object["output_text"]?.string { return outputText }
            if let text = object["text"]?.string { return text }
            for value in object.values {
                if let found = firstOutputText(in: value) { return found }
            }
            return nil
        }
    }
}

private struct EmbeddingRequest: Codable {
    var model: String
    var input: [String]
}

private struct EmbeddingResponse: Codable {
    struct Item: Codable {
        var index: Int
        var embedding: [Double]
    }

    var data: [Item]
}
