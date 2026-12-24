import Foundation
import SwiftData
import CryptoKit

/// The question format used in questions.json (and produced from CSV rows).
///
/// Example:
/// ```json
/// { "id": "FSA-0001", "topic": "Financial Statement Analysis",
///   "reading": "Inventories", "question": "Which method ...?",
///   "answers": ["LIFO", "FIFO", "Weighted average"],
///   "correctAnswer": 1, "explanation": "...", "difficulty": "Medium" }
/// ```
/// `correctAnswer` may be a 0-based index (1) or a letter ("B").
struct QuestionDTO: Codable, Equatable {
    var id: String
    var level: Int?
    var topic: String
    var reading: String?
    var module: String?
    var los: String?
    var vignette: String?
    var question: String
    var answers: [String]
    var correctAnswer: Int
    var explanation: String?
    var formula: String?
    var difficulty: String?
    var source: String?
    var imageName: String?
    var vignetteImageName: String?
    var explanationImageName: String?

    enum CodingKeys: String, CodingKey {
        case id, level, topic, reading, module, los, vignette, question, answers, correctAnswer
        case explanation, formula, difficulty, source, imageName, vignetteImageName, explanationImageName
    }

    init(id: String, level: Int? = nil, topic: String, reading: String? = nil, module: String? = nil, los: String? = nil,
         vignette: String? = nil, question: String, answers: [String], correctAnswer: Int,
         explanation: String? = nil, formula: String? = nil,
         difficulty: String? = nil, source: String? = nil,
         imageName: String? = nil, vignetteImageName: String? = nil,
         explanationImageName: String? = nil) {
        self.id = id; self.level = level; self.topic = topic; self.reading = reading; self.module = module; self.los = los
        self.vignette = vignette; self.question = question; self.answers = answers; self.correctAnswer = correctAnswer
        self.explanation = explanation; self.formula = formula
        self.difficulty = difficulty; self.source = source; self.imageName = imageName
        self.vignetteImageName = vignetteImageName; self.explanationImageName = explanationImageName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        level = try c.decodeIfPresent(Int.self, forKey: .level)
        topic = try c.decode(String.self, forKey: .topic)
        reading = try c.decodeIfPresent(String.self, forKey: .reading)
        module = try c.decodeIfPresent(String.self, forKey: .module)
        los = try c.decodeIfPresent(String.self, forKey: .los)
        vignette = try c.decodeIfPresent(String.self, forKey: .vignette)
        question = try c.decode(String.self, forKey: .question)
        answers = try c.decode([String].self, forKey: .answers)
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation)
        formula = try c.decodeIfPresent(String.self, forKey: .formula)
        difficulty = try c.decodeIfPresent(String.self, forKey: .difficulty)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        imageName = try c.decodeIfPresent(String.self, forKey: .imageName)
        vignetteImageName = try c.decodeIfPresent(String.self, forKey: .vignetteImageName)
        explanationImageName = try c.decodeIfPresent(String.self, forKey: .explanationImageName)
        // Accept either a number (0-based index) or a letter ("A", "B", "C").
        if let index = try? c.decode(Int.self, forKey: .correctAnswer) {
            correctAnswer = index
        } else {
            let letter = try c.decode(String.self, forKey: .correctAnswer)
            guard let index = QuestionDTO.index(fromLetter: letter) else {
                throw DecodingError.dataCorruptedError(forKey: .correctAnswer, in: c,
                    debugDescription: "Correct answer must be 0-2 or A-C, got \(letter)")
            }
            correctAnswer = index
        }
    }

    /// "A" -> 0, "b" -> 1, "3" -> 2 (numbers in text are treated as 1-based, like Excel users expect).
    static func index(fromLetter text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let n = Int(t) { return n - 1 }
        guard t.count == 1, let scalar = t.unicodeScalars.first,
              scalar.value >= 65, scalar.value <= 90 else { return nil }
        return Int(scalar.value) - 65
    }

    /// Basic sanity checks before a question enters the database.
    var isValid: Bool {
        !id.isEmpty && !question.isEmpty && answers.count >= 2
            && answers.allSatisfy { !$0.isEmpty }
            && answers.indices.contains(correctAnswer)
            && Topic.from(topic) != nil
    }
}

