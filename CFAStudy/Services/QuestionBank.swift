import Foundation
import Observation
import SwiftData

/// Plain-value summary of a `Question`: enough for counting, filtering and grouping.
struct QuestionInfo: Sendable {
    let id: String
    let level: Int
    /// Position in the question bank.
    let order: Int
    let topicName: String
    let topic: Topic?
    let reading: String
    let module: String
    let correctIndex: Int
}

/// In-memory index of the question bank, shared by every screen.
///
/// Question content only changes when a file is imported, so it is fetched once
/// and reused instead of being re-queried each time a section opens.
/// Call `reload()` after every import, then `StudyData.refreshNow()`.
@MainActor
@Observable
final class QuestionBank {
    /// All questions of one CFA level.
    struct Level {
        var questions: [Question] = []
        var byID: [String: Question] = [:]
        var infos: [QuestionInfo] = []
        /// Keyed by `Question.topicName`.
        var infosByTopicName: [String: [QuestionInfo]] = [:]

        func infos(in topic: Topic) -> [QuestionInfo] { infosByTopicName[topic.rawValue] ?? [] }

        func questions(for infos: some Sequence<QuestionInfo>) -> [Question] {
            infos.compactMap { byID[$0.id] }
        }

        func questions(for ids: [String]) -> [Question] { ids.compactMap { byID[$0] } }
    }

    private(set) var infoByID: [String: QuestionInfo] = [:]
    private var levels: [Int: Level] = [:]
    @ObservationIgnored private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
        reload()
    }

    var totalCount: Int { infoByID.count }

    func level(_ number: Int) -> Level { levels[number] ?? Level() }

    func reload() {
        let all = (try? context.fetch(FetchDescriptor<Question>())) ?? []
        var built: [Int: Level] = [:]
        var index: [String: QuestionInfo] = [:]
        index.reserveCapacity(all.count)
        for (order, q) in all.enumerated() {
            let topicName = q.topicName
            let info = QuestionInfo(id: q.id, level: q.level, order: order, topicName: topicName,
                                    topic: Topic.from(topicName), reading: q.reading,
                                    module: q.module, correctIndex: q.correctIndex)
            index[info.id] = info
            built[info.level, default: Level()].questions.append(q)
            built[info.level]?.byID[info.id] = q
            built[info.level]?.infos.append(info)
            built[info.level]?.infosByTopicName[topicName, default: []].append(info)
        }
        levels = built
        infoByID = index
    }
}
