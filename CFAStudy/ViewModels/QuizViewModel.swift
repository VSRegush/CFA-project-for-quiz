import Foundation
import Observation
import SwiftData

/// Drives a practice/review session: tracks every question's answer, supports
/// jumping to any question in the tracker, tracks elapsed time, and auto-saves
/// to `SavedQuiz` so you can exit and continue later.
@Observable
final class QuizViewModel {
    let title: String
    let questions: [Question]
    private(set) var savedQuiz: SavedQuiz?

    private(set) var index = 0
    /// Draft selection for the current (not yet submitted) question.
    private(set) var draftSelection: Int?
    /// All submitted answers in this quiz: questionID -> chosen answer index.
    private(set) var submittedAnswers: [String: Int] = [:]
    /// Session flags (temporary review flags for this quiz only, separate from Library Bookmarks).
    private(set) var flaggedIDs: Set<String> = []
    /// Prometric-style eliminated (struck-through) choices per question (pre-submit).
    private(set) var eliminatedChoices: [String: Set<Int>] = [:]
    private(set) var isFinished = false
    private(set) var isBookmarked = false
    private(set) var startedAt: Date = .now
    private(set) var completedAt: Date?
    private(set) var elapsedSeconds: Int = 0
    /// Seconds spent on the current question (for the 90s CFA pacing indicator).
    private(set) var questionSeconds: Int = 0

    init(title: String = "Practice", questions: [Question], savedQuiz: SavedQuiz? = nil) {
        self.title = title
        self.questions = questions
        self.savedQuiz = savedQuiz
        if let saved = savedQuiz {
            self.submittedAnswers = saved.submittedAnswers
            self.flaggedIDs = saved.flaggedIDs
            self.index = min(max(0, saved.currentIndex), max(0, questions.count - 1))
            self.startedAt = saved.startedAt
            self.completedAt = saved.completedAt
            self.elapsedSeconds = saved.elapsedSeconds
            self.isFinished = saved.isCompleted
        }
    }

    var current: Question? { questions.indices.contains(index) ? questions[index] : nil }
    var progressText: String { "Question \(index + 1) of \(questions.count)" }

    /// The selected answer index for the current question (either submitted or draft).
    var selectedIndex: Int? {
        guard let q = current else { return nil }
        return submittedAnswers[q.id] ?? draftSelection
    }

    /// True if the current question has already been submitted.
    var isSubmitted: Bool {
        guard let q = current else { return false }
        return submittedAnswers[q.id] != nil
    }

    var answeredCount: Int { submittedAnswers.count }

    var correctCount: Int {
        questions.reduce(0) { count, q in
            count + (submittedAnswers[q.id] == q.correctIndex ? 1 : 0)
        }
    }

    var missed: [Question] {
        questions.filter { q in
            if let chosen = submittedAnswers[q.id] {
                return chosen != q.correctIndex
            }
            return false
        }
    }

    var progressFraction: Double {
        questions.isEmpty ? 0 : Double(answeredCount) / Double(questions.count)
    }

    var isFirstQuestion: Bool { index == 0 }
    var isLastQuestion: Bool { index == questions.count - 1 }
    var allAnswered: Bool { !questions.isEmpty && answeredCount == questions.count }

    var wasCorrect: Bool {
        guard let q = current, let chosen = submittedAnswers[q.id] else { return false }
        return chosen == q.correctIndex
    }

    var scorePercent: Int {
        answeredCount == 0 ? 0 : Int((Double(correctCount) / Double(answeredCount) * 100).rounded())
    }

    var avgSecondsPerQuestion: Int {
        answeredCount == 0 ? 0 : elapsedSeconds / answeredCount
    }

    var isOverPace: Bool {
        !isSubmitted && questionSeconds > CFATheme.Layout.paceBenchmarkSeconds
    }

    var isCurrentFlagged: Bool {
        guard let q = current else { return false }
        return flaggedIDs.contains(q.id)
    }

    func isFlagged(_ question: Question) -> Bool {
        flaggedIDs.contains(question.id)
    }

    func isEliminated(_ answerIndex: Int) -> Bool {
        guard let q = current else { return false }
        return eliminatedChoices[q.id]?.contains(answerIndex) == true
    }

