import Foundation
import SwiftData

/// All reads and writes of your study progress go through this service.
///
/// Usage in a view:
/// ```swift
/// @Environment(\.modelContext) private var context
/// let service = StudyService(context: context)
/// ```
struct StudyService {
    let context: ModelContext

    /// Returns the progress record for a question, creating it if needed.
    func progress(for question: Question) -> QuestionProgress {
        let id = question.id
        var descriptor = FetchDescriptor<QuestionProgress>(
            predicate: #Predicate { $0.questionID == id })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let created = QuestionProgress(questionID: id, topicName: question.topicName)
        context.insert(created)
        return created
    }

    /// Saves the result of an answer and returns whether it was correct.
    @discardableResult
    func recordAnswer(_ selectedIndex: Int, for question: Question) -> Bool {
        let isCorrect = selectedIndex == question.correctIndex
        let p = progress(for: question)
        p.timesAnswered += 1
        if isCorrect { p.timesCorrect += 1 }
        p.lastAnswerCorrect = isCorrect
        p.lastAnsweredAt = .now
        p.needsReview = !isCorrect
        context.insert(AnswerRecord(questionID: question.id,
                                    topicName: question.topicName,
                                    isCorrect: isCorrect))
        try? context.saveStudyChanges()
        return isCorrect
    }

    func isBookmarked(_ question: Question) -> Bool {
        let id = question.id
        let descriptor = FetchDescriptor<QuestionProgress>(
            predicate: #Predicate { $0.questionID == id && $0.isBookmarked })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    func toggleBookmark(_ question: Question) {
        let p = progress(for: question)
        p.isBookmarked.toggle()
        try? context.saveStudyChanges()
    }

    func savedQuiz(id: UUID) -> SavedQuiz? {
        var descriptor = FetchDescriptor<SavedQuiz>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// The questions and saved answers needed to resume or review a quiz.
    @MainActor
    func session(for quiz: SavedQuizInfo, in level: QuestionBank.Level) -> QuizSession? {
        guard let saved = savedQuiz(id: quiz.id) else { return nil }
        let ordered = level.questions(for: saved.questionIDs)
        return ordered.isEmpty ? nil : QuizSession(title: saved.title, questions: ordered, savedQuiz: saved)
    }

    func deleteSavedQuiz(id: UUID) {
        guard let quiz = savedQuiz(id: id) else { return }
        context.delete(quiz)
        try? context.saveStudyChanges()
    }

    /// Deletes all study progress and saved quizzes (questions are kept).
    func resetAllProgress() throws {
        try context.delete(model: QuestionProgress.self)
        try context.delete(model: AnswerRecord.self)
        try context.delete(model: SavedQuiz.self)
        try context.saveStudyChanges()
    }
}
