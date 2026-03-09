import Foundation

// MARK: - Deepgram API Response

struct DeepgramTranscriptionResponse: Decodable, Sendable {
    let results: DeepgramResults?

    struct DeepgramResults: Decodable, Sendable {
        let channels: [DeepgramChannel]?
    }

    struct DeepgramChannel: Decodable, Sendable {
        let alternatives: [DeepgramAlternative]?
    }

    struct DeepgramAlternative: Decodable, Sendable {
        let transcript: String
        let confidence: Double?
    }

    var text: String {
        results?.channels?.first?.alternatives?.first?.transcript ?? ""
    }

    var confidence: Double {
        results?.channels?.first?.alternatives?.first?.confidence ?? 1.0
    }
}

// MARK: - DeepgramAPIService

/// Stateless service for Deepgram pre-recorded audio transcription.
/// Uses POST with raw audio body. Free tier: $200 credit, no card required.
struct DeepgramAPIService: Sendable {

    private let baseURL: URL
    private let apiKey: String

    init(apiKey: String, baseURL: URL = URL(string: "https://api.deepgram.com/v1/listen")!) {
        self.apiKey = apiKey
        self.baseURL = baseURL
    }

    func transcribe(fileURL: URL) async throws -> DeepgramTranscriptionResponse {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw TranscriptionError.audioFileNotFound
        }

        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "model", value: "nova-2"),
            URLQueryItem(name: "smart_format", value: "true")
        ]
        guard let url = components.url else { throw NetworkError.encodingFailed }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("audio/m4a", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        request.httpBody = try Data(contentsOf: fileURL)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }

        switch httpResponse.statusCode {
        case 200...299:
            break
        case 429:
            throw TranscriptionError.rateLimited
        default:
            throw NetworkError.httpError(httpResponse.statusCode, data)
        }

        do {
            return try JSONDecoder().decode(DeepgramTranscriptionResponse.self, from: data)
        } catch {
            throw TranscriptionError.decodingFailed
        }
    }
}
