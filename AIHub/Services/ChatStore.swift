import Foundation
import SwiftUI

@MainActor
final class ChatStore: ObservableObject {
    @Published var sessions: [ChatSession] = []
    @Published var activeSessionID: UUID?
    @Published var profiles: [APIKeyProfile] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var isStreaming: Bool = false
    @Published var isFetchingModels: Bool = false
    @Published var modelError: String?

    private var streamTask: Task<Void, Never>?

    private var docsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var sessionsURL: URL { docsDirectory.appendingPathComponent("sessions.json") }
    private var profilesURL: URL { docsDirectory.appendingPathComponent("profiles.json") }
    private var settingsURL: URL { docsDirectory.appendingPathComponent("settings.json") }

    init() {
        loadAll()
        if sessions.isEmpty {
            let initial = ChatSession(model: settings.defaultModel)
            sessions = [initial]
            activeSessionID = initial.id
            saveSessions()
        } else if activeSessionID == nil || !sessions.contains(where: { $0.id == activeSessionID }) {
            activeSessionID = sessions.first?.id
        }
    }

    var activeSession: ChatSession? {
        guard let id = activeSessionID else { return sessions.first }
        return sessions.first(where: { $0.id == id }) ?? sessions.first
    }

    var activeProfile: APIKeyProfile? {
        guard let id = settings.activeProfileID else { return profiles.first }
        return profiles.first(where: { $0.id == id }) ?? profiles.first
    }

    var activeAPIKey: String? {
        guard let profile = activeProfile else { return nil }
        return KeychainStore.load(for: profile.id)
    }

    var activeBaseURL: String {
        activeProfile?.baseURL ?? settings.endpoints.first?.baseURL ?? "https://aihub.dog"
    }

    // MARK: - Sessions

    func createNewSession() {
        stopGenerating()
        let session = ChatSession(model: activeSession?.model ?? settings.defaultModel)
        sessions.insert(session, at: 0)
        activeSessionID = session.id
        saveSessions()
    }

    func selectSession(_ id: UUID) {
        stopGenerating()
        activeSessionID = id
    }

    func deleteSession(_ id: UUID) {
        if activeSessionID == id {
            stopGenerating()
        }
        sessions.removeAll { $0.id == id }
        if sessions.isEmpty {
            let fresh = ChatSession(model: settings.defaultModel)
            sessions = [fresh]
            activeSessionID = fresh.id
        } else if activeSessionID == id {
            activeSessionID = sessions.first?.id
        }
        saveSessions()
    }

    func clearCurrentSession() {
        guard let idx = currentSessionIndex() else { return }
        stopGenerating()
        sessions[idx].messages.removeAll()
        sessions[idx].title = "新对话"
        sessions[idx].updatedAt = Date()
        saveSessions()
    }

    func updateCurrentModel(_ model: String) {
        guard let idx = currentSessionIndex() else { return }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sessions[idx].model = trimmed
        settings.defaultModel = trimmed
        saveSessions()
        saveSettings()
    }

    func updateCurrentSystemPrompt(_ prompt: String) {
        guard let idx = currentSessionIndex() else { return }
        sessions[idx].systemPrompt = prompt
        saveSessions()
    }

    // MARK: - Messaging & Streaming

    func sendMessage(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        guard let idx = currentSessionIndex() else { return }

        let userMsg = ChatMessage(role: .user, content: text)
        sessions[idx].messages.append(userMsg)
        if sessions[idx].messages.count == 1 || sessions[idx].title == "新对话" {
            sessions[idx].title = String(text.prefix(24))
        }
        sessions[idx].updatedAt = Date()
        saveSessions()

        startStreaming(forSessionAt: idx)
    }

    func regenerateLastResponse() {
        guard !isStreaming, let idx = currentSessionIndex() else { return }
        while let last = sessions[idx].messages.last, last.role == .assistant {
            sessions[idx].messages.removeLast()
        }
        guard sessions[idx].messages.contains(where: { $0.role == .user }) else { return }
        saveSessions()
        startStreaming(forSessionAt: idx)
    }

