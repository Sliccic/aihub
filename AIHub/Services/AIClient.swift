import Foundation

enum AIClientError: LocalizedError {
    case invalidURL
    case missingAPIKey
    case httpError(Int, String)
    case decodingError(String)

    var statusCode: Int {
        switch self {
        case .httpError(let code, _): return code
        default: return 0
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "端点地址格式无效"
        case .missingAPIKey:
            return "请先在「密钥」页面添加并启用 API Key"
        case .httpError(let code, let message):
            return "请求失败 (HTTP \(code))：\(message)"
        case .decodingError(let message):
            return "响应解析失败：\(message)"
        }
    }
}

struct StreamChunk {
    var contentDelta: String = ""
    var reasoningDelta: String = ""
}

enum AIClient {
    static func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix("/v1") {
            trimmed = String(trimmed.dropLast(3))
        }
        return trimmed
    }

    static func fetchModels(baseURL: String, apiKey: String) async throws -> (models: [String], latencyMs: Int) {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw AIClientError.missingAPIKey }

        let base = normalizedBaseURL(baseURL)
        guard let url = URL(string: "\(base)/v1/models") else {
            throw AIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))

        guard let http = response as? HTTPURLResponse else {
            throw AIClientError.httpError(0, "无效的服务器响应")
        }

        guard (200...299).contains(http.statusCode) else {
            let msg = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw AIClientError.httpError(http.statusCode, msg)
        }

        struct ModelsResponse: Decodable {
            struct ModelItem: Decodable {
                let id: String
            }
            let data: [ModelItem]?
        }

        do {
            let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
            let ids = (decoded.data ?? []).map(\.id).sorted()
            return (ids, latencyMs)
        } catch {
            throw AIClientError.decodingError(error.localizedDescription)
        }
    }

    static func pingModel(baseURL: String, apiKey: String, model: String) async throws -> Int {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw AIClientError.missingAPIKey }

        let base = normalizedBaseURL(baseURL)
        guard let url = URL(string: "\(base)/v1/chat/completions") else {
            throw AIClientError.invalidURL
        }

        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "hi"]],
            "max_tokens": 1,
            "stream": false
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))

        guard let http = response as? HTTPURLResponse else {
            throw AIClientError.httpError(0, "无效的服务器响应")
        }

        guard (200...299).contains(http.statusCode) else {
            let msg = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw AIClientError.httpError(http.statusCode, msg)
        }

        return latencyMs
    }

    static func streamChat(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        history: [ChatMessage],
        temperature: Double
    ) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanKey.isEmpty else {
                        throw AIClientError.missingAPIKey
                    }

                    let base = normalizedBaseURL(baseURL)
                    guard let url = URL(string: "\(base)/v1/chat/completions") else {
                        throw AIClientError.invalidURL
                    }

                    var payloadMessages: [[String: String]] = []
                    let trimmedSystem = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedSystem.isEmpty {
                        payloadMessages.append(["role": "system", "content": trimmedSystem])
                    }

                    for msg in history where !msg.isError {
                        payloadMessages.append([
                            "role": msg.role.rawValue,
                            "content": msg.content
                        ])
                    }

                    let body: [String: Any] = [
                        "model": model,
                        "messages": payloadMessages,
                        "temperature": temperature,
                        "stream": true
                    ]

                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 120
                    request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIClientError.httpError(0, "无效的服务器响应")
                    }

                    if !(200...299).contains(http.statusCode) {
                        var errorData = Data()
                        for try await byte in bytes {
                            errorData.append(byte)
                            if errorData.count > 8192 { break }
                        }
                        let msg = extractErrorMessage(from: errorData) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
                        throw AIClientError.httpError(http.statusCode, msg)
                    }

                    var nonStreamLines: [String] = []

                    for try await rawLine in bytes.lines {
                        try Task.checkCancellation()
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        if line.isEmpty { continue }

                        if line.hasPrefix("data:") {
                            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                            if payload == "[DONE]" { break }

                            if let chunk = parseSSEPayload(payload) {
                                continuation.yield(chunk)
                            }
                        } else {
                            nonStreamLines.append(line)
                        }
                    }

                    if !nonStreamLines.isEmpty {
                        let joined = nonStreamLines.joined(separator: "\n")
                        if let data = joined.data(using: .utf8),
                           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                            if let choices = json["choices"] as? [[String: Any]],
                               let first = choices.first,
                               let message = first["message"] as? [String: Any],
                               let content = message["content"] as? String {
                                continuation.yield(StreamChunk(contentDelta: content, reasoningDelta: ""))
                            } else if let errorObj = json["error"] as? [String: Any],
                                      let errMsg = errorObj["message"] as? String {
                                throw AIClientError.httpError(http.statusCode, errMsg)
                            }
                        }
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func parseSSEPayload(_ payload: String) -> StreamChunk? {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first else {
            return nil
        }

        let delta = first["delta"] as? [String: Any] ?? [:]
        let contentDelta = delta["content"] as? String ?? ""
        let reasoningDelta = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String) ?? ""

        if contentDelta.isEmpty && reasoningDelta.isEmpty {
            return nil
        }
        return StreamChunk(contentDelta: contentDelta, reasoningDelta: reasoningDelta)
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorDict = json["error"] as? [String: Any],
               let message = errorDict["message"] as? String, !message.isEmpty {
                return message
            }
            if let message = json["message"] as? String, !message.isEmpty {
                return message
            }
        }
        if let raw = String(data: data, encoding: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(raw.prefix(240))
        }
        return nil
    }
}
