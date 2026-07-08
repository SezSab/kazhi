import Foundation

struct SonioxToken {
    let text: String
    let isFinal: Bool
    let language: String?
    let translationStatus: String?
    let speaker: String?
    let sourceLanguage: String?

    /// Контролни tokens като <end>/<fin> не са текст за вкарване.
    var isControl: Bool { text.hasPrefix("<") && text.hasSuffix(">") }
}

struct SonioxUpdate {
    let newFinalTokens: [SonioxToken]
    let nonFinalTokens: [SonioxToken]
    let finished: Bool
    let detectedLanguage: String?
}

/// Realtime WebSocket клиент за Soniox STT.
/// Семантика на отговорите: final tokens идват веднъж (append),
/// non-final се преизпращат целите всеки път (replace).
final class SonioxClient: NSObject, URLSessionWebSocketDelegate {
    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var closed = false

    var onUpdate: ((SonioxUpdate) -> Void)?
    var onError: ((String) -> Void)?

    func connect(url: String, config: [String: Any]) {
        guard let wsURL = URL(string: url) else {
            onError?("Невалиден WebSocket URL")
            return
        }
        closed = false
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.webSocketTask(with: wsURL)
        self.task = task
        task.resume()

        guard let cfgData = try? JSONSerialization.data(withJSONObject: config),
              let cfgString = String(data: cfgData, encoding: .utf8) else {
            onError?("Не мога да сериализирам config")
            return
        }
        task.send(.string(cfgString)) { [weak self] error in
            if let error { self?.fail("Config send: \(error.localizedDescription)") }
        }
        receiveLoop()
    }

    func sendAudio(_ data: Data) {
        guard let task, !closed, !data.isEmpty else { return }
        task.send(.data(data)) { [weak self] error in
            if let error { self?.fail("Audio send: \(error.localizedDescription)") }
        }
    }

    /// Сигнализира край на аудио потока — сървърът финализира и праща finished.
    func endStream() {
        guard let task, !closed else { return }
        task.send(.string("")) { _ in }
    }

    func close() {
        closed = true
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    private func fail(_ message: String) {
        guard !closed else { return }
        closed = true
        onError?(message)
    }

    private func receiveLoop() {
        task?.receive { [weak self] result in
            guard let self, !self.closed else { return }
            switch result {
            case .failure(let error):
                self.fail(error.localizedDescription)
            case .success(let message):
                if case .string(let text) = message, let data = text.data(using: .utf8) {
                    self.handle(data)
                }
                self.receiveLoop()
            }
        }
    }

    private func handle(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        if let code = obj["error_code"] {
            let msg = obj["error_message"] as? String ?? "unknown"
            fail("Soniox error \(code): \(msg)")
            return
        }

        var newFinal: [SonioxToken] = []
        var nonFinal: [SonioxToken] = []
        var detectedLanguage: String?

        for t in (obj["tokens"] as? [[String: Any]]) ?? [] {
            guard let text = t["text"] as? String, !text.isEmpty else { continue }
            let token = SonioxToken(
                text: text,
                isFinal: t["is_final"] as? Bool ?? false,
                language: t["language"] as? String,
                translationStatus: t["translation_status"] as? String,
                speaker: (t["speaker"] as? String) ?? (t["speaker"] as? Int).map(String.init),
                sourceLanguage: t["source_language"] as? String
            )
            if let lang = token.language { detectedLanguage = lang }
            if token.isFinal { newFinal.append(token) } else { nonFinal.append(token) }
        }

        let finished = obj["finished"] as? Bool ?? false
        onUpdate?(SonioxUpdate(
            newFinalTokens: newFinal,
            nonFinalTokens: nonFinal,
            finished: finished,
            detectedLanguage: detectedLanguage
        ))
        if finished { closed = true }
    }
}

/// Помощник за проверка на ключ + списък модели (Settings → „Провери връзката“).
enum SonioxAPI {
    struct Model: Identifiable, Decodable {
        let id: String
        let name: String
        let transcription_mode: String
    }

    static func listModels(apiKey: String) async throws -> [Model] {
        var req = URLRequest(url: URL(string: "https://api.soniox.com/v1/models")!)
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw NSError(domain: "Kazhi", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "API отговори с грешка — провери ключа"])
        }
        struct Wrapper: Decodable { let models: [Model] }
        return try JSONDecoder().decode(Wrapper.self, from: data).models
            .filter { $0.transcription_mode == "real_time" }
    }
}
