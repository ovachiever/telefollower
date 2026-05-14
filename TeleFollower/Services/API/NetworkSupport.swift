import Foundation

enum NetworkError: LocalizedError {
    case missingCredential(String)
    case invalidResponse
    case httpStatus(Int, String)
    case noOutputText
    case malformedPayload(String)

    var errorDescription: String? {
        switch self {
        case .missingCredential(let key):
            return "Missing credential: \(key)"
        case .invalidResponse:
            return "The server returned a non-HTTP response."
        case .httpStatus(let status, let body):
            return "HTTP \(status): \(body)"
        case .noOutputText:
            return "The model response did not contain output text."
        case .malformedPayload(let message):
            return message
        }
    }
}

final class RetryingHTTPClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func data(for request: URLRequest, retries: Int = 3) async throws -> Data {
        var attempt = 0
        var lastError: Error?
        while attempt <= retries {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
                if (200..<300).contains(http.statusCode) {
                    return data
                }
                let body = String(data: data, encoding: .utf8) ?? ""
                if http.statusCode == 429 || http.statusCode >= 500 {
                    throw NetworkError.httpStatus(http.statusCode, body)
                }
                throw NetworkError.httpStatus(http.statusCode, body)
            } catch {
                lastError = error
                if attempt == retries { break }
                let delay = min(8.0, pow(2.0, Double(attempt)) * 0.5)
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            }
        }
        throw lastError ?? NetworkError.invalidResponse
    }
}

enum JSONValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    var object: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}
