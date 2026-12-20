import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
final class AIService: ObservableObject {
    private let settings: SettingsStore
    private let session: URLSession

    init(settings: SettingsStore) {
        self.settings = settings
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    var isAppleIntelligenceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    var activeProviderLabel: String {
        let key = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            return "OpenAI (\(settings.openAIModel))"
        }
        if isAppleIntelligenceAvailable {
            return "Apple Intelligence (On-Device)"
        }
        return "Not Configured (Add API Key in Settings)"
    }

    func query(prompt: String) async -> String {
        let cleanPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrompt.isEmpty else {
            return "Enter a prompt first."
        }

        let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            let model = settings.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return await queryOpenAI(prompt: cleanPrompt, apiKey: apiKey, model: model.isEmpty ? "gpt-4o-mini" : model)
        }

        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if SystemLanguageModel.default.isAvailable {
                do {
                    let lmSession = LanguageModelSession(
                        model: .default,
                        instructions: "You are a concise, helpful desktop widget assistant. Answer clearly in 1-3 short sentences."
                    )
                    let response = try await lmSession.respond(to: cleanPrompt)
                    return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                } catch {
                    return "On-device AI error: \(error.localizedDescription)"
                }
            }
        }
        #endif

        return "Add an OpenAI API key in Settings (or enable Apple Intelligence)."
    }

    private func queryOpenAI(prompt: String, apiKey: String, model: String) async -> String {
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else {
            return "Invalid API URL."
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": "You are a concise desktop widget assistant. Respond in 1-3 short sentences."],
                ["role": "user", "content": prompt]
            ],
            "max_tokens": 180
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return "Failed to encode request."
        }
        request.httpBody = body

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return "No server response."
            }
            guard (200...299).contains(http.statusCode) else {
                return "OpenAI error (HTTP \(http.statusCode)). Check your API key."
            }
            let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)
            let answer = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return answer?.isEmpty == false ? answer! : "Empty response."
        } catch {
            return "Network error: \(error.localizedDescription)"
        }
    }
}

private struct OpenAIResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}
