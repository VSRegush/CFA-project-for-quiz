import XCTest
import SwiftData
@testable import CFAStudy

final class CFAStudyTests: XCTestCase {

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([Question.self, QuestionProgress.self, AnswerRecord.self, SavedQuiz.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    func testDecodeJSONAndUpsertPreservesProgress() throws {
        let json = """
        [
          {
            "id": "FSA-0001",
            "topic": "Financial Statement Analysis",
            "reading": "Inventories",
            "question": "During rising prices, which method yields the highest gross profit?",
            "answers": ["LIFO", "FIFO", "Weighted average"],
            "correctAnswer": 1,
            "explanation": "FIFO results in lower COGS during rising prices.",
            "difficulty": "Medium"
          }
        ]
        """.data(using: .utf8)!

        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        let dtos = try QuestionImporter.decodeJSON(json)
        let first = try QuestionImporter.upsert(dtos, into: context)
        XCTAssertEqual(first.inserted, 1)
        XCTAssertEqual(first.updated, 0)

        let service = StudyService(context: context)
        let q = try XCTUnwrap(try context.fetch(FetchDescriptor<Question>()).first)
        XCTAssertTrue(service.recordAnswer(1, for: q))

        // Re-importing the same question ID updates content without resetting progress.
        let second = try QuestionImporter.upsert(dtos, into: context)
        XCTAssertEqual(second.inserted, 0)
        XCTAssertEqual(second.updated, 1)

        let progress = service.progress(for: q)
        XCTAssertEqual(progress.timesAnswered, 1)
        XCTAssertEqual(progress.timesCorrect, 1)
    }

    func testDecodeCSV() throws {
        let csv = """
        Question_ID,Topic,Reading,LOS,Question,Answer_A,Answer_B,Answer_C,Correct_Answer,Explanation,Formula,Difficulty
        QM-0001,Quantitative Methods,TVM,1.a,"Present value of $10,000 in 5 years at 8%?",$6805.83,$7350.30,$8000.00,A,"PV = 10000 / 1.08^5",PV = FV / (1+r)^n,Medium
        """
        let dtos = try QuestionImporter.decodeCSV(csv)
        XCTAssertEqual(dtos.count, 1)
        XCTAssertEqual(dtos[0].id, "QM-0001")
        XCTAssertEqual(dtos[0].correctAnswer, 0)
        XCTAssertTrue(dtos[0].isValid)
    }

    func testQuizViewModelFlowAndResume() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let q1 = Question(id: "ETH-1", topicName: Topic.ethics.rawValue,
                          text: "Test question 1", answers: ["A", "B", "C"], correctIndex: 2)
        let q2 = Question(id: "ETH-2", topicName: Topic.ethics.rawValue,
                          text: "Test question 2", answers: ["A", "B", "C"], correctIndex: 0)
        context.insert(q1)
        context.insert(q2)
        let service = StudyService(context: context)

        let vm = QuizViewModel(title: "Ethics Quiz", questions: [q1, q2])
        vm.attach(using: service)
        vm.select(0) // wrong
        vm.submit(using: service)
        XCTAssertFalse(vm.wasCorrect)
        XCTAssertEqual(vm.missed.count, 1)
        XCTAssertTrue(service.progress(for: q1).needsReview)

        // Move to question 2 and exit before answering
        vm.next(using: service)
        vm.tick()
        vm.tick()
        vm.persist(using: service)

        // Resume from SavedQuiz
        let saved = try XCTUnwrap(vm.savedQuiz)
        XCTAssertFalse(saved.isCompleted)
        let resumed = QuizViewModel(title: saved.title, questions: [q1, q2], savedQuiz: saved)
        XCTAssertEqual(resumed.index, 1)
        XCTAssertEqual(resumed.elapsedSeconds, 2)
        XCTAssertEqual(resumed.answeredCount, 1)
        XCTAssertEqual(resumed.status(for: q1), .incorrect)
        XCTAssertEqual(resumed.status(for: q2), .unanswered)

        // Answer question 2 -> quiz completes
        resumed.select(0)
        resumed.submit(using: service)
        XCTAssertTrue(resumed.allAnswered)
        XCTAssertNotNil(resumed.completedAt)
    }

    func testExamWeightsDependOnLevel() {
        XCTAssertEqual(Topic.ethics.examWeight(level: 1), "15–20%")
        XCTAssertEqual(Topic.ethics.examWeight(level: 2), "10–15%")
        XCTAssertEqual(Topic.portfolioManagement.examWeight(level: 2), "10–15%")
        XCTAssertEqual(Topic.derivatives.examWeight(level: 2), "5–10%")
        let level2Total = Topic.allCases.reduce(0) { $0 + $1.examWeightMidpoint(level: 2) }
        XCTAssertEqual(level2Total, 1.0, accuracy: 0.0001)

        // The same accuracies give a different readiness score at each level.
        let stats = [TopicStats(topic: .ethics, totalQuestions: 1, attempts: 1, correctAttempts: 1),
                     TopicStats(topic: .quantitative, totalQuestions: 1, attempts: 1, correctAttempts: 0)]
        XCTAssertEqual(StatisticsCalculator.weightedReadiness(topics: stats, level: 1)!, 0.70, accuracy: 0.0001)
        XCTAssertEqual(StatisticsCalculator.weightedReadiness(topics: stats, level: 2)!, 0.625, accuracy: 0.0001)
    }
}
