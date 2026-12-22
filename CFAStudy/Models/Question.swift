import Foundation
import SwiftData

/// One multiple-choice question from the question bank.
///
/// Questions are *content only*. Your study results live in `QuestionProgress`,
/// so importing an updated question bank never erases your progress.
@Model
final class Question {
    /// Stable identifier, e.g. "FSA-1644570" (Level I) or "L2-FSA-1685268" (Level II). Used to match progress records.
    @Attribute(.unique) var id: String
    /// CFA curriculum level (1 = Level I, 2 = Level II).
    var level: Int = 1
    /// Full topic name, see `Topic`.
    var topicName: String
    /// Reading label, e.g. "Reading 24: Capital Investments and Capital Allocation".
    var reading: String
    /// Exact Kaplan module label, e.g. "Module 24.2: Capital Allocation Principles and Real Options".
    var module: String = ""
    /// Learning Outcome Statement reference, e.g. "24.b".
    var los: String
    /// Optional Level II case study / vignette passage shared across an item set.
    var vignette: String = ""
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
    /// Optional bundled PNG name (without .png) for diagrams inside a Level II vignette.
    var vignetteImageName: String = ""
    /// Optional bundled PNG name (without .png) for diagrams inside an explanation.
    var explanationImageName: String = ""

    init(id: String, level: Int = 1, topicName: String, reading: String = "", module: String = "", los: String = "",
         vignette: String = "", text: String, answers: [String], correctIndex: Int,
         explanation: String = "", formula: String = "",
         difficulty: String = "Medium", source: String = "",
         imageName: String = "", vignetteImageName: String = "",
         explanationImageName: String = "") {
        self.id = id
        self.level = level
        self.topicName = topicName
        self.reading = reading
        self.module = module
        self.los = los
        self.vignette = vignette
        self.text = text
        self.answers = answers
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.formula = formula
        self.difficulty = difficulty
        self.source = source
        self.imageName = imageName
        self.vignetteImageName = vignetteImageName
        self.explanationImageName = explanationImageName
    }

    /// The topic as an enum (nil only if the stored name is unknown).
    var topic: Topic? { Topic.from(topicName) }

    /// "A", "B", "C" ... for a given answer index.
    static func letter(for index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + index)))
    }
}
