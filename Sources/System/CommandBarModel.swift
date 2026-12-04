// SPDX-License-Identifier: GPL-3.0-or-later
// The command bar's language models (4 Dec 2026), both on this Mac and nothing else: Apple's own on-device model through
// FoundationModels when this Mac has it on, and Ollama on 127.0.0.1 when it is running. The request and the list of
// tools go to one of them and a reply comes back; the reply is only ever checked and used by CommandBarLogic. Nothing
// here runs on main: callers start it from a detached task with a deadline. Request text is never logged.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

nonisolated public enum CommandModelBackend: Equatable, Sendable {
    case apple
    case ollama(model: String)

    /// For the log: which kind, never a request.
    var logName: String {
        switch self {
        case .apple: return "Apple's on-device model"
        case .ollama(let model): return "Ollama \(model)"
        }
    }
}

nonisolated public enum CommandModelError: Error, Equatable, Sendable {
    case noModel
    case timedOut
    case failed(String)
}

nonisolated public enum CommandModel {
    /// Fixed: the model server is only ever on this Mac.
    static let ollama = URL(string: "http://127.0.0.1:11434")!
    /// First load of a large model into memory can take this long; after it, a reply takes seconds.
    public static let deadline: TimeInterval = 45
    /// `defaults write com.turnover.reader waypointCommandBarOllamaModel <name>` picks the Ollama model.
    static let ollamaPreferenceKey = "waypointCommandBarOllamaModel"

    /// Asks the first model there is: Apple's, then Ollama's (also when Apple's fails). Throws `noModel` when there is
    /// none, `timedOut` after the deadline, and cancellation when the task is cancelled (Escape).
    public static func reply(system: String, user: String) async throws -> (text: String, backend: CommandModelBackend) {
        try await withDeadline(deadline) {
            var failure: Error?
            if appleAvailable {
                do { return (try await askApple(system: system, user: user), .apple) }
                catch is CancellationError { throw CancellationError() }
                catch { failure = error }
            }
            try Task.checkCancellation()
            let preferred = UserDefaults.standard.string(forKey: ollamaPreferenceKey)
            if let model = CommandBarLogic.chooseOllamaModel(installed: await ollamaModels(), preferred: preferred) {
                return (try await askOllama(model: model, system: system, user: user), .ollama(model: model))
            }
            if let failure { throw CommandModelError.failed(String(describing: type(of: failure))) }
            throw CommandModelError.noModel
        }
    }

    /// Whether any model could answer now, for saying so before there is a request to spend time on.
    public static func isAvailable() async -> Bool {
        if appleAvailable { return true }
        return !(await ollamaModels()).isEmpty
    }

    static func withDeadline<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw CommandModelError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CommandModelError.timedOut }
            return first
        }
    }

    // MARK: Apple's model

    static var appleAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Held to the plan's shape by the model's own guided generation: the tool is one of the known names, so a
    /// reply that names another cannot come back (the names are checked again in CommandBarLogic.validate).
    static func askApple(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let step = DynamicGenerationSchema(name: "Step", properties: [
                .init(name: "tool", schema: DynamicGenerationSchema(name: "Tool", anyOf: CommandBarLogic.toolNames)),
                .init(name: "name", schema: DynamicGenerationSchema(type: String.self)),
            ])
            let root = DynamicGenerationSchema(name: "Plan", properties: [
                .init(name: "steps", schema: DynamicGenerationSchema(arrayOf: step, minimumElements: 0, maximumElements: CommandBarLogic.maxSteps)),
                .init(name: "cannot", schema: DynamicGenerationSchema(type: String.self), isOptional: true),
            ])
            let schema = try GenerationSchema(root: root, dependencies: [])
            let session = LanguageModelSession(instructions: system)
            let response = try await session.respond(to: user, schema: schema, options: GenerationOptions(temperature: 0))
            return response.content.jsonString
        }
        #endif
        throw CommandModelError.noModel
    }

    // MARK: Ollama

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = deadline
        c.waitsForConnectivity = false
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c)
    }()

    /// What is installed, when Ollama is running; nothing when it is not (the connection is refused at once).
    static func ollamaModels() async -> [(name: String, size: Int64)] {
        var request = URLRequest(url: ollama.appendingPathComponent("api/tags"))
        request.timeoutInterval = 1.5
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { m in
            guard let name = m["name"] as? String else { return nil }
            return (name, (m["size"] as? NSNumber)?.int64Value ?? 0)
        }
    }

    static func askOllama(model: String, system: String, user: String) async throws -> String {
        var request = URLRequest(url: ollama.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = deadline
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "format": CommandBarLogic.replySchema,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "options": ["temperature": 0, "num_predict": 400, "num_ctx": 4096],
            "keep_alive": "10m",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CommandModelError.failed("Ollama answered with an error") }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let message = object["message"] as? [String: Any], let content = message["content"] as? String else {
            throw CommandModelError.failed("Ollama's answer was not understood")
        }
        return content
    }
}
