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
    @Environment(QuestionBank.self) private var bank
    @Environment(StudyData.self) private var study
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var bankTab: BankTab = .incorrect
    @State private var showTopicDecks = false
    @State private var activeSession: QuizSession?
    @State private var flashcardSession: QuizSession?

    private var level: QuestionBank.Level { bank.level(selectedLevel) }

    private var data: StudyData.Level { study.level(selectedLevel) }

    private func grouped(_ ids: [String]) -> [(topic: Topic, items: [Question])] {
        let byTopic = Dictionary(grouping: ids) { bank.infoByID[$0]?.topic }
        return Topic.allCases.compactMap { topic in
            guard let ids = byTopic[topic] else { return nil }
            let items = level.questions(for: ids)
            return items.isEmpty ? nil : (topic, items)
        }
    }

    /// Size of the deck `dueFlashcards` would build, without building or shuffling it.
    private func flashcardDeckSize(dueCount: Int) -> Int {
        if dueCount > 0 { return dueCount }
        let priority = data.progress.values.reduce(0) { $0 + ($1.needsReview || $1.isBookmarked ? 1 : 0) }
        return min(20, priority > 0 ? priority : level.infos.count)
    }

    private var dueFlashcards: [Question] {
        let now = Date.now
        let map = data.progress
        let due = map.values.filter { ($0.dueDate ?? .distantFuture) <= now }.map(\.questionID)
        if !due.isEmpty { return level.questions(for: due.shuffled()) }
        let priority = map.values.filter { $0.needsReview || $0.isBookmarked }.map(\.questionID)
        if !priority.isEmpty { return level.questions(for: Array(priority.shuffled().prefix(20))) }
        return Array(level.questions.shuffled().prefix(20))
    }

    var body: some View {
        let level = level
        let data = data
        let dueCount = data.dueCount
        let deckSize = flashcardDeckSize(dueCount: dueCount)
        let activeBankIDs = bankTab == .incorrect ? data.incorrectIDs : data.bookmarkedIDs
        let groupedBank = bankTab == .history ? [] : grouped(activeBankIDs)
        let completedQuizzes = data.completedQuizzes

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
                            Label("Start Flashcards (\(deckSize))", systemImage: "rectangle.stack.fill")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.brandProminent)
                        .disabled(level.infos.isEmpty)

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
                        let pool = level.infos(in: topic)
                        Button {
                            if !pool.isEmpty {
                                flashcardSession = QuizSession(
                                    title: "\(topic.shortName) Flashcards",
                                    questions: level.questions(for: pool.shuffled().prefix(20))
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
            .listRowBackground(Color.cardBackground)

            // Remediation Banks & Quiz History Switcher
            Section {
                VStack(spacing: 10) {
                    Picker("Bank", selection: $bankTab) {
                        Text("Incorrect (\(data.incorrectIDs.count))").tag(BankTab.incorrect)
                        Text("Bookmarked (\(data.bookmarkedIDs.count))").tag(BankTab.bookmarked)
                        Text("History (\(completedQuizzes.count))").tag(BankTab.history)
                    }
                    .pickerStyle(.segmented)

                    if bankTab != .history && !activeBankIDs.isEmpty {
                        Button {
                            activeSession = QuizSession(
                                title: bankTab == .incorrect ? "Review Incorrect" : "Bookmarked Review",
                                questions: level.questions(for: activeBankIDs.shuffled())
                            )
                        } label: {
                            Label("Practice All \(bankTab.rawValue) (\(activeBankIDs.count))", systemImage: "play.fill")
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
                        ForEach(completedQuizzes) { quiz in
                            let total = quiz.total
                            let correct = quiz.correct
                            let pct = total == 0 ? 0 : Int((Double(correct) / Double(total) * 100).rounded())

                            Button {
                                if let session = StudyService(context: context).session(for: quiz, in: level) {
                                    activeSession = session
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
                                    StudyService(context: context).deleteSavedQuiz(id: quiz.id)
                                    study.refreshNow()
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listRowBackground(Color.cardBackground)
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
                                        study.refreshNow()
                                    } label: {
                                        Label("Remove", systemImage: "bookmark.slash")
                                    }
                                }
                            }
                        }
                        .listRowBackground(Color.cardBackground)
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
