import SwiftUI
import SwiftData

/// Main sections of the app.
enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, topics, review, statistics, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .topics: return "Practice"
        case .review: return "Review"
        case .statistics: return "Statistics"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "house"
        case .topics: return "books.vertical"
        case .review: return "arrow.counterclockwise.circle"
        case .statistics: return "chart.bar"
        case .settings: return "gearshape"
        }
    }

    @ViewBuilder var content: some View {
        switch self {
        case .dashboard: DashboardView()
        case .topics: TopicsView()
        case .review: ReviewView()
        case .statistics: StatisticsView()
        case .settings: SettingsView()
        }
    }
}

/// Shows one section and keeps the ones already visited alive behind it, so going back
/// to a section is instant (the same way the iPhone tab bar works).
struct SectionDeck: View {
    let selection: AppSection
    let level: Int

    /// Level each section was last shown at; sections of another level are dropped.
    @State private var visited: [AppSection: Int] = [:]

    var body: some View {
        ZStack {
            ForEach(AppSection.allCases) { section in
                let isActive = section == selection
                if isActive || visited[section] == level {
                    SectionHost(section: section)
                        .id(level)
                        .opacity(isActive ? 1 : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : 0)
                }
            }
        }
        .onChange(of: selection) { old, _ in visited[old] = level }
    }
}

/// Separate view with a single value, so SwiftUI skips it when only the selection changes.
private struct SectionHost: View {
    let section: AppSection
    var body: some View { NavigationStack { section.content } }
}

