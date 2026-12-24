import Foundation

/// Performance numbers for one topic (or for everything).
struct TopicStats: Identifiable, Sendable {
    let topic: Topic?
    var totalQuestions = 0
    /// Questions answered at least once.
    var answeredQuestions = 0
    /// Questions whose most recent answer was correct.
    var masteredQuestions = 0
    var attempts = 0
    var correctAttempts = 0
    var bookmarked = 0
    var needsReview = 0

    var id: String { topic?.rawValue ?? "all" }

    /// Share of the question bank you have answered at least once.
    var coverage: Double { totalQuestions == 0 ? 0 : Double(answeredQuestions) / Double(totalQuestions) }
    /// Share of the question bank whose latest answer is correct.
    var mastery: Double { totalQuestions == 0 ? 0 : Double(masteredQuestions) / Double(totalQuestions) }
    /// Share of all submitted answers that were correct.
    var accuracy: Double { attempts == 0 ? 0 : Double(correctAttempts) / Double(attempts) }
}

/// Turns raw questions + progress records into statistics for the UI.
enum StatisticsCalculator {

    static func topicStats(questions: [QuestionInfo], progress: [String: ProgressInfo]) -> [TopicStats] {
        var stats = Dictionary(uniqueKeysWithValues: Topic.allCases.map { ($0, TopicStats(topic: $0)) })
        for q in questions {
            guard let topic = q.topic else { continue }
            stats[topic]?.totalQuestions += 1
            guard let p = progress[q.id] else { continue }
            if p.timesAnswered > 0 { stats[topic]?.answeredQuestions += 1 }
            if p.lastAnswerCorrect == true { stats[topic]?.masteredQuestions += 1 }
            stats[topic]?.attempts += p.timesAnswered
            stats[topic]?.correctAttempts += p.timesCorrect
            if p.isBookmarked { stats[topic]?.bookmarked += 1 }
            if p.needsReview { stats[topic]?.needsReview += 1 }
        }
        return Topic.allCases.compactMap { stats[$0] }
    }

    static func overall(_ topics: [TopicStats]) -> TopicStats {
        topics.reduce(into: TopicStats(topic: nil)) { total, t in
            total.totalQuestions += t.totalQuestions
            total.answeredQuestions += t.answeredQuestions
            total.masteredQuestions += t.masteredQuestions
            total.attempts += t.attempts
            total.correctAttempts += t.correctAttempts
            total.bookmarked += t.bookmarked
            total.needsReview += t.needsReview
        }
    }

    struct DayCount: Sendable {
        var count = 0
        var correct = 0
    }

    /// Groups answers by calendar day.
    static func dayCounts(_ answers: [(date: Date, isCorrect: Bool)],
                          calendar: Calendar = .current) -> [Date: DayCount] {
        answers.reduce(into: [:]) { days, answer in
            let day = calendar.startOfDay(for: answer.date)
            days[day, default: DayCount()].count += 1
            if answer.isCorrect { days[day]?.correct += 1 }
        }
    }

    /// Number of answers per day for the last `days` days (oldest first).
    static func dailyActivity(_ dayCounts: [Date: DayCount], days: Int = 14,
                              calendar: Calendar = .current) -> [(date: Date, count: Int, correct: Int)] {
        let today = calendar.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let b = dayCounts[d] ?? DayCount()
            return (d, b.count, b.correct)
        }
    }

    /// Consecutive days (ending today or yesterday) with at least one answer.
    static func streak(_ dayCounts: [Date: DayCount], calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: .now)
        if dayCounts[day] == nil {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day), dayCounts[y] != nil else { return 0 }
            day = y
        }
        var count = 0
        while dayCounts[day] != nil {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    /// Exam-Weighted Readiness Score: weights each attempted topic's accuracy
    /// by the exam weight midpoint for the given CFA level.
    static func weightedReadiness(topics: [TopicStats], level: Int) -> Double? {
        var weightedSum = 0.0
        var totalWeight = 0.0
        for t in topics {
            guard let topic = t.topic, t.attempts > 0 else { continue }
            let w = topic.examWeightMidpoint(level: level)
            weightedSum += t.accuracy * w
            totalWeight += w
        }
        guard totalWeight > 0 else { return nil }
        return weightedSum / totalWeight
    }

    /// Estimated exam-score gain if this topic is lifted from its current accuracy to 80%.
    /// Topics with high exam weight and low accuracy rank highest.
    static func priorityScoreGain(for stat: TopicStats, level: Int) -> Double {
        guard let topic = stat.topic else { return 0 }
        let baseline = stat.attempts == 0 ? 0.50 : stat.accuracy
        return max(0, 0.80 - baseline) * topic.examWeightMidpoint(level: level)
    }

    /// Returns the highest-impact topic to drill next (high exam weight + lowest accuracy).
    static func weakestHighWeightTopic(in topics: [TopicStats], level: Int) -> TopicStats? {
        topics
            .filter { $0.totalQuestions > 0 && $0.topic != nil }
            .max { priorityScoreGain(for: $0, level: level) < priorityScoreGain(for: $1, level: level) }
    }
}
