import Foundation
import SwiftData

/// Your personal study record for one question.
///
/// Stored separately from `Question` (linked by `questionID`) so that
/// re-importing questions does not overwrite your results.
@Model
final class QuestionProgress {
    @Attribute(.unique) var questionID: String
    var topicName: String
    var timesAnswered: Int
    var timesCorrect: Int
    /// Result of the most recent attempt (nil = never answered).
    var lastAnswerCorrect: Bool?
    var lastAnsweredAt: Date?
    var isBookmarked: Bool
    /// True after a wrong answer; cleared when you later answer it correctly.
    /// This drives the automatic "Incorrect answers" review list.
    var needsReview: Bool
    /// FSRS spaced-repetition state (memory stability in days, difficulty 1–10, next due date).
    var fsrsStability: Double = 0
    var fsrsDifficulty: Double = 5.0
    var fsrsDueDate: Date? = nil
    var fsrsReps: Int = 0

    init(questionID: String, topicName: String) {
        self.questionID = questionID
        self.topicName = topicName
        self.timesAnswered = 0
        self.timesCorrect = 0
        self.lastAnswerCorrect = nil
        self.lastAnsweredAt = nil
        self.isBookmarked = false
        self.needsReview = false
    }
}

/// A log entry for every answer you submit. Used for activity statistics.
@Model
final class AnswerRecord {
    var questionID: String
    var topicName: String
    var isCorrect: Bool
    var date: Date

    init(questionID: String, topicName: String, isCorrect: Bool, date: Date = .now) {
        self.questionID = questionID
        self.topicName = topicName
        self.isCorrect = isCorrect
        self.date = date
    }
}

/// A saved quiz session (either in-progress/exited or completed) so you can
/// exit at any time and resume later, or review a completed quiz.
@Model
final class SavedQuiz {
    @Attribute(.unique) var id: UUID
    var title: String
    /// Ordered list of question IDs in this quiz.
    var questionIDs: [String]
    /// JSON-encoded `[String: Int]` mapping questionID -> submitted answer index.
    var answersData: Data
    /// JSON-encoded `[String]` of question IDs flagged for review within this quiz session.
    var flaggedData: Data = Data("[]".utf8)
    var currentIndex: Int
    var startedAt: Date
    var updatedAt: Date
    var completedAt: Date?
    var elapsedSeconds: Int

    init(id: UUID = UUID(), title: String, questionIDs: [String],
         startedAt: Date = .now) {
        self.id = id
        self.title = title
        self.questionIDs = questionIDs
        self.answersData = Data("{}".utf8)
        self.flaggedData = Data("[]".utf8)
        self.currentIndex = 0
        self.startedAt = startedAt
        self.updatedAt = startedAt
        self.completedAt = nil
        self.elapsedSeconds = 0
    }

    /// Map of questionID -> submitted answer index.
    var submittedAnswers: [String: Int] {
        get {
            (try? JSONDecoder().decode([String: Int].self, from: answersData)) ?? [:]
        }
        set {
            answersData = (try? JSONEncoder().encode(newValue)) ?? Data("{}".utf8)
        }
    }

    /// Set of questionIDs flagged during this session.
    var flaggedIDs: Set<String> {
        get {
            Set((try? JSONDecoder().decode([String].self, from: flaggedData)) ?? [])
        }
        set {
            flaggedData = (try? JSONEncoder().encode(Array(newValue))) ?? Data("[]".utf8)
        }
    }

    var isCompleted: Bool { completedAt != nil }
    var answeredCount: Int { submittedAnswers.count }
}
