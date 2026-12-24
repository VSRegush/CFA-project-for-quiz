import SwiftUI
import SwiftData

/// V2 Practice Hub: Smart Study Presets + 10 CFA Level I Topics leading into the
/// Live-Filtered Reading & Module Quiz Builder.
struct TopicsView: View {
    @Environment(QuestionBank.self) private var bank
    @Environment(StudyData.self) private var study
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var activeSession: QuizSession?

    private var level: QuestionBank.Level { bank.level(selectedLevel) }

    private var highWeightTopics: Set<String> {
        Set(Topic.allCases.filter { $0.isHighWeight(level: selectedLevel) }.map(\.rawValue))
    }

    var body: some View {
        let level = level
        let data = study.level(selectedLevel)
        List {
            Section {
                Text("Practice")
                    .font(.system(size: 28, weight: .bold))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
            }

            Section("Quick Drills") {
                Button {
                    let qs = SessionBuilder.questions(from: level.infos, progress: data.progress,
                                                      filter: .all, limit: 30)
                    if !qs.isEmpty {
                        activeSession = QuizSession(title: "Mixed Practice (30)", questions: level.questions(for: qs))
                    }
                } label: {
                    presetRow(icon: "shuffle", tint: .brand,
                              title: "Mixed Practice (30)",
                              subtitle: "Random questions across all 10 topics")
                }
                .disabled(level.infos.isEmpty)

                Button {
                    let pool = level.infos.filter { highWeightTopics.contains($0.topicName) }
                    let qs = SessionBuilder.questions(from: pool, progress: data.progress,
                                                      filter: .unanswered, limit: 20)
                    let finalQs = qs.isEmpty ? Array(pool.shuffled().prefix(20)) : qs
                    if !finalQs.isEmpty {
                        activeSession = QuizSession(title: "High-Weight Drill (20)", questions: level.questions(for: finalQs))
                    }
                } label: {
                    presetRow(icon: "bolt.fill", tint: .warning,
                              title: "High-Weight Topics Drill (20)",
                              subtitle: selectedLevel == 2
                                ? "Ethics, FSA, Equity, Fixed Income & Portfolio (~60% of exam)"
                                : "Ethics, FSA, Equity & Fixed Income (~55% of exam)")
                }
                .disabled(level.infos.isEmpty)
            }
            .listRowBackground(Color.cardBackground)

            Section(selectedLevel == 2 ? "All 10 CFA Level II Topics" : "All 10 CFA Level I Topics") {
                ForEach(data.topicStats) { stat in
                    if let topic = stat.topic {
                        NavigationLink {
                            TopicModulesView(topic: topic)
                        } label: {
                            HStack(spacing: 12) {
                                TopicIcon(topic: topic)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(topic.rawValue)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 10) {
                                        Text("\(stat.answeredQuestions)/\(stat.totalQuestions) used")
                                            .monospacedDigit()
                                        Text("Weight \(topic.examWeight(level: selectedLevel))")
                                        if stat.attempts > 0 {
                                            Text("Score \(percent(stat.accuracy))")
                                                .fontWeight(.semibold)
                                                .foregroundStyle(stat.accuracy >= 0.7 ? Color.correct : Color.incorrect)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .disabled(stat.totalQuestions == 0)
                    }
                }
            }
            .listRowBackground(Color.cardBackground)
        }
        .scrollContentBackground(.hidden)
        .background(Color.screenBackground)
        .navigationTitle("Practice")
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $activeSession) { session in
            NavigationStack {
                QuestionView(title: session.title, questions: session.questions)
            }
        }
    }

    private func presetRow(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(CFATheme.Colors.onBrand)
                .frame(width: 34, height: 34)
                .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

/// V2 Zero-Friction Live-Filtered Reading & Module Quiz Builder:
/// - Live filter bar at top (All / Unanswered / Incorrect / Bookmarked) updates every count in real time
/// - Indeterminate [–] checkbox state on Reading headers
/// - Inline session length (10 | 20 | 30 | All) directly in the sticky bottom bar
struct TopicModulesView: View {
    let topic: Topic

    @Environment(QuestionBank.self) private var bank
    @Environment(StudyData.self) private var study
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var filter: SessionBuilder.Filter = .unanswered
    @State private var selectedModuleIDs: Set<String> = []
    @State private var sessionLength: Int = 20 // 0 = All
    @State private var customCountText: String = "20"
    @State private var activeSession: QuizSession?

    private struct ModuleGroup: Identifiable {
        let id: String
        let name: String
        let sortKey: (Int, Int)
        let questions: [QuestionInfo]
    }

    private struct ReadingGroup: Identifiable {
        let id: String
        let name: String
        let sortKey: Int
        let modules: [ModuleGroup]
        let allQuestions: [QuestionInfo]
    }

    private var topicQuestions: [QuestionInfo] {
        bank.level(selectedLevel).infos(in: topic)
    }

    private func filterCount(_ f: SessionBuilder.Filter, _ map: [String: ProgressInfo]) -> Int {
        topicQuestions.filter { f.matches(map[$0.id]) }.count
    }

    private var readingGroups: [ReadingGroup] {
        let byReading = Dictionary(grouping: topicQuestions) { q in
            q.reading.isEmpty ? "General" : q.reading
        }
        return byReading.map { readingName, rQuestions in
            let byModule = Dictionary(grouping: rQuestions) { q in
                q.module.isEmpty ? "General" : q.module
            }
            let modules = byModule.map { modName, mQuestions in
                ModuleGroup(
                    id: "\(readingName)|\(modName)",
                    name: modName,
                    sortKey: Self.moduleSortKey(modName),
                    questions: mQuestions
                )
            }.sorted { $0.sortKey < $1.sortKey }

            return ReadingGroup(
                id: readingName,
                name: readingName,
                sortKey: Self.readingSortKey(readingName),
                modules: modules,
                allQuestions: rQuestions
            )
        }.sorted { $0.sortKey < $1.sortKey }
    }

    private func matchingPool(in readingGroups: [ReadingGroup], _ map: [String: ProgressInfo]) -> [QuestionInfo] {
        let base = selectedModuleIDs.isEmpty
            ? topicQuestions
            : readingGroups.flatMap(\.modules)
                .filter { selectedModuleIDs.contains($0.id) }
                .flatMap(\.questions)
        return base.filter { filter.matches(map[$0.id]) }
    }

    var body: some View {
        // Computed once per render; every row and button below reads these.
        let map = study.level(selectedLevel).progress
        let readingGroups = readingGroups
        let allModuleIDs = Set(readingGroups.flatMap { $0.modules.map(\.id) })
        let activePool = matchingPool(in: readingGroups, map)
        let effectiveLaunchCount = sessionLength == 0 ? activePool.count : min(sessionLength, activePool.count)

        VStack(spacing: 0) {
            // Top Live Filter Bar
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip("All", count: filterCount(.all, map), tag: .all)
                        filterChip("Unanswered", count: filterCount(.unanswered, map), tag: .unanswered)
                        filterChip("Incorrect", count: filterCount(.incorrect, map), tag: .incorrect)
                        filterChip("Bookmarked", count: filterCount(.bookmarked, map), tag: .bookmarked)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                .background(Color.cardBackground)
                Divider()
            }

            // Readings & Modules Checklist
            List {
                ForEach(readingGroups) { reading in
                    let readingModIDs = Set(reading.modules.map(\.id))
                    let selectedInReading = readingModIDs.intersection(selectedModuleIDs)
                    let allSelected = !readingModIDs.isEmpty && selectedInReading.count == readingModIDs.count
                    let someSelected = !selectedInReading.isEmpty && !allSelected
                    let readingAvail = reading.allQuestions.filter { filter.matches(map[$0.id]) }.count

                    Section {
                        ForEach(reading.modules) { mod in
                            let st = stats(for: mod.questions, map)
                            let avail = mod.questions.filter { filter.matches(map[$0.id]) }.count
                            let isSelected = selectedModuleIDs.contains(mod.id)

                            Button {
                                if isSelected { selectedModuleIDs.remove(mod.id) }
                                else { selectedModuleIDs.insert(mod.id) }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isSelected ? Color.brand : Color.secondary.opacity(0.45))

                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(mod.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(avail == 0 ? .secondary : .primary)
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                            Text("\(avail) avail")
                                                .font(.caption.weight(.medium))
                                                .monospacedDigit()
                                                .foregroundStyle(avail == 0 ? Color.secondary.opacity(0.6) : .secondary)
                                            if st.attempts > 0 {
                                                Text(percent(st.accuracy))
                                                    .font(.caption.weight(.bold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(st.accuracy >= 0.7 ? Color.correct : Color.incorrect)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        (st.accuracy >= 0.7 ? Color.correctTint : Color.incorrectTint),
                                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    )
                                            }
                                        }
                                        ProgressBar(
                                            value: st.total == 0 ? 0 : Double(st.answered) / Double(st.total),
                                            height: 4
                                        )
                                    }
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(Color.cardBackground)
                    } header: {
                        HStack(spacing: 8) {
                            Button {
                                if allSelected {
                                    selectedModuleIDs.subtract(readingModIDs)
                                } else {
                                    selectedModuleIDs.formUnion(readingModIDs)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: allSelected ? "checkmark.square.fill" : (someSelected ? "minus.square.fill" : "square"))
                                        .foregroundStyle((allSelected || someSelected) ? Color.brand : .secondary)
                                    Text(reading.name)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                }
                                .font(.footnote.weight(.semibold))
                                .textCase(nil)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Text("\(readingAvail) / \(reading.allQuestions.count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // Sleek Bottom Quiz Builder Dock (hides iPhone TabBar for zero double-bar clutter)
            VStack(spacing: 10) {
                // Row 1: Selection summary on left + manual [- Qty +] stepper on right
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedModuleIDs.isEmpty
                             ? "All \(topic.shortName)"
                             : "\(selectedModuleIDs.count) \(selectedModuleIDs.count == 1 ? "Module" : "Modules") Selected")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("\(activePool.count) matching MCQs")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    // Manual MCQ quantity stepper (- [ 20 ] +)
                    HStack(spacing: 2) {
                        Button {
                            let cur = sessionLength == 0 ? activePool.count : sessionLength
                            let next = max(1, cur - 1)
                            sessionLength = next
                            customCountText = "\(next)"
                        } label: {
                            Image(systemName: "minus")
                                .font(.caption.weight(.bold))
                                .frame(width: 28, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(activePool.isEmpty)

                        TextField("Qty", text: $customCountText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.center)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(width: 40)
                            .onChange(of: customCountText) { _, newValue in
                                let digits = newValue.filter(\.isNumber)
                                if digits != newValue { customCountText = digits }
                                if let val = Int(digits), val > 0 {
                                    sessionLength = min(val, max(1, activePool.count))
                                }
                            }

                        Button {
                            let cur = sessionLength == 0 ? activePool.count : sessionLength
                            let next = min(max(1, activePool.count), cur + 1)
                            sessionLength = next
                            customCountText = "\(next)"
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                                .frame(width: 28, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(activePool.isEmpty)
                    }
                    .padding(.horizontal, 4)
                    .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                }

                // Row 2: Equal-width quick presets (10 | 20 | 30 | All)
                HStack(spacing: 8) {
                    ForEach([10, 20, 30, 0], id: \.self) { preset in
                        let isSelected = sessionLength == preset
                        Button {
                            sessionLength = preset
                            customCountText = preset == 0 ? "\(activePool.count)" : "\(preset)"
                        } label: {
                            Text(preset == 0 ? "All (\(activePool.count))" : "\(preset) Qs")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    isSelected ? Color.brandTint : Color.elevatedSurface,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(isSelected ? Color.brand : Color.hairline, lineWidth: isSelected ? 1.5 : 1)
                                )
                                .foregroundStyle(isSelected ? Color.brand : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Row 3: Full-width Start Quiz CTA
                Button {
                    launchQuiz(from: activePool, readingGroups: readingGroups)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Start Quiz (\(effectiveLaunchCount))")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(CFATheme.Colors.onBrand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        activePool.isEmpty ? Color.secondary.opacity(0.3) : Color.brand,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(activePool.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .background(Color.cardBackground)
            .overlay(alignment: .top) { Divider() }
        }
        .scrollContentBackground(.hidden)
        .background(Color.screenBackground)
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle("\(topic.shortName) (\(topic.examWeight(level: selectedLevel)))")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selectedModuleIDs.count == allModuleIDs.count ? "Clear All" : "Select All") {
                    if selectedModuleIDs.count == allModuleIDs.count {
                        selectedModuleIDs.removeAll()
                    } else {
                        selectedModuleIDs = allModuleIDs
                    }
                }
            }
        }
        .onAppear {
            if filterCount(.unanswered, map) == 0 { filter = .all }
        }
        .fullScreenCover(item: $activeSession) { session in
            NavigationStack {
                QuestionView(title: session.title, questions: session.questions)
            }
        }
    }

    private func filterChip(_ label: String, count: Int, tag: SessionBuilder.Filter) -> some View {
        let active = filter == tag
        return Button {
            filter = tag
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.subheadline.weight(active ? .semibold : .regular))
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(active ? Color.brand.opacity(0.2) : Color.elevatedSurface, in: Capsule())
            }
            .foregroundStyle(active ? Color.brand : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(active ? Color.brandTint : Color.elevatedSurface, in: Capsule())
            .overlay(
                Capsule().stroke(active ? Color.brand : Color.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func launchQuiz(from activePool: [QuestionInfo], readingGroups: [ReadingGroup]) {
        let pool = activePool.shuffled()
        guard !pool.isEmpty else { return }
        let chosen = sessionLength == 0 ? pool : Array(pool.prefix(sessionLength))
        let title: String
        if selectedModuleIDs.count == 1,
           let mod = readingGroups.flatMap(\.modules).first(where: { selectedModuleIDs.contains($0.id) }) {
            title = Self.shortModuleTitle(mod.name)
        } else if selectedModuleIDs.isEmpty {
            title = topic.shortName
        } else {
            title = "\(topic.shortName) (\(selectedModuleIDs.count) mod)"
        }
        activeSession = QuizSession(title: title, questions: bank.level(selectedLevel).questions(for: chosen))
    }

    private func stats(for qs: [QuestionInfo], _ map: [String: ProgressInfo]) -> (total: Int, answered: Int, attempts: Int, accuracy: Double) {
        var answered = 0, attempts = 0, correct = 0
        for q in qs {
            if let p = map[q.id] {
                if p.timesAnswered > 0 { answered += 1 }
                attempts += p.timesAnswered
                correct += p.timesCorrect
            }
        }
        return (qs.count, answered, attempts, attempts == 0 ? 0 : Double(correct) / Double(attempts))
    }

    private static func readingSortKey(_ name: String) -> Int {
        let digits = name.split(separator: " ").dropFirst().first?.filter(\.isNumber) ?? ""
        return Int(digits) ?? 9999
    }

    private static func moduleSortKey(_ name: String) -> (Int, Int) {
        guard let token = name.split(separator: " ").dropFirst().first else { return (9999, 9999) }
        let cleaned = token.replacingOccurrences(of: ":", with: "")
        let parts = cleaned.split(separator: ".")
        let major = Int(parts.first ?? "") ?? 9999
        let minor = Int(parts.dropFirst().first ?? "") ?? 0
        return (major, minor)
    }

    private static func shortModuleTitle(_ name: String) -> String {
        if let colon = name.firstIndex(of: ":") {
            return String(name[..<colon])
        }
        return name
    }
}