/// Tab bar on iPhone, sidebar on iPad (adaptive layout).
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var context
    @Environment(QuestionBank.self) private var bank
    @Environment(StudyData.self) private var study
    @AppStorage(CFATheme.PrefKeys.hasExamDate) private var hasExamDate = false
    @AppStorage(CFATheme.PrefKeys.examDateEpoch) private var examDateEpoch: Double = 0
    @AppStorage(CFATheme.PrefKeys.appTheme) private var appThemeRaw = AppTheme.system.rawValue
    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @State private var selection: AppSection? = .dashboard
    @State private var isSidebarCollapsed = false
    @State private var isNarrowWindow = false
    @State private var isLoading = false
    @State private var loadError: String?

    private var daysUntilExam: Int? {
        guard hasExamDate, examDateEpoch > 0 else { return nil }
        let target = Date(timeIntervalSince1970: examDateEpoch)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                   to: Calendar.current.startOfDay(for: target)).day
        return max(0, days ?? 0)
    }

    var body: some View {
        Group {
            if sizeClass == .regular {
                let overlayMode = isNarrowWindow
                let showOverlayDrawer = overlayMode && !isSidebarCollapsed

                VStack(spacing: 0) {
                    // Clean top divider separating the macOS traffic-light bar from the workspace
                    Divider()

                    ZStack(alignment: .leading) {
                        HStack(spacing: 0) {
                            // Base sidebar: on narrow windows stay at slim 58pt rail so content never squishes
                            sidebarPanel(collapsed: overlayMode ? true : isSidebarCollapsed,
                                         onSelectSection: { selection = $0 })
                                .frame(width: (overlayMode || isSidebarCollapsed) ? 58 : 200)

                            Divider()

                            SectionDeck(selection: selection ?? .dashboard, level: selectedLevel)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        // On narrow windows, expanding the sidebar floats it in front of the current page
                        if showOverlayDrawer {
                            Color.black.opacity(0.38)
                                .ignoresSafeArea()
                                .onTapGesture {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        isSidebarCollapsed = true
                                    }
                                }
                                .transition(.opacity)

                            HStack(spacing: 0) {
                                sidebarPanel(collapsed: false, onSelectSection: { sec in
                                    selection = sec
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        isSidebarCollapsed = true
                                    }
                                })
                                .frame(width: 210)
                                Divider()
                            }
                            .shadow(color: .black.opacity(0.35), radius: 18, x: 4, y: 0)
                            .transition(.move(edge: .leading))
                        }
                    }
                    .onGeometryChange(for: Bool.self) { proxy in
                        proxy.size.width < 700
                    } action: { narrow in
                        if isNarrowWindow != narrow {
                            isNarrowWindow = narrow
                            if narrow { isSidebarCollapsed = true }
                        }
                    }
                }
                .background(Color.cardBackground)
            } else {
                VStack(spacing: 0) {
                    // Compact iPhone top bar with quick Level I / Level II switcher
                    HStack(spacing: 10) {
                        Text("CFA Study")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach([1, 2], id: \.self) { lvl in
                                let active = selectedLevel == lvl
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        selectedLevel = lvl
                                    }
                                } label: {
                                    Text(lvl == 1 ? "Level I" : "Level II")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(active ? CFATheme.Colors.onBrand : .secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(
                                            active ? Color.brand : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.cardBackground)
                    Divider()

                    TabView {
                        ForEach(AppSection.allCases) { section in
                            NavigationStack { section.content }
                                .id("\(section.rawValue)-\(selectedLevel)")
                                .tabItem { Label(section.title, systemImage: section.systemImage) }
                        }
                    }
                }
            }
        }
        .overlay {
            if isLoading {
                ProgressView("Loading question bank…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .alert("Question bank error", isPresented: .constant(loadError != nil)) {
            Button("OK") { loadError = nil }
        } message: {
            Text(loadError ?? "")
        }
        .task {
            #if targetEnvironment(macCatalyst)
            configureMacWindowResizing()
            #endif
            await loadBundledQuestions()
        }
    }

    @ViewBuilder
    private func sidebarPanel(collapsed: Bool, onSelectSection: @escaping (AppSection) -> Void) -> some View {
        VStack(spacing: 0) {
            // Toggle button stays pinned at exact same (x, y) in both collapsed & expanded states
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isSidebarCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(collapsed ? "Expand Sidebar" : "Collapse Sidebar to Icons")
                .accessibilityLabel(collapsed ? "Expand sidebar" : "Collapse sidebar")

                if !collapsed {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("CFA Study")
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(selectedLevel == 2 ? "Level II · QBank" : "Level I · QBank")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 13)
            .padding(.trailing, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // Quick Level I / Level II Switcher
            if collapsed {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selectedLevel = selectedLevel == 1 ? 2 : 1
                    }
                } label: {
                    Text(selectedLevel == 2 ? "L2" : "L1")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.brand)
                        .frame(width: 38, height: 28)
                        .background(Color.brandTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Switch between CFA Level I and Level II")
                .padding(.bottom, 10)
            } else {
                HStack(spacing: 4) {
                    ForEach([1, 2], id: \.self) { lvl in
                        let active = selectedLevel == lvl
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedLevel = lvl
                            }
                        } label: {
                            Text(lvl == 1 ? "Level I" : "Level II")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(active ? CFATheme.Colors.onBrand : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    active ? Color.brand : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }

            VStack(spacing: 6) {
                ForEach(AppSection.allCases) { section in
                    let isSelected = (selection ?? .dashboard) == section
                    Button {
                        onSelectSection(section)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.systemImage)
                                .font(.body.weight(isSelected ? .semibold : .regular))
                                .frame(width: 24)
                            if !collapsed {
                                Text(section.title)
                                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                        .foregroundStyle(isSelected ? CFATheme.Colors.onBrand : .primary)
                        .padding(.horizontal, collapsed ? 0 : 12)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            isSelected ? Color.brand : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(section.title)
                    .accessibilityLabel(section.title)
                }
            }
            .padding(.horizontal, collapsed ? 9 : 12)

            Spacer()

            // Quick Theme Switcher Menu pinned at the bottom of the sidebar
            Menu {
                ForEach(AppTheme.allCases) { theme in
                    Button {
                        appThemeRaw = theme.rawValue
                    } label: {
                        if appThemeRaw == theme.rawValue {
                            Label(theme.displayName, systemImage: "checkmark")
                        } else {
                            Text(theme.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "paintpalette")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.brand)
                        .frame(width: 24)
                    if !collapsed {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Theme")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text((AppTheme(rawValue: appThemeRaw) ?? .system).shortName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, collapsed ? 0 : 12)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Switch Theme")
            .padding(.horizontal, collapsed ? 9 : 12)
            .padding(.bottom, daysUntilExam == nil ? 12 : 8)

            if let days = daysUntilExam {
                if collapsed {
                    VStack(spacing: 2) {
                        Image(systemName: "calendar")
                            .font(.caption2)
                            .foregroundStyle(Color.brand)
                        Text("\(days)d")
                            .font(.caption2.weight(.bold).monospacedDigit())
                    }
                    .frame(width: 40, height: 40)
                    .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .help("\(days) days until exam")
                    .padding(.bottom, 12)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("EXAM WINDOW")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Text("\(days) days remaining")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                    .padding(12)
                }
            }
        }
        .background(Color.cardBackground)
    }

    /// Imports Resources/questions.json on first launch (or when it changes).
    private func loadBundledQuestions() async {
        isLoading = bank.totalCount == 0
        defer { isLoading = false }
        do {
            // Hashing and decoding ~7 MB of JSON stays off the main thread.
            let pending = try await Task.detached(priority: .userInitiated) {
                try QuestionImporter.pendingBundledImport()
            }.value
            guard let pending else { return }
            try QuestionImporter.save(pending, into: context)
            bank.reload()
            study.refreshNow()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

#Preview {
    let container = try! ModelContainer(
        for: Question.self, QuestionProgress.self, AnswerRecord.self, SavedQuiz.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let bank = QuestionBank(context: container.mainContext)
    RootView()
        .environment(bank)
        .environment(StudyData(container: container, bank: bank))
        .modelContainer(container)
}
