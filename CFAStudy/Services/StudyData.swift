import Foundation
import Observation
import SwiftData

/// Plain-value copy of a `QuestionProgress` record.
///
/// Screens render from these instead of the database objects: reading thousands of
/// SwiftData properties while rendering is slow, because each read is tracked.
struct ProgressInfo: Sendable {
    let questionID: String
    let timesAnswered: Int
    let timesCorrect: Int
    let lastAnswerCorrect: Bool?
    let isBookmarked: Bool
    let needsReview: Bool
    let dueDate: Date?

    init(_ p: QuestionProgress) {
        questionID = p.questionID
        timesAnswered = p.timesAnswered
        timesCorrect = p.timesCorrect
        lastAnswerCorrect = p.lastAnswerCorrect
        isBookmarked = p.isBookmarked
        needsReview = p.needsReview
        dueDate = p.fsrsDueDate
    }
}

/// Plain-value copy of a `SavedQuiz`, already scored.
struct SavedQuizInfo: Identifiable, Sendable {
    let id: UUID
    let title: String
    let total: Int
    let answered: Int
    let correct: Int
    let elapsedSeconds: Int
    let completedAt: Date?
}

/// Everything the main sections show, prepared once per change and shared by all of them.
///
/// Every save made through `ModelContext.saveStudyChanges()` triggers a refresh that
/// reads the database off the main thread and then publishes the new values.
@MainActor
@Observable
final class StudyData {
    /// Prepared data for one CFA level.
    struct Level: Sendable {
        var progress: [String: ProgressInfo] = [:]
        var topicStats: [TopicStats] = StatisticsCalculator.topicStats(questions: [], progress: [:])
        var overall = TopicStats(topic: nil)
        var weightedReadiness: Double?
        var weakestTopic: TopicStats?
        var days: [Date: StatisticsCalculator.DayCount] = [:]
        /// In question-bank order.
        var incorrectIDs: [String] = []
        var bookmarkedIDs: [String] = []
        /// Most recently updated first.
        var inProgressQuizzes: [SavedQuizInfo] = []
        var completedQuizzes: [SavedQuizInfo] = []

        /// Depends on the current time, so it is counted when needed.
        var dueCount: Int {
            let now = Date.now
            return progress.values.reduce(0) { $0 + (($1.dueDate ?? .distantFuture) <= now ? 1 : 0) }
        }
    }

    struct Snapshot: Sendable {
        var levels: [Int: Level] = [:]
        /// Questions answered at least once, across all levels.
        var studiedCount = 0
    }

    private var snapshot = Snapshot()
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let bank: QuestionBank
    /// Identifies the newest refresh, so a slower, older one can't overwrite it.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(container: ModelContainer, bank: QuestionBank) {
        self.container = container
        self.bank = bank
        refreshNow()
        observer = NotificationCenter.default.addObserver(
            forName: .studyDataDidSave, object: container, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func level(_ number: Int) -> Level { snapshot.levels[number] ?? Level() }
    var studiedCount: Int { snapshot.studiedCount }

    /// Refreshes off the main thread. Saves that arrive meanwhile share one follow-up refresh.
    func refresh() {
        generation += 1
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            var loaded: Int
            repeat {
                loaded = generation
                let container = container
                let index = bank.infoByID
                let fresh = await Task.detached(priority: .userInitiated) {
                    Self.load(from: ModelContext(container), index: index)
                }.value
                if loaded == generation, let fresh { snapshot = fresh }
            } while loaded != generation
            isRefreshing = false
        }
    }

    /// Refreshes before returning. For launch, imports, and deletions from a visible
    /// list, where the row must be gone at once.
    func refreshNow() {
        generation += 1
        if let fresh = Self.load(from: ModelContext(container), index: bank.infoByID) { snapshot = fresh }
    }

    /// Returns nil if the database can't be read, so the last good values stay on screen.
    nonisolated private static func load(from context: ModelContext,
                                         index: [String: QuestionInfo]) -> Snapshot? {
        guard let allProgress = try? context.fetch(FetchDescriptor<QuestionProgress>()),
              let allRecords = try? context.fetch(FetchDescriptor<AnswerRecord>()),
              let allQuizzes = try? context.fetch(FetchDescriptor<SavedQuiz>(
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])) else { return nil }

        var result = Snapshot()
        var questionsByLevel: [Int: [QuestionInfo]] = [:]
        for info in index.values { questionsByLevel[info.level, default: []].append(info) }
        for number in questionsByLevel.keys { result.levels[number] = Level() }

        for record in allProgress {
            let p = ProgressInfo(record)
            if p.timesAnswered > 0 { result.studiedCount += 1 }
            guard let number = index[p.questionID]?.level else { continue }
            result.levels[number]?.progress[p.questionID] = p
        }

        var datesByLevel: [Int: [(date: Date, isCorrect: Bool)]] = [:]
        for r in allRecords {
            guard let number = index[r.questionID]?.level else { continue }
            datesByLevel[number, default: []].append((r.date, r.isCorrect))
        }

        for quiz in allQuizzes {
            let ids = quiz.questionIDs
            guard let first = ids.first, let number = index[first]?.level else { continue }
            let answers = quiz.submittedAnswers
            let info = SavedQuizInfo(
                id: quiz.id, title: quiz.title, total: ids.count, answered: answers.count,
                correct: answers.reduce(0) { sum, answer in
                    guard let q = index[answer.key], q.level == number else { return sum }
                    return sum + (q.correctIndex == answer.value ? 1 : 0)
                },
                elapsedSeconds: quiz.elapsedSeconds, completedAt: quiz.completedAt)
            if info.completedAt == nil {
                result.levels[number]?.inProgressQuizzes.append(info)
            } else {
                result.levels[number]?.completedQuizzes.append(info)
            }
        }

        for (number, questions) in questionsByLevel {
            guard var level = result.levels[number] else { continue }
            level.topicStats = StatisticsCalculator.topicStats(questions: questions, progress: level.progress)
            level.overall = StatisticsCalculator.overall(level.topicStats)
            level.weightedReadiness = StatisticsCalculator.weightedReadiness(topics: level.topicStats, level: number)
            level.weakestTopic = StatisticsCalculator.weakestHighWeightTopic(in: level.topicStats, level: number)
            level.days = StatisticsCalculator.dayCounts(datesByLevel[number] ?? [])
            func ids(where matches: (ProgressInfo) -> Bool) -> [String] {
                level.progress.values.filter(matches)
                    .compactMap { index[$0.questionID] }
                    .sorted { $0.order < $1.order }
                    .map(\.id)
            }
            level.incorrectIDs = ids { $0.needsReview }
            level.bookmarkedIDs = ids { $0.isBookmarked }
            result.levels[number] = level
        }
        return result
    }
}

extension Notification.Name {
    /// Posted by `saveStudyChanges()`; the object is the `ModelContainer`.
    static let studyDataDidSave = Notification.Name("studyDataDidSave")
}

extension ModelContext {
    /// Saves and tells `StudyData` to refresh. Use this for every change to progress,
    /// answers or saved quizzes; after a plain `save()` the screens would stay outdated.
    func saveStudyChanges() throws {
        try save()
        NotificationCenter.default.post(name: .studyDataDidSave, object: container)
    }
}
