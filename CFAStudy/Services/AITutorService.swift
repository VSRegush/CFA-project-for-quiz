import Foundation

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    let text: String
}

enum AITutorError: LocalizedError {
    case missingAPIKey
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add your OpenAI API key (sk-...) in Settings or click the key icon above."
        case .httpError(let code, let body):
            return "OpenAI API error (\(code)): \(body.prefix(240))"
        case .emptyResponse:
            return "OpenAI returned an empty response."
        }
    }
}

/// Calls OpenAI directly from the device using your locally stored API key.
enum AITutorService {
    static let apiKeyKey = "aiTutorOpenAIAPIKey"
    static let modelKey = "aiTutorOpenAIModel"
    static let defaultModel = "gpt-4o-mini"

    static var apiKey: String {
        get {
            (UserDefaults.standard.string(forKey: apiKeyKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: apiKeyKey)
        }
    }

    static var model: String {
        get {
            let stored = (UserDefaults.standard.string(forKey: modelKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return stored.isEmpty ? defaultModel : stored
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: modelKey)
        }
    }

    static func ask(
        question: Question,
        selectedIndex: Int?,
        isSubmitted: Bool,
        history: [ChatMessage],
        userPrompt: String
    ) async throws -> String {
        let key = apiKey
        guard !key.isEmpty else { throw AITutorError.missingAPIKey }
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else {
            throw AITutorError.emptyResponse
        }

        let systemPrompt = buildSystemPrompt(question: question, selectedIndex: selectedIndex, isSubmitted: isSubmitted)
        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for msg in history {
            messages.append(["role": msg.isUser ? "user" : "assistant", "content": msg.text])
        }
        messages.append(["role": "user", "content": userPrompt])

        let payload: [String: Any] = ["model": model, "messages": messages]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AITutorError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let text = message["content"] as? String, !text.isEmpty {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw AITutorError.emptyResponse
    }

    private static func buildSystemPrompt(question: Question, selectedIndex: Int?, isSubmitted: Bool) -> String {
        var ctx = """
        You are an expert CFA Level I tutor helping a candidate understand a practice question.
        Be clear, concise, and mathematically accurate. When calculations are involved, show step-by-step formulas and TI BA II Plus keystrokes when helpful.

        Formatting rules:
        - Use clean Markdown: short section headings, **bold** for key terms/results, and bullet points.
        - Write math using plain readable text and Unicode symbols (×, ÷, √, ², ³, −, ≈, σ, ∑, ₁, ₂).
        - NEVER use LaTeX markup such as \\[, \\], \\(, \\), \\frac, \\text, \\times, or $$.

        Topic: \(question.topicName)
        \(question.reading.isEmpty ? "" : "Reading: \(question.reading) \(question.los)")
        Question:
        \(plainTextFromMath(question.text))

        Choices:
        """
        for (i, ans) in question.answers.enumerated() {
            ctx += "\n\(Question.letter(for: i))) \(plainTextFromMath(ans))"
        }
        if isSubmitted {
            ctx += "\n\nCorrect Answer: \(Question.letter(for: question.correctIndex))"
            if let s = selectedIndex {
                ctx += "\nCandidate Selected: \(Question.letter(for: s))"
            }
            if !question.explanation.isEmpty {
                ctx += "\n\nOfficial Explanation:\n\(plainTextFromMath(question.explanation))"
            }
        } else {
            ctx += "\n\nNote: The candidate has NOT submitted their answer yet. Give helpful hints and explain the underlying CFA concept without spoiling the final answer letter unless they explicitly ask."
        }
        return ctx
    }
}