/// Summary shown to the user after an import.
struct ImportResult {
    var inserted = 0
    var updated = 0
    var skipped = 0

    var message: String {
        "\(inserted) new, \(updated) updated" + (skipped > 0 ? ", \(skipped) skipped (invalid)" : "")
    }
}

enum ImportError: LocalizedError {
    case unreadableFile
    case missingColumns([String])

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "The file could not be read. Use a UTF-8 JSON or CSV file."
        case .missingColumns(let cols):
            return "The CSV file is missing required columns: \(cols.joined(separator: ", "))."
        }
    }
}

/// Reads questions from JSON / CSV and saves them into SwiftData.
enum QuestionImporter {

    // MARK: Decoding

    static func decodeJSON(_ data: Data) throws -> [QuestionDTO] {
        try JSONDecoder().decode([QuestionDTO].self, from: data)
    }

    /// Parses a CSV exported from Excel with the columns:
    /// Question_ID, Topic, Reading, LOS, Question, Answer_A, Answer_B, Answer_C,
    /// Correct_Answer, Explanation, Formula, Difficulty, Source
    /// (column order does not matter, only Question_ID, Topic, Question,
    /// Answer_A, Answer_B and Correct_Answer are required).
    static func decodeCSV(_ text: String) throws -> [QuestionDTO] {
        let rows = CSVParser.parse(text)
        guard let header = rows.first else { return [] }
        // normalise header names: "Question_ID" -> "questionid"
        let keys = header.map {
            $0.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        func col(_ name: String) -> Int? { keys.firstIndex(of: name) }

        let required = ["questionid", "topic", "question", "answera", "answerb", "correctanswer"]
        let missing = required.filter { col($0) == nil }
        guard missing.isEmpty else { throw ImportError.missingColumns(missing) }

        var result: [QuestionDTO] = []
        for row in rows.dropFirst() {
            func value(_ name: String) -> String {
                guard let i = col(name), i < row.count else { return "" }
                return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let answers = ["answera", "answerb", "answerc", "answerd"]
                .map(value)
                .filter { !$0.isEmpty }
            result.append(QuestionDTO(
                id: value("questionid"),
                topic: value("topic"),
                reading: value("reading"),
                los: value("los"),
                question: value("question"),
                answers: answers,
                correctAnswer: QuestionDTO.index(fromLetter: value("correctanswer")) ?? -1,
                explanation: value("explanation"),
                formula: value("formula"),
                difficulty: value("difficulty"),
                source: value("source")
            ))
        }
        return result
    }

    /// Decodes a file picked by the user (JSON or CSV, decided by extension).
    static func decodeFile(at url: URL) throws -> [QuestionDTO] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "csv" {
            guard let text = String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .windowsCP1252) else {
                throw ImportError.unreadableFile
            }
            return try decodeCSV(text)
        }
        return try decodeJSON(data)
    }

    // MARK: Saving

