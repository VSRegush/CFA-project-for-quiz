import SwiftUI
import SwiftData

/// V2 Study Dashboard: Exam-Weighted Readiness, 2-column Bento layout on iPad/Mac,
/// elevated In-Progress Quizzes, Smart Next Step drill, and 10 CFA Topics.
struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query private var allQuestions: [Question]
    @Query private var allProgress: [QuestionProgress]
    @Query private var allRecords: [AnswerRecord]
    @Query(sort: \SavedQuiz.updatedAt, order: .reverse) private var allSavedQuizzes: [SavedQuiz]

    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @AppStorage(CFATheme.PrefKeys.hasExamDate) private var hasExamDate = false
    @AppStorage(CFATheme.PrefKeys.examDateEpoch) private var examDateEpoch: Double = 0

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

    private var savedQuizzes: [SavedQuiz] {
        let ids = levelQuestionIDs
        return allSavedQuizzes.filter { quiz in
            guard let first = quiz.questionIDs.first else { return false }
            return ids.contains(first)
        }
    }

    @State private var activeSession: QuizSession?
    @State private var flashcardSession: QuizSession?
    @State private var showSessionBuilder = false
    @State private var useTwoColumns = false
    @State private var isCompactWidth = false
    @State private var snapshot = DashboardSnapshot.empty

    private struct DashboardSnapshot {
        var topicStats: [TopicStats] = []
        var overall: TopicStats = StatisticsCalculator.overall([])
        var weightedReadiness: Double? = nil
        var streakDays: Int = 0
        var dueCardsCount: Int = 0
        var weakestTopic: TopicStats? = nil
        var inProgressQuizzes: [(quiz: SavedQuiz, correct: Int)] = []
        var completedQuizzes: [(quiz: SavedQuiz, correct: Int)] = []

        static let empty = DashboardSnapshot()
    }

    private var dataSignature: Int {
        var h = Hasher()
        h.combine(selectedLevel)
        h.combine(allQuestions.count)
        h.combine(allProgress.count)
        h.combine(allRecords.count)
        h.combine(allSavedQuizzes.count)
        for p in progress {
            h.combine(p.timesAnswered)
            h.combine(p.timesCorrect)
            h.combine(p.isBookmarked)
            h.combine(p.needsReview)
        }
        for q in savedQuizzes {
            h.combine(q.id)
            h.combine(q.updatedAt)
            h.combine(q.completedAt)
            h.combine(q.elapsedSeconds)
        }
        return h.finalize()
    }

    private func rebuildSnapshot() {
        let stats = StatisticsCalculator.topicStats(questions: questions, progress: progress)
        let overall = StatisticsCalculator.overall(stats)
        let weighted = StatisticsCalculator.weightedReadiness(topics: stats)
        let streak = StatisticsCalculator.streak(records: records)
        let now = Date.now
        let due = progress.filter { ($0.fsrsDueDate ?? .distantFuture) <= now }.count
        let weakest = StatisticsCalculator.weakestHighWeightTopic(in: stats)

        let byID = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func correctCount(_ quiz: SavedQuiz) -> Int {
            quiz.submittedAnswers.reduce(0) { acc, pair in
                acc + (byID[pair.key]?.correctIndex == pair.value ? 1 : 0)
            }
        }

        let inProg = savedQuizzes
            .filter { !$0.isCompleted && !$0.questionIDs.isEmpty }
            .map { ($0, correctCount($0)) }
        let comp = savedQuizzes
            .filter { $0.isCompleted && !$0.questionIDs.isEmpty }
            .prefix(5)
            .map { ($0, correctCount($0)) }

        snapshot = DashboardSnapshot(
            topicStats: stats,
            overall: overall,
            weightedReadiness: weighted,
            streakDays: streak,
            dueCardsCount: due,
            weakestTopic: weakest,
            inProgressQuizzes: inProg,
            completedQuizzes: comp
        )
    }

    private var daysUntilExam: Int? {
        guard hasExamDate, examDateEpoch > 0 else { return nil }
        let target = Date(timeIntervalSince1970: examDateEpoch)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                   to: Calendar.current.startOfDay(for: target)).day
        return max(0, days ?? 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isCompactWidth ? 12 : 16) {
                // Header aligned flush with the cards below + Duolingo-style top-right streak
                HStack(alignment: .center, spacing: 10) {
                    Text("Study Dashboard")
                        .font(.system(size: isCompactWidth ? 23 : 28, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()

                    // Duolingo-style Streak indicator
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(snapshot.streakDays > 0 ? Color.warning : .secondary)
                        Text("\(snapshot.streakDays)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(snapshot.streakDays > 0 ? Color.warning : .secondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        snapshot.streakDays > 0 ? Color.warningTint : Color.elevatedSurface,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(
                            snapshot.streakDays > 0 ? Color.warning.opacity(0.45) : Color.hairline,
                            lineWidth: 1
                        )
                    )
                    .help("\(snapshot.streakDays)-day study streak")

                    if let days = daysUntilExam {
                        Label("\(days)d", systemImage: "calendar")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.brandTint, in: Capsule())
                    }
                }
                .padding(.top, 2)

                if useTwoColumns {
                    // 2-column Bento Layout only when there is ample width (>= 920pt)
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 14) {
                            readinessHeroCard
                            kpiStrip
                            if !snapshot.inProgressQuizzes.isEmpty { inProgressSection }
                            smartNextStepCard
                            startSessionButton
                            if !snapshot.completedQuizzes.isEmpty { recentCompletedSection }
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 14) {
                            topicProgressSection
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    // Compact single-column layout for iPhone Pro Max & narrow Mac windows
                    VStack(spacing: isCompactWidth ? 12 : 14) {
                        readinessHeroCard
                        kpiStrip
                        if !snapshot.inProgressQuizzes.isEmpty { inProgressSection }
                        smartNextStepCard
                        startSessionButton
                        topicProgressSection
                        if !snapshot.completedQuizzes.isEmpty { recentCompletedSection }
                    }
                }
            }
            .frame(maxWidth: useTwoColumns ? 1220 : 760)
            .padding(.horizontal, isCompactWidth ? 14 : 22)
            .padding(.vertical, isCompactWidth ? 10 : 14)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 920
        } action: { newValue in
            if useTwoColumns != newValue { useTwoColumns = newValue }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < 520
        } action: { newValue in
            if isCompactWidth != newValue { isCompactWidth = newValue }
        }
        .onAppear { rebuildSnapshot() }
        .onChange(of: dataSignature) { _, _ in rebuildSnapshot() }
        .background(Color.screenBackground)
        .navigationTitle("Study Dashboard")
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSessionBuilder) {
            NewStudySessionSheet(questions: questions, progress: progress) { session in
                showSessionBuilder = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    activeSession = session
                }
            }
        }
        .fullScreenCover(item: $activeSession) { session in
            NavigationStack {
                QuestionView(title: session.title,
                             questions: session.questions,
                             savedQuiz: session.savedQuiz)
            }
        }
        .fullScreenCover(item: $flashcardSession) { session in
            FlashcardSessionView(title: session.title, cards: session.questions)
        }
    }

    // MARK: - Cards

    private var readinessHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Exam-Weighted Readiness")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(snapshot.weightedReadiness.map(percent) ?? "—")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize()
                        if let r = snapshot.weightedReadiness {
                            Text(r >= 0.70 ? "≥70% Target" : "Target 70%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(r >= 0.70 ? Color.correct : Color.warning)
                                .fixedSize()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background((r >= 0.70 ? Color.correctTint : Color.warningTint), in: Capsule())
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("QBank Coverage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(percent(snapshot.overall.coverage))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                    Text("\(snapshot.overall.answeredQuestions) / \(snapshot.overall.totalQuestions) used")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ProgressBar(value: snapshot.overall.coverage, tint: .brand, height: 8)
        }
        .padding(18)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
    }

    private var kpiStrip: some View {
        HStack(spacing: 10) {
            StatTile(title: "Mastered",
                     value: "\(snapshot.overall.masteredQuestions)",
                     systemImage: "checkmark.seal.fill", tint: .correct)

            Button {
                let qs = SessionBuilder.questions(from: questions, progress: progress,
                                                  filter: .incorrect, limit: nil)
                if !qs.isEmpty {
                    activeSession = QuizSession(title: "Review Incorrect", questions: qs)
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    StatTile(title: "To Review",
                             value: "\(snapshot.overall.needsReview)",
                             systemImage: "arrow.counterclockwise", tint: .incorrect)
                    if snapshot.overall.needsReview > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(snapshot.overall.needsReview == 0)
        }
    }

    @ViewBuilder
    private var smartNextStepCard: some View {
        if let weak = snapshot.weakestTopic, let topic = weak.topic {
            HStack(spacing: 12) {
                Image(systemName: "lightbulb.fill")
                    .font(.title3)
                    .foregroundStyle(Color.warning)
                    .frame(width: 36, height: 36)
                    .background(Color.warningTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Highest-Impact Topic (\(topic.examWeight))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(weak.attempts == 0
                         ? "Start \(topic.shortName) — high exam weight"
                         : "\(topic.shortName): \(percent(weak.accuracy)) score · lift to boost readiness")
                        .font(.subheadline.weight(.medium))
                }

                Spacer()

                Button("Drill 15") {
                    let pool = questions.filter { $0.topicName == topic.rawValue }
                    let qs = SessionBuilder.smartSession(from: pool, progress: progress, size: 15)
                    if !qs.isEmpty {
                        activeSession = QuizSession(title: "\(topic.shortName) Drill", questions: qs)
                    }
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(CFATheme.Colors.onBrand)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.brand, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                    .stroke(Color.warning.opacity(0.65), lineWidth: 1)
            )
        }
    }

    private var inProgressSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In-Progress Quizzes")
                .font(.headline)
                .padding(.horizontal, 4)

            VStack(spacing: 10) {
                ForEach(snapshot.inProgressQuizzes, id: \.quiz.id) { item in
                    let quiz = item.quiz
                    let total = quiz.questionIDs.count
                    let answered = quiz.answeredCount
                    let correct = item.correct
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(quiz.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 8) {
                                Text("\(answered)/\(total) answered")
                                if answered > 0 {
                                    Text("· \(correct)/\(answered) correct")
                                        .foregroundStyle(Color.correct)
                                }
                                Text("· \(formatDuration(quiz.elapsedSeconds))")
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            ProgressBar(value: total == 0 ? 0 : Double(answered) / Double(total), height: 5)
                        }

                        Button("Resume") {
                            open(savedQuiz: quiz)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(role: .destructive) {
                            context.delete(quiz)
                            try? context.save()
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Discard saved quiz")
                    }
                    .padding()
                    .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    private var startSessionButton: some View {
        Button {
            showSessionBuilder = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                Text("Start New Study Session")
                    .fontWeight(.semibold)
            }
            .foregroundStyle(CFATheme.Colors.onBrand)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                questions.isEmpty ? Color.secondary.opacity(0.3) : Color.brand,
                in: RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(questions.isEmpty)
    }

    private var recentCompletedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent Completed Quizzes")
                .font(.headline)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(snapshot.completedQuizzes.enumerated()), id: \.element.quiz.id) { idx, item in
                    let quiz = item.quiz
                    let total = quiz.questionIDs.count
                    let correct = item.correct
                    let pct = total == 0 ? 0 : Int((Double(correct) / Double(total) * 100).rounded())

                    Button {
                        open(savedQuiz: quiz)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(quiz.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                HStack(spacing: 8) {
                                    Text("\(correct)/\(total) pts")
                                    Text("· \(formatDuration(quiz.elapsedSeconds))")
                                    if let done = quiz.completedAt {
                                        Text("· \(done.formatted(date: .abbreviated, time: .shortened))")
                                    }
                                }
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(pct)%")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(pct >= 70 ? Color.correct : Color.brand)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background((pct >= 70 ? Color.correctTint : Color.brandTint),
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < snapshot.completedQuizzes.count - 1 {
                        Divider().padding(.leading)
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

    private var topicProgressSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("10 Curriculum Topics")
                    .font(.headline)
                Spacer()
                Text("Exam Weight")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            Divider()

            VStack(spacing: 0) {
                ForEach(Array(snapshot.topicStats.enumerated()), id: \.element.id) { index, stat in
                    if let topic = stat.topic {
                        Button {
                            let pool = questions.filter { $0.topicName == topic.rawValue }
                            let qs = SessionBuilder.smartSession(from: pool, progress: progress, size: 20)
                            if !qs.isEmpty {
                                activeSession = QuizSession(title: topic.shortName, questions: qs)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TopicIcon(topic: topic)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(topic.rawValue)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(topic.examWeight)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.elevatedSurface, in: Capsule())
                                        Spacer()
                                        Text("\(stat.answeredQuestions)/\(stat.totalQuestions)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Text(stat.attempts == 0 ? "—" : percent(stat.accuracy))
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(
                                                stat.attempts == 0 ? .secondary
                                                : (stat.accuracy >= 0.7 ? Color.correct : Color.incorrect)
                                            )
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(
                                                stat.attempts == 0 ? Color.elevatedSurface
                                                : (stat.accuracy >= 0.7 ? Color.correctTint : Color.incorrectTint),
                                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            )
                                    }
                                    ProgressBar(value: stat.coverage, height: 5)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(stat.totalQuestions == 0)

                        if index < snapshot.topicStats.count - 1 {
                            Divider().padding(.leading, 60)
                        }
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

    private func open(savedQuiz: SavedQuiz) {
        let map = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = savedQuiz.questionIDs.compactMap { map[$0] }
        guard !ordered.isEmpty else { return }
        activeSession = QuizSession(title: savedQuiz.title, questions: ordered, savedQuiz: savedQuiz)
    }
}

/// Interactive second screen for configuring a custom study session from the Dashboard:
/// choose question status filter (Unanswered / Answered / Incorrect / Bookmarked / All),
/// select one or more CFA topics, and pick the exact number of questions.
private struct NewStudySessionSheet: View {
    enum PoolFilter: String, CaseIterable, Identifiable {
        case unanswered = "Unanswered"
        case all = "All"
        case answered = "Answered"
        case incorrect = "Incorrect"
        case bookmarked = "Bookmarked"

        var id: String { rawValue }
    }

    let questions: [Question]
    let progress: [QuestionProgress]
    let onStart: (QuizSession) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filter: PoolFilter = .unanswered
    @State private var selectedTopics: Set<Topic> = Set(Topic.allCases)
    @State private var questionCount: Int = 20
    @State private var useAllMatching: Bool = false

    private let presets = [10, 20, 30, 50, 90]

    private var progressByID: [String: QuestionProgress] {
        Dictionary(progress.map { ($0.questionID, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func matchesFilter(_ q: Question, map: [String: QuestionProgress]) -> Bool {
        let p = map[q.id]
        switch filter {
        case .all: return true
        case .unanswered: return (p?.timesAnswered ?? 0) == 0
        case .answered: return (p?.timesAnswered ?? 0) > 0
        case .incorrect: return p?.needsReview == true
        case .bookmarked: return p?.isBookmarked == true
        }
    }

    private var filteredPool: [Question] {
        let map = progressByID
        let allowed = Set(selectedTopics.map(\.rawValue))
        return questions.filter { allowed.contains($0.topicName) && matchesFilter($0, map: map) }
    }

    private func countForTopic(_ topic: Topic, map: [String: QuestionProgress]) -> Int {
        questions.reduce(0) { acc, q in
            acc + (q.topicName == topic.rawValue && matchesFilter(q, map: map) ? 1 : 0)
        }
    }

    private var effectiveCount: Int {
        let avail = filteredPool.count
        if avail == 0 { return 0 }
        return useAllMatching ? avail : min(questionCount, avail)
    }

    private var sessionTitle: String {
        let n = effectiveCount
        if selectedTopics.count == 1, let only = selectedTopics.first {
            return "\(only.shortName) (\(n))"
        }
        if selectedTopics.count == Topic.allCases.count {
            return filter == .all ? "Mixed Study (\(n))" : "\(filter.rawValue) Mix (\(n))"
        }
        return "\(selectedTopics.count) Topics · \(filter.rawValue) (\(n))"
    }

    var body: some View {
        let map = progressByID
        let avail = filteredPool.count

        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // 1. Question Status Filter
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Question Status")
                                .font(.headline)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(PoolFilter.allCases) { mode in
                                        let isSelected = filter == mode
                                        Button {
                                            filter = mode
                                        } label: {
                                            Text(mode.rawValue)
                                                .font(.subheadline.weight(.semibold))
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 8)
                                                .background(
                                                    isSelected ? Color.brand : Color.elevatedSurface,
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(isSelected ? .white : .primary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        // 2. Number of Questions
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Number of Questions")
                                    .font(.headline)
                                Spacer()
                                Text("\(avail) available")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 8) {
                                ForEach(presets, id: \.self) { n in
                                    let active = !useAllMatching && questionCount == n
                                    Button {
                                        useAllMatching = false
                                        questionCount = n
                                    } label: {
                                        Text("\(n)")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .background(
                                                active ? Color.brand : Color.elevatedSurface,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            )
                                            .foregroundStyle(active ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    useAllMatching = true
                                } label: {
                                    Text("All")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            useAllMatching ? Color.brand : Color.elevatedSurface,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .foregroundStyle(useAllMatching ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }

                            if !useAllMatching && avail > 0 {
                                Stepper(value: $questionCount, in: 1...max(1, avail), step: 5) {
                                    HStack {
                                        Text("Custom count:")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Text("\(min(questionCount, avail)) questions")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Color.hairline, lineWidth: 1)
                                )
                            }
                        }

                        // 3. Topics Multi-Select
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Topics (\(selectedTopics.count)/\(Topic.allCases.count))")
                                    .font(.headline)
                                Spacer()
                                Button(selectedTopics.count == Topic.allCases.count ? "Clear All" : "Select All") {
                                    if selectedTopics.count == Topic.allCases.count {
                                        selectedTopics.removeAll()
                                    } else {
                                        selectedTopics = Set(Topic.allCases)
                                    }
                                }
                                .font(.caption.weight(.semibold))
                            }

                            VStack(spacing: 0) {
                                ForEach(Array(Topic.allCases.enumerated()), id: \.element.id) { idx, topic in
                                    let isOn = selectedTopics.contains(topic)
                                    let topicAvail = countForTopic(topic, map: map)

                                    Button {
                                        if isOn {
                                            selectedTopics.remove(topic)
                                        } else {
                                            selectedTopics.insert(topic)
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: isOn ? "checkmark.square.fill" : "square")
                                                .font(.title3)
                                                .foregroundStyle(isOn ? Color.brand : .secondary)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(topic.rawValue)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text("Exam weight \(topic.examWeight)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer()

                                            Text("\(topicAvail)")
                                                .font(.caption.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(topicAvail > 0 ? .primary : .secondary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Color.elevatedSurface, in: Capsule())
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < Topic.allCases.count - 1 {
                                        Divider().padding(.leading, 46)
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
                    .padding(20)
                }

                // Pinned Bottom Start Bar
                VStack(spacing: 0) {
                    Divider()
                    Button {
                        let pool = filteredPool.shuffled()
                        let picked = useAllMatching ? pool : Array(pool.prefix(effectiveCount))
                        guard !picked.isEmpty else { return }
                        onStart(QuizSession(title: sessionTitle, questions: picked))
                    } label: {
                        HStack {
                            Image(systemName: "play.fill")
                            Text(effectiveCount > 0
                                 ? "Start Session (\(effectiveCount) Questions)"
                                 : "No Matching Questions")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(effectiveCount == 0)
                    .padding(16)
                    .background(Color.cardBackground)
                }
            }
            .background(Color.screenBackground)
            .navigationTitle("New Study Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .help("Close")
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}
