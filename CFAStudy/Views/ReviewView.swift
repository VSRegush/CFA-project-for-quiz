import SwiftUI
import SwiftData

/// V2 Review Hub: Daily Spaced Repetition (FSRS) Hero Card at the top,
/// followed by topic-grouped Remediation Banks (Incorrect / Bookmarked).
struct ReviewView: View {
    enum BankTab: String, CaseIterable {
        case incorrect = "Incorrect"
        case bookmarked = "Bookmarked"
        case history = "History"
    }

    @Environment(\.modelContext) private var context
    @Query private var allQuestions: [Question]
    @Query private var allProgress: [QuestionProgress]
    @Query(sort: \SavedQuiz.updatedAt, order: .reverse) private var allSavedQuizzes: [SavedQuiz]
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var bankTab: BankTab = .incorrect
    @State private var showTopicDecks = false
    @State private var activeSession: QuizSession?
    @State private var flashcardSession: QuizSession?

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

    private var savedQuizzes: [SavedQuiz] {
        let ids = levelQuestionIDs
        return allSavedQuizzes.filter { quiz in
            guard let first = quiz.questionIDs.first else { return false }
            return ids.contains(first)
        }
    }

    private var progressByID: [String: QuestionProgress] {
        Dictionary(progress.map { ($0.questionID, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var incorrectQuestions: [Question] {
        let map = progressByID
        return questions.filter { map[$0.id]?.needsReview == true }
    }

    private var bookmarkedQuestions: [Question] {
        let map = progressByID
        return questions.filter { map[$0.id]?.isBookmarked == true }
    }

    private var activeBankQuestions: [Question] {
        bankTab == .incorrect ? incorrectQuestions : bookmarkedQuestions
    }

    private var completedQuizzes: [SavedQuiz] {
        savedQuizzes.filter { $0.isCompleted && !$0.questionIDs.isEmpty }
    }

    private var groupedBank: [(topic: Topic, items: [Question])] {
        let byTopic = Dictionary(grouping: activeBankQuestions) { $0.topicName }
        return Topic.allCases.compactMap { topic in
            guard let items = byTopic[topic.rawValue], !items.isEmpty else { return nil }
            return (topic, items)
        }
    }

    private var dueCount: Int {
        let now = Date.now
        return progress.filter { ($0.fsrsDueDate ?? .distantFuture) <= now }.count
    }

    private var dueFlashcards: [Question] {
        let now = Date.now
        let map = progressByID
        let due = questions.filter { (map[$0.id]?.fsrsDueDate ?? .distantFuture) <= now }
        if !due.isEmpty { return due.shuffled() }
        let priority = questions.filter { q in
            let p = map[q.id]
            return p?.needsReview == true || p?.isBookmarked == true
        }
        if !priority.isEmpty { return Array(priority.shuffled().prefix(20)) }
        return Array(questions.shuffled().prefix(20))
    }

    var body: some View {
        List {
            Section {
                Text("Review Hub")
                    .font(.system(size: 28, weight: .bold))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
            }

            // Daily Spaced Repetition (FSRS) Hero
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("DAILY SPACED REPETITION (FSRS)")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(Color.brand)
                            Text(dueCount > 0 ? "\(dueCount) Cards Due Today" : "Build Your FSRS Schedule")
                                .font(.title3.weight(.bold))
                            Text(dueCount > 0
                                 ? "Estimated \(max(2, dueCount / 3)) min · Active recall review"
                                 : "Review 20 cards to schedule your first spaced-repetition intervals")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "brain.head.profile")
                            .font(.title2)
                            .foregroundStyle(Color.brand)
                            .padding(10)
                            .background(Color.brandTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    HStack(spacing: 10) {
                        Button {
                            let deck = dueFlashcards
                            if !deck.isEmpty {
                                flashcardSession = QuizSession(title: "Daily FSRS Review", questions: deck)
                            }
                        } label: {
                            Label("Start Flashcards (\(dueFlashcards.count))", systemImage: "rectangle.stack.fill")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(questions.isEmpty)

                        Button {
                            withAnimation { showTopicDecks.toggle() }
                        } label: {
                            Label("Decks", systemImage: showTopicDecks ? "chevron.up" : "chevron.down")
                                .font(.subheadline.weight(.medium))
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)

                if showTopicDecks {
                    ForEach(Topic.allCases) { topic in
                        let pool = questions.filter { $0.topicName == topic.rawValue }
                        Button {
                            if !pool.isEmpty {
                                flashcardSession = QuizSession(
                                    title: "\(topic.shortName) Flashcards",
                                    questions: Array(pool.shuffled().prefix(20))
                                )
                            }
                        } label: {
                            HStack(spacing: 10) {
                                TopicIcon(topic: topic)
                                Text(topic.rawValue)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(pool.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(pool.isEmpty)
                    }
                }
            }

            // Remediation Banks & Quiz History Switcher
            Section {
                VStack(spacing: 10) {
                    Picker("Bank", selection: $bankTab) {
                        Text("Incorrect (\(incorrectQuestions.count))").tag(BankTab.incorrect)
                        Text("Bookmarked (\(bookmarkedQuestions.count))").tag(BankTab.bookmarked)
                        Text("History (\(completedQuizzes.count))").tag(BankTab.history)
                    }
                    .pickerStyle(.segmented)

                    if bankTab != .history && !activeBankQuestions.isEmpty {
                        Button {
                            activeSession = QuizSession(
                                title: bankTab == .incorrect ? "Review Incorrect" : "Bookmarked Review",
                                questions: activeBankQuestions.shuffled()
                            )
                        } label: {
                            Label("Practice All \(bankTab.rawValue) (\(activeBankQuestions.count))", systemImage: "play.fill")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            if bankTab == .history {
                if completedQuizzes.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No Completed Quizzes Yet",
                            systemImage: "clock.arrow.circlepath",
                            description: Text("Finish any practice quiz to see your score breakdown and review your answers here.")
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section("Completed Quizzes (\(completedQuizzes.count))") {
                        let byID = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                        ForEach(completedQuizzes) { quiz in
                            let total = quiz.questionIDs.count
                            let correct = quiz.submittedAnswers.reduce(0) { acc, pair in
                                acc + (byID[pair.key]?.correctIndex == pair.value ? 1 : 0)
                            }
                            let pct = total == 0 ? 0 : Int((Double(correct) / Double(total) * 100).rounded())

                            Button {
                                let ordered = quiz.questionIDs.compactMap { byID[$0] }
                                if !ordered.isEmpty {
                                    activeSession = QuizSession(title: quiz.title, questions: ordered, savedQuiz: quiz)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(quiz.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 8) {
                                            Text("\(correct)/\(total) correct")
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
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(pct >= 70 ? Color.correct : Color.brand)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background((pct >= 70 ? Color.correctTint : Color.brandTint),
                                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    context.delete(quiz)
                                    try? context.save()
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            } else if groupedBank.isEmpty {
                Section {
                    ContentUnavailableView(
                        bankTab == .incorrect ? "No Missed Questions" : "No Bookmarks Yet",
                        systemImage: bankTab == .incorrect ? "checkmark.circle" : "bookmark",
                        description: Text(
                            bankTab == .incorrect
                            ? "Questions you answer incorrectly appear here until you answer them correctly."
                            : "Tap the bookmark icon during a quiz to save difficult questions to your library."
                        )
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(groupedBank, id: \.topic.id) { group in
                    Section {
                        ForEach(group.items) { q in
                            Button {
                                activeSession = QuizSession(title: group.topic.shortName, questions: [q])
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(q.id)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.brand)
                                            .monospacedDigit()
                                        Spacer()
                                        if !q.module.isEmpty {
                                            Text(String(q.module.prefix(while: { $0 != ":" })))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Text(plainTextFromMath(q.text))
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                }
                                .padding(.vertical, 3)
                            }
                            .swipeActions(edge: .trailing) {
                                if bankTab == .bookmarked {
                                    Button(role: .destructive) {
                                        StudyService(context: context).toggleBookmark(q)
                                    } label: {
                                        Label("Remove", systemImage: "bookmark.slash")
                                    }
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("\(group.topic.rawValue) (\(group.items.count))")
                                .textCase(nil)
                                .font(.footnote.weight(.semibold))
                            Spacer()
                            Button("Drill \(group.items.count)") {
                                activeSession = QuizSession(
                                    title: "\(group.topic.shortName) \(bankTab.rawValue)",
                                    questions: group.items.shuffled()
                                )
                            }
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.screenBackground)
        .navigationTitle("Review Hub")
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $activeSession) { session in
            NavigationStack {
                QuestionView(title: session.title, questions: session.questions, savedQuiz: session.savedQuiz)
            }
        }
        .fullScreenCover(item: $flashcardSession) { session in
            FlashcardSessionView(title: session.title, cards: session.questions)
        }
    }
}
