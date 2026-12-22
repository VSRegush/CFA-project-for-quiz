import SwiftUI
import SwiftData
import Charts

/// V2 Statistics: Exam-Weighted Readiness, 14-day Correct vs. Incorrect stacked chart,
/// and Topic Breakdown sortable by Curriculum Order or Priority Score Gain.
struct StatisticsView: View {
    enum SortMode: String, CaseIterable {
        case curriculum = "Curriculum Order"
        case priority = "Priority: Score Gain"
    }

    @Query private var allQuestions: [Question]
    @Query private var allProgress: [QuestionProgress]
    @Query private var allRecords: [AnswerRecord]
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var sortMode: SortMode = .curriculum

    private var questions: [Question] {
        allQuestions.filter { $0.level == selectedLevel }
    }

    private var levelQuestionIDs: Set<String> {
        Set(questions.map(\.id))
    }

    private var progress: [QuestionProgress] {
        let ids = levelQuestionIDs
        return allProgress.filter { ids.contains($0.questionID) }
    }

    private var records: [AnswerRecord] {
        let ids = levelQuestionIDs
        return allRecords.filter { ids.contains($0.questionID) }
    }

    private var topicStats: [TopicStats] {
        StatisticsCalculator.topicStats(questions: questions, progress: progress)
    }

    private var sortedTopics: [TopicStats] {
        switch sortMode {
        case .curriculum:
            return topicStats
        case .priority:
            return topicStats.sorted {
                StatisticsCalculator.priorityScoreGain(for: $0) > StatisticsCalculator.priorityScoreGain(for: $1)
            }
        }
    }

    private var overall: TopicStats {
        StatisticsCalculator.overall(topicStats)
    }

    private var weightedReadiness: Double? {
        StatisticsCalculator.weightedReadiness(topics: topicStats)
    }

    private var daily: [(date: Date, count: Int, correct: Int)] {
        StatisticsCalculator.dailyActivity(records: records, days: 14)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Statistics")
                    .font(.system(size: 28, weight: .bold))
                    .padding(.top, 4)

                summaryGrid
                activityChart
                topicTable
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 960)
            .frame(maxWidth: .infinity)
        }
        .background(Color.screenBackground)
        .navigationTitle("Statistics")
        .toolbar(.hidden, for: .navigationBar)
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(title: "Weighted Readiness",
                     value: weightedReadiness.map(percent) ?? "—",
                     systemImage: "target",
                     tint: (weightedReadiness ?? 0) >= 0.7 ? .correct : .brand)
            StatTile(title: "Total Answered", value: "\(overall.attempts)",
                     systemImage: "checkmark.square", tint: .brand)
            StatTile(title: "Bank Coverage",
                     value: "\(overall.answeredQuestions) / \(overall.totalQuestions)",
                     systemImage: "books.vertical", tint: .brand)
            StatTile(title: "Bookmarked", value: "\(overall.bookmarked)",
                     systemImage: "bookmark.fill", tint: .warning)
        }
    }

    private var activityChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Last 14 Days")
                    .font(.headline)
                Spacer()
                HStack(spacing: 12) {
                    Label("Correct", systemImage: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.correct)
                    Label("Incorrect", systemImage: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.incorrect)
                }
            }

            if records.isEmpty {
                Text("Answer a few questions to see your daily study activity here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                Chart {
                    ForEach(daily, id: \.date) { item in
                        BarMark(
                            x: .value("Day", item.date, unit: .day),
                            y: .value("Correct", item.correct)
                        )
                        .foregroundStyle(Color.correct)
                        .cornerRadius(3)

                        BarMark(
                            x: .value("Day", item.date, unit: .day),
                            y: .value("Incorrect", max(0, item.count - item.correct))
                        )
                        .foregroundStyle(Color.incorrect.opacity(0.75))
                        .cornerRadius(3)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 3)) {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 180)
            }
        }
        .padding(18)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
    }

    private var topicTable: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Accuracy by Topic")
                    .font(.headline)
                Spacer()
                Picker("Sort", selection: $sortMode) {
                    ForEach(SortMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 310)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(sortedTopics.enumerated()), id: \.element.id) { index, stat in
                    if let topic = stat.topic {
                        let impact = StatisticsCalculator.priorityScoreGain(for: stat) * 100
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(topic.rawValue)
                                    .font(.subheadline.weight(.medium))
                                Text(topic.examWeight)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.elevatedSurface, in: Capsule())
                                Spacer()
                                if sortMode == .priority && impact >= 0.5 {
                                    Text(String(format: "+%.1f%% impact", impact))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.warning)
                                }
                                Text(stat.attempts == 0 ? "—" : percent(stat.accuracy))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(
                                        stat.attempts == 0 ? .secondary
                                        : (stat.accuracy >= 0.7 ? Color.correct : Color.incorrect)
                                    )
                                    .monospacedDigit()
                            }
                            ProgressBar(
                                value: stat.attempts == 0 ? 0 : stat.accuracy,
                                tint: stat.accuracy >= 0.7 ? .correct : .brand,
                                height: 6
                            )
                            HStack {
                                Text("Covered: \(stat.answeredQuestions)/\(stat.totalQuestions)")
                                Spacer()
                                Text("Attempts: \(stat.attempts)")
                                if stat.needsReview > 0 {
                                    Text("· \(stat.needsReview) to review")
                                        .foregroundStyle(Color.incorrect)
                                }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .padding()

                        if index < sortedTopics.count - 1 {
                            Divider().padding(.leading)
                        }
                    }
                }
            }
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                    .stroke(Color.hairline, lineWidth: 1)
            )
        }
    }
}
