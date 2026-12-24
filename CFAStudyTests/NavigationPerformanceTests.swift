import XCTest
import SwiftData
@testable import CFAStudy

/// Checks the shared question bank and times the work done when a section opens,
/// using the full bundled bank in an on-disk database.
@MainActor
final class NavigationPerformanceTests: XCTestCase {
    private var folder: URL!
    private var container: ModelContainer!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let schema = Schema([Question.self, QuestionProgress.self, AnswerRecord.self, SavedQuiz.self])
        container = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: folder.appendingPathComponent("test.store"))])

        let context = ModelContext(container)
        var items: [QuestionDTO] = []
        for name in ["questions", "questions_l2"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json"))
            items += try QuestionImporter.decodeJSON(Data(contentsOf: url))
        }
        try QuestionImporter.upsert(items, into: context)
        for (i, item) in items.enumerated() where i % 4 == 0 {
            let topicName = Topic.from(item.topic)?.rawValue ?? item.topic
            let p = QuestionProgress(questionID: item.id, topicName: topicName)
            p.timesAnswered = 2
            p.timesCorrect = i % 3 == 0 ? 2 : 1
            p.lastAnswerCorrect = i % 3 == 0
            p.needsReview = i % 3 != 0
            p.isBookmarked = i % 5 == 0
            context.insert(p)
        }
        try context.save()
    }

    override func tearDown() async throws {
        container = nil
        try? FileManager.default.removeItem(at: folder)
    }

    /// The prepared statistics must equal a plain scan over every question.
    func testPreparedStatsMatchFullScan() throws {
        let context = container.mainContext
        let study = StudyData(container: container, bank: QuestionBank(context: context))
        let progress = try context.fetch(FetchDescriptor<QuestionProgress>())
        let all = try context.fetch(FetchDescriptor<Question>())
        let byID = Dictionary(uniqueKeysWithValues: progress.map { ($0.questionID, $0) })
        XCTAssertEqual(study.studiedCount, progress.count)

        for number in [1, 2] {
            let data = study.level(number)
            let levelQuestions = all.filter { $0.level == number }
            XCTAssertEqual(data.incorrectIDs, levelQuestions.map(\.id).filter { byID[$0]?.needsReview == true })
            XCTAssertEqual(data.bookmarkedIDs, levelQuestions.map(\.id).filter { byID[$0]?.isBookmarked == true })
            XCTAssertEqual(data.topicStats.map(\.topic), Topic.allCases)
            for s in data.topicStats {
                let qs = levelQuestions.filter { $0.topic == s.topic }
                let ps = qs.compactMap { byID[$0.id] }
                XCTAssertEqual(s.totalQuestions, qs.count)
                XCTAssertEqual(s.answeredQuestions, ps.filter { $0.timesAnswered > 0 }.count)
                XCTAssertEqual(s.masteredQuestions, ps.filter { $0.lastAnswerCorrect == true }.count)
                XCTAssertEqual(s.attempts, ps.reduce(0) { $0 + $1.timesAnswered })
                XCTAssertEqual(s.correctAttempts, ps.reduce(0) { $0 + $1.timesCorrect })
                XCTAssertEqual(s.bookmarked, ps.filter(\.isBookmarked).count)
                XCTAssertEqual(s.needsReview, ps.filter(\.needsReview).count)
            }
        }
    }

    /// Answering, finishing, deleting and resetting must all reach the screens.
    func testStudyDataFollowsSaves() async throws {
        let context = container.mainContext
        let bank = QuestionBank(context: context)
        let study = StudyData(container: container, bank: bank)
        let service = StudyService(context: context)
        let infos = bank.level(1).infos.filter { study.level(1).progress[$0.id] == nil }.prefix(2)
        let questions = bank.level(1).questions(for: infos)
        let attempts = study.level(1).overall.attempts

        let quiz = QuizViewModel(title: "Quiz", questions: questions)
        quiz.select(questions[0].correctIndex)
        quiz.submit(using: service)
        try await waitUntil { study.level(1).inProgressQuizzes.first?.answered == 1 }
        XCTAssertEqual(study.level(1).inProgressQuizzes.first?.correct, 1)
        XCTAssertEqual(study.level(1).overall.attempts, attempts + 1)
        XCTAssertEqual(StatisticsCalculator.streak(study.level(1).days), 1)
        XCTAssertEqual(StatisticsCalculator.dailyActivity(study.level(1).days).last?.count, 1)

        quiz.next(using: service)
        quiz.select((questions[1].correctIndex + 1) % 3)
        quiz.submit(using: service)
        try await waitUntil { study.level(1).completedQuizzes.count == 1 }
        XCTAssertTrue(study.level(1).inProgressQuizzes.isEmpty)
        XCTAssertTrue(study.level(1).incorrectIDs.contains(questions[1].id))

        let info = try XCTUnwrap(study.level(1).completedQuizzes.first)
        XCTAssertEqual(service.session(for: info, in: bank.level(1))?.questions.map(\.id), questions.map(\.id))
        service.deleteSavedQuiz(id: info.id)
        study.refreshNow()
        XCTAssertTrue(study.level(1).completedQuizzes.isEmpty)

        try service.resetAllProgress()
        try await waitUntil { study.studiedCount == 0 }
        XCTAssertTrue(study.level(1).days.isEmpty)
    }

    func testBankReloadPicksUpImportedQuestions() throws {
        let context = container.mainContext
        let bank = QuestionBank(context: context)
        let study = StudyData(container: container, bank: bank)
        let count = bank.totalCount
        context.insert(Question(id: "NEW-1", topicName: Topic.ethics.rawValue, text: "New",
                                answers: ["A", "B", "C"], correctIndex: 0))
        try context.save()
        bank.reload()
        study.refreshNow()
        XCTAssertEqual(bank.totalCount, count + 1)
        XCTAssertNotNil(bank.level(1).byID["NEW-1"])
        XCTAssertEqual(study.level(1).overall.totalQuestions, bank.level(1).infos.count)
    }

    /// Full refresh of the prepared data. Normally runs off the main thread.
    func testStudyDataRefreshPerformance() throws {
        let study = StudyData(container: container, bank: QuestionBank(context: container.mainContext))
        measure { study.refreshNow() }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(condition(), "Timed out")
    }
}