    /// Inserts new questions and updates existing ones (matched by id).
    /// Study progress is never touched.
    @discardableResult
    static func upsert(_ items: [QuestionDTO], into context: ModelContext) throws -> ImportResult {
        var result = ImportResult()
        let existing = try context.fetch(FetchDescriptor<Question>())
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for dto in items {
            guard dto.isValid, let topic = Topic.from(dto.topic) else {
                result.skipped += 1
                continue
            }
            let resolvedLevel = dto.level ?? (dto.id.hasPrefix("L2-") ? 2 : 1)
            if let q = byID[dto.id] {
                q.level = resolvedLevel
                q.topicName = topic.rawValue
                q.reading = dto.reading ?? ""
                q.module = dto.module ?? ""
                q.los = dto.los ?? ""
                q.vignette = dto.vignette ?? ""
                q.text = dto.question
                q.answers = dto.answers
                q.correctIndex = dto.correctAnswer
                q.explanation = dto.explanation ?? ""
                q.formula = dto.formula ?? ""
                q.difficulty = dto.difficulty ?? "Medium"
                q.source = dto.source ?? ""
                q.imageName = dto.imageName ?? ""
                q.vignetteImageName = dto.vignetteImageName ?? ""
                q.explanationImageName = dto.explanationImageName ?? ""
                result.updated += 1
            } else {
                let q = Question(
                    id: dto.id, level: resolvedLevel, topicName: topic.rawValue,
                    reading: dto.reading ?? "", module: dto.module ?? "", los: dto.los ?? "",
                    vignette: dto.vignette ?? "",
                    text: dto.question, answers: dto.answers,
                    correctIndex: dto.correctAnswer,
                    explanation: dto.explanation ?? "", formula: dto.formula ?? "",
                    difficulty: dto.difficulty ?? "Medium", source: dto.source ?? "",
                    imageName: dto.imageName ?? "",
                    vignetteImageName: dto.vignetteImageName ?? "",
                    explanationImageName: dto.explanationImageName ?? "")
                context.insert(q)
                byID[dto.id] = q
                result.inserted += 1
            }
        }
        try context.save()
        return result
    }

    // MARK: Bundled question bank

    private static let bundledHashKey = "bundledQuestionBankHash"

    /// Decoded bundled questions that still have to be saved.
    struct PendingImport: Sendable {
        let items: [QuestionDTO]
        fileprivate let hash: String
    }

    /// Reads, hashes and (only if changed) decodes the bundled files. Touches no
    /// database state, so it can run off the main thread. Returns nil if nothing changed.
    static func pendingBundledImport(force: Bool = false) throws -> PendingImport? {
        let resourceNames = ["questions", "questions_l2"]
        var payloads: [Data] = []
        var hasher = SHA256()
        for name in resourceNames {
            if let url = Bundle.main.url(forResource: name, withExtension: "json"),
               let data = try? Data(contentsOf: url) {
                payloads.append(data)
                hasher.update(data: data)
            }
        }
        guard !payloads.isEmpty else { return nil }
        let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        if !force, UserDefaults.standard.string(forKey: bundledHashKey) == hash {
            return nil // already imported these exact files
        }
        var combined: [QuestionDTO] = []
        for data in payloads {
            combined.append(contentsOf: try decodeJSON(data))
        }
        return PendingImport(items: combined, hash: hash)
    }

    @discardableResult
    static func save(_ pending: PendingImport, into context: ModelContext) throws -> ImportResult {
        let result = try upsert(pending.items, into: context)
        UserDefaults.standard.set(pending.hash, forKey: bundledHashKey)
        return result
    }

    /// Imports bundled Resources/questions.json (Level I) and Resources/questions_l2.json (Level II)
    /// the first time the app starts, and again whenever either file changes.
    @discardableResult
    static func importBundledQuestionsIfNeeded(into context: ModelContext,
                                               force: Bool = false) throws -> ImportResult? {
        guard let pending = try pendingBundledImport(force: force) else { return nil }
        return try save(pending, into: context)
    }
}

/// Minimal RFC-4180 CSV parser (handles quotes, commas and line breaks in cells).
enum CSVParser {
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        chars.append("\n")
        // Excel in some regions uses ";" as the separator.
        let firstLine = chars.prefix { $0 != "\n" && $0 != "\r\n" }
        let separator: Character =
            firstLine.filter { $0 == ";" }.count > firstLine.filter { $0 == "," }.count ? ";" : ","

        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\""); i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                inQuotes = true
            } else if c == separator {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                if c == "\r", i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        return rows
    }
}