    func stopGenerating() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        saveSessions()
    }

    private func startStreaming(forSessionAt idx: Int) {
        let sessionID = sessions[idx].id
        let model = sessions[idx].model
        let systemPrompt = sessions[idx].systemPrompt
        let maxCount = max(2, settings.maxContextMessages)
        let historySlice = Array(sessions[idx].messages.suffix(maxCount))
        let baseURL = activeBaseURL
        let apiKey = activeAPIKey ?? ""
        let temperature = settings.temperature

        let assistantMsg = ChatMessage(role: .assistant, content: "", reasoning: nil, model: model)
        sessions[idx].messages.append(assistantMsg)
        let assistantID = assistantMsg.id

        isStreaming = true

        streamTask = Task {
            do {
                let stream = AIClient.streamChat(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    history: historySlice,
                    temperature: temperature
                )

                for try await chunk in stream {
                    guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
                          let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == assistantID }) else {
                        break
                    }
                    if !chunk.reasoningDelta.isEmpty {
                        let existing = sessions[sIdx].messages[mIdx].reasoning ?? ""
                        sessions[sIdx].messages[mIdx].reasoning = existing + chunk.reasoningDelta
                    }
                    if !chunk.contentDelta.isEmpty {
                        sessions[sIdx].messages[mIdx].content += chunk.contentDelta
                    }
                    sessions[sIdx].updatedAt = Date()
                }
            } catch {
                if let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
                   let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == assistantID }) {
                    if sessions[sIdx].messages[mIdx].content.isEmpty {
                        sessions[sIdx].messages[mIdx].content = error.localizedDescription
                        sessions[sIdx].messages[mIdx].isError = true
                    } else {
                        sessions[sIdx].messages[mIdx].content += "\n\n[错误] \(error.localizedDescription)"
                    }
                }
            }

            if let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
               let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == assistantID }),
               sessions[sIdx].messages[mIdx].content.isEmpty,
               (sessions[sIdx].messages[mIdx].reasoning ?? "").isEmpty {
                sessions[sIdx].messages.remove(at: mIdx)
            }

            isStreaming = false
            streamTask = nil
            saveSessions()
        }
    }

    private func currentSessionIndex() -> Int? {
        if let id = activeSessionID, let idx = sessions.firstIndex(where: { $0.id == id }) {
            return idx
        }
        return sessions.isEmpty ? nil : 0
    }

    // MARK: - API Keys & Models

    func addProfile(name: String, baseURL: String, rawKey: String) {
        let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty, !cleanURL.isEmpty else { return }

        let id = UUID()
        KeychainStore.save(secret: cleanKey, for: id)

        let profile = APIKeyProfile(
            id: id,
            name: cleanName.isEmpty ? "AIHub Key" : cleanName,
            baseURL: cleanURL,
            maskedKey: APIKeyProfile.mask(cleanKey)
        )
        profiles.insert(profile, at: 0)
        settings.activeProfileID = profile.id
        saveProfiles()
        saveSettings()
    }

    func selectProfile(_ id: UUID) {
        settings.activeProfileID = id
        saveSettings()
    }

    func deleteProfile(_ id: UUID) {
        KeychainStore.delete(for: id)
        profiles.removeAll { $0.id == id }
        if settings.activeProfileID == id {
            settings.activeProfileID = profiles.first?.id
        }
        saveProfiles()
        saveSettings()
    }

    func addEndpoint(name: String, url: String) {
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        settings.endpoints.append(EndpointPreset(name: cleanName.isEmpty ? cleanURL : cleanName, baseURL: cleanURL))
        saveSettings()
    }

    func refreshModels() async -> [String] {
        isFetchingModels = true
        modelError = nil
        defer { isFetchingModels = false }

        do {
            let models = try await AIClient.fetchModels(baseURL: activeBaseURL, apiKey: activeAPIKey ?? "")
            settings.cachedModels = models
            saveSettings()
            return models
        } catch {
            modelError = error.localizedDescription
            return []
        }
    }

    // MARK: - Persistence

    private func loadAll() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: sessionsURL),
           let decoded = try? decoder.decode([ChatSession].self, from: data) {
            sessions = decoded
        }
        if let data = try? Data(contentsOf: profilesURL),
           let decoded = try? decoder.decode([APIKeyProfile].self, from: data) {
            profiles = decoded
        }
        if let data = try? Data(contentsOf: settingsURL),
           let decoded = try? decoder.decode(AppSettings.self, from: data) {
            settings = decoded
        }
        if settings.endpoints.isEmpty {
            settings.endpoints = EndpointPreset.defaults
        }
    }

    func saveSessions() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: sessionsURL, options: .atomic)
        }
    }

    func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            try? data.write(to: profilesURL, options: .atomic)
        }
    }

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsURL, options: .atomic)
        }
    }
}
