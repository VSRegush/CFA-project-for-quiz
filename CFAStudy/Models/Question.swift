import Foundation
import SwiftData

/// One multiple-choice question from the question bank.
///
/// Questions are *content only*. Your study results live in `QuestionProgress`,
/// so importing an updated question bank never erases your progress.
@Model
final class Question {
    /// Stable identifier, e.g. "FSA-1644570". Used to match progress records.
    @Attribute(.unique) var id: String
    /// Full topic name, see `Topic`.
    var topicName: String
    /// Reading label, e.g. "Reading 24: Capital Investments and Capital Allocation".
    var reading: String
    /// Exact Kaplan module label, e.g. "Module 24.2: Capital Allocation Principles and Real Options".
    var module: String = ""
    /// Learning Outcome Statement reference, e.g. "24.b".
    var los: String
    /// The question stem.
    var text: String
    /// Answer options (normally three: A, B, C).
    var answers: [String]
    /// Index of the correct answer in `answers` (0 = A, 1 = B, 2 = C).
    var correctIndex: Int
    var explanation: String
    var formula: String
    var difficulty: String
    var source: String
    /// Optional bundled PNG name (without .png) for questions with diagrams/charts.
    var imageName: String = ""

    init(id: String, topicName: String, reading: String = "", module: String = "", los: String = "",
         text: String, answers: [String], correctIndex: Int,
         explanation: String = "", formula: String = "",
         difficulty: String = "Medium", source: String = "",
         imageName: String = "") {
        self.id = id
        self.topicName = topicName
        self.reading = reading
        self.module = module
        self.los = los
        self.text = text
        self.answers = answers
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.formula = formula
        self.difficulty = difficulty
        self.source = source
        self.imageName = imageName
    }

    /// The topic as an enum (nil only if the stored name is unknown).
    var topic: Topic? { Topic.from(topicName) }

    /// "A", "B", "C" ... for a given answer index.
    static func letter(for index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + index)))
    }
}
