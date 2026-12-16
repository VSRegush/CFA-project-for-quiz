import Foundation

/// Performance numbers for one topic (or for everything).
struct TopicStats: Identifiable {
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

    static func topicStats(questions: [Question], progress: [QuestionProgress]) -> [TopicStats] {
        var stats = Dictionary(uniqueKeysWithValues: Topic.allCases.map { ($0, TopicStats(topic: $0)) })
        let progressByID = Dictionary(progress.map { ($0.questionID, $0) },
                                      uniquingKeysWith: { first, _ in first })
        for q in questions {
            guard let topic = q.topic else { continue }
            stats[topic]?.totalQuestions += 1
            guard let p = progressByID[q.id] else { continue }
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

    /// Number of answers per day for the last `days` days (oldest first).
    static func dailyActivity(records: [AnswerRecord], days: Int = 14,
                              calendar: Calendar = .current) -> [(date: Date, count: Int, correct: Int)] {
        let today = calendar.startOfDay(for: .now)
        var buckets: [Date: (Int, Int)] = [:]
        for r in records {
            let d = calendar.startOfDay(for: r.date)
            var b = buckets[d] ?? (0, 0)
            b.0 += 1
            if r.isCorrect { b.1 += 1 }
            buckets[d] = b
        }
        return (0..<days).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let b = buckets[d] ?? (0, 0)
            return (d, b.0, b.1)
        }
    }

    /// Consecutive days (ending today or yesterday) with at least one answer.
    static func streak(records: [AnswerRecord], calendar: Calendar = .current) -> Int {
        let days = Set(records.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: .now)
        if !days.contains(day) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day), days.contains(y) else { return 0 }
            day = y
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    /// Exam-Weighted Readiness Score: weights each attempted topic's accuracy
    /// by its official CFA Level I exam weight midpoint.
    static func weightedReadiness(topics: [TopicStats]) -> Double? {
        var weightedSum = 0.0
        var totalWeight = 0.0
        for t in topics {
            guard let topic = t.topic, t.attempts > 0 else { continue }
            let w = topic.examWeightMidpoint
            weightedSum += t.accuracy * w
            totalWeight += w
        }
        guard totalWeight > 0 else { return nil }
        return weightedSum / totalWeight
    }

    /// Estimated exam-score gain if this topic is lifted from its current accuracy to 80%.
    /// Topics with high exam weight and low accuracy rank highest.
    static func priorityScoreGain(for stat: TopicStats) -> Double {
        guard let topic = stat.topic else { return 0 }
        let baseline = stat.attempts == 0 ? 0.50 : stat.accuracy
        return max(0, 0.80 - baseline) * topic.examWeightMidpoint
    }

    /// Returns the highest-impact topic to drill next (high exam weight + lowest accuracy).
    static func weakestHighWeightTopic(in topics: [TopicStats]) -> TopicStats? {
        topics
            .filter { $0.totalQuestions > 0 && $0.topic != nil }
            .max { priorityScoreGain(for: $0) < priorityScoreGain(for: $1) }
    }
}