    func toggleEliminate(_ answerIndex: Int) {
        guard !isSubmitted, let q = current else { return }
        var set = eliminatedChoices[q.id] ?? []
        if set.contains(answerIndex) {
            set.remove(answerIndex)
        } else {
            set.insert(answerIndex)
            if draftSelection == answerIndex { draftSelection = nil }
        }
        eliminatedChoices[q.id] = set
    }

    func toggleFlag(using service: StudyService) {
        guard let q = current else { return }
        if flaggedIDs.contains(q.id) {
            flaggedIDs.remove(q.id)
        } else {
            flaggedIDs.insert(q.id)
        }
        persist(using: service)
    }

    /// Status of any question in the tracker panel.
    enum QuestionStatus { case unanswered, correct, incorrect }

    func status(for question: Question) -> QuestionStatus {
        guard let chosen = submittedAnswers[question.id] else { return .unanswered }
        return chosen == question.correctIndex ? .correct : .incorrect
    }

    /// Ensures a `SavedQuiz` is created only once you start answering (or when resuming).
    func attach(using service: StudyService) {
        refresh(using: service)
    }

    private func ensureSavedQuiz(using service: StudyService) {
        if savedQuiz == nil && !questions.isEmpty {
            let quiz = SavedQuiz(title: title, questionIDs: questions.map(\.id), startedAt: startedAt)
            service.context.insert(quiz)
            savedQuiz = quiz
        }
    }

    func refresh(using service: StudyService) {
        if let q = current { isBookmarked = service.isBookmarked(q) }
    }

    func select(_ answerIndex: Int) {
        guard !isSubmitted else { return }
        if let q = current {
            eliminatedChoices[q.id]?.remove(answerIndex)
        }
        draftSelection = answerIndex
    }

    /// Checks the selected answer, records global progress, and persists the quiz.
    func submit(using service: StudyService) {
        guard !isSubmitted, let selected = draftSelection, let q = current else { return }
        ensureSavedQuiz(using: service)
        submittedAnswers[q.id] = selected
        draftSelection = nil
        service.recordAnswer(selected, for: q)
        if allAnswered && completedAt == nil {
            completedAt = .now
        }
        persist(using: service)
    }

    func jump(to targetIndex: Int, using service: StudyService) {
        guard questions.indices.contains(targetIndex) else { return }
        index = targetIndex
        draftSelection = nil
        questionSeconds = 0
        isFinished = false
        refresh(using: service)
        persist(using: service)
    }

    func previous(using service: StudyService) {
        guard index > 0 else { return }
        jump(to: index - 1, using: service)
    }

    func next(using service: StudyService) {
        if isLastQuestion {
            finish(using: service)
        } else {
            jump(to: index + 1, using: service)
        }
    }

    func toggleBookmark(using service: StudyService) {
        guard let q = current else { return }
        service.toggleBookmark(q)
        isBookmarked.toggle()
    }

    func tick() {
        guard !isFinished && completedAt == nil else { return }
        elapsedSeconds += 1
        if !isSubmitted { questionSeconds += 1 }
    }

    /// Saves current position, answers, flags, and elapsed time.
    func persist(using service: StudyService, forceCreate: Bool = false) {
        if savedQuiz == nil && !questions.isEmpty && (forceCreate || answeredCount > 0) {
            ensureSavedQuiz(using: service)
        }
        guard let quiz = savedQuiz else { return }
        quiz.submittedAnswers = submittedAnswers
        quiz.flaggedIDs = flaggedIDs
        quiz.currentIndex = index
        quiz.updatedAt = .now
        quiz.elapsedSeconds = elapsedSeconds
        quiz.completedAt = completedAt
        try? service.context.saveStudyChanges()
    }

    /// Discards the saved in-progress quiz record so it won't appear under In-Progress Quizzes.
    func discardSavedQuiz(using service: StudyService) {
        guard let quiz = savedQuiz, !quiz.isCompleted else { return }
        service.context.delete(quiz)
        try? service.context.saveStudyChanges()
        savedQuiz = nil
    }

    /// Finishes the session and shows the summary screen.
    func finish(using service: StudyService) {
        if completedAt == nil && answeredCount > 0 {
            completedAt = .now
        }
        isFinished = true
        persist(using: service, forceCreate: answeredCount > 0)
    }
}
