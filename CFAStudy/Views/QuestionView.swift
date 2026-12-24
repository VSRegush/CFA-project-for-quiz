import SwiftUI
import SwiftData
import Combine

/// V2 Quiz Workspace: 660pt editorial reading column, Prometric choice strike-through,
/// Session Flag vs. Library Bookmark, 90s pacing indicator, and a Unified Segmented
/// Resizable Inspector ([ Grid | AI Tutor ]).
struct QuestionView: View {
    let title: String
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var viewModel: QuizViewModel

    private enum InspectorTab: String, CaseIterable {
        case tracker = "Grid"
        case aiTutor = "AI Tutor"
    }

    @State private var copiedFeedback = false
    @State private var copiedExplanationFeedback = false
    @State private var didExitWithoutSaving = false
    @State private var showInspector = true
    @State private var canShowInlineInspector = false
    @State private var isNarrowQuiz = false
    @State private var isRoomyQuiz = true
    @State private var overlayDrawerWidth: CGFloat = 340
    @State private var inspectorTab: InspectorTab = .tracker
    @State private var sidebarWidth: CGFloat = CFATheme.Layout.inspectorIdealWidth
    @State private var showInspectorSheet = false
    @State private var isVignetteExpanded = true

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(title: String, questions: [Question], savedQuiz: SavedQuiz? = nil) {
        self.title = title
        _viewModel = State(initialValue: QuizViewModel(title: title, questions: questions, savedQuiz: savedQuiz))
    }

    private var service: StudyService { StudyService(context: context) }

    var body: some View {
        Group {
            if viewModel.isFinished {
                summaryView
            } else if let question = viewModel.current {
                ZStack(alignment: .trailing) {
                    HStack(spacing: 0) {
                        questionBody(question)
                            .frame(maxWidth: .infinity)

                        if sizeClass == .regular && canShowInlineInspector && showInspector {
                            SidebarResizeHandle(
                                width: $sidebarWidth,
                                minWidth: CFATheme.Layout.inspectorMinWidth,
                                maxWidth: CFATheme.Layout.inspectorMaxWidth
                            )
                            unifiedInspector(for: question)
                                .frame(width: sidebarWidth)
                        }
                    }

                    // On narrow Mac/iPad windows, float Inspector inside the window bounds instead of overflowing a Mac .sheet
                    if sizeClass == .regular && !canShowInlineInspector && showInspectorSheet {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showInspectorSheet = false
                                }
                            }
                            .transition(.opacity)

                        HStack(spacing: 0) {
                            Divider()
                            VStack(spacing: 0) {
                                HStack {
                                    Text("Inspector")
                                        .font(.subheadline.weight(.bold))
                                    Spacer()
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            showInspectorSheet = false
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 28, height: 28)
                                            .background(Color.elevatedSurface, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.cardBackground)

                                Divider()

                                unifiedInspector(for: question)
                            }
                            .frame(width: overlayDrawerWidth)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 18, x: -4, y: 0)
                        .transition(.move(edge: .trailing))
                    }
                }
            } else {
                ContentUnavailableView("No Questions", systemImage: "doc.questionmark")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 780
        } action: { wideEnough in
            if canShowInlineInspector != wideEnough {
                canShowInlineInspector = wideEnough
                if wideEnough { showInspectorSheet = false }
            }
        }
        // Portrait iPad: start with the Inspector closed so the question gets the full width
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 1000
        } action: { roomy in
            isRoomyQuiz = roomy
            showInspector = roomy
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < 500
        } action: { narrow in
            if isNarrowQuiz != narrow {
                isNarrowQuiz = narrow
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            min(340, max(260, proxy.size.width - 32))
        } action: { w in
            if abs(overlayDrawerWidth - w) > 2 {
                overlayDrawerWidth = w
            }
        }
        .background(Color.screenBackground)
        // The open Inspector already shows the title; in portrait the bar title would straddle its divider
        .navigationTitle(!isRoomyQuiz && canShowInlineInspector && showInspector ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !viewModel.isFinished, viewModel.current != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if viewModel.completedAt != nil {
                        Button {
                            viewModel.finish(using: service)
                        } label: {
                            Image(systemName: "chart.bar.doc.horizontal")
                        }
                        .help("View Quiz Results")
                        .accessibilityLabel("View quiz results")
                    }

                    Button {
                        if sizeClass == .regular && canShowInlineInspector {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showInspector.toggle()
                            }
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showInspectorSheet.toggle()
                            }
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .help(showInspector ? "Hide Inspector" : "Show Inspector")
                    .accessibilityLabel("Toggle Inspector")
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { sizeClass == .compact && showInspectorSheet },
            set: { if !$0 { showInspectorSheet = false } }
        )) {
            if let q = viewModel.current {
                NavigationStack {
                    unifiedInspector(for: q)
                        .navigationTitle("Inspector")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button {
                                    showInspectorSheet = false
                                } label: {
                                    Image(systemName: "xmark")
                                }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .onAppear {
            viewModel.attach(using: service)
        }
        .onDisappear {
            if !didExitWithoutSaving {
                viewModel.persist(using: service)
            }
        }
        .onReceive(timer) { _ in
            viewModel.tick()
        }
    }

    private func unifiedInspector(for question: Question) -> some View {
        VStack(spacing: 0) {
            // Segmented switcher: [ Grid | AI Tutor ] (future-ready for 3rd tab: Scratchpad)
            Picker("Inspector", selection: $inspectorTab) {
                ForEach(InspectorTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.cardBackground)

            Divider()

            if inspectorTab == .tracker {
                QuizTrackerPanel(
                    viewModel: viewModel,
                    onSelect: { target in
                        viewModel.jump(to: target, using: service)
                        showInspectorSheet = false
                    },
                    onFinishQuiz: {
                        showInspectorSheet = false
                        viewModel.finish(using: service)
                    }
                )
            } else {
                AITutorPanel(
                    question: question,
                    selectedIndex: viewModel.selectedIndex,
                    isSubmitted: viewModel.isSubmitted,
                    onClose: nil
                )
                .id(question.id)
            }
        }
        .background(Color.cardBackground)
    }

    private func questionBody(_ question: Question) -> some View {
        VStack(spacing: 0) {
            // Kaplan-style Question Header: [⊗ Exit] [🔖 Bookmark] [⚑ Flag]  Question 1 of 20  ...  Timer
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    HStack(spacing: sizeClass == .regular ? 4 : 0) {
                        let actionBtnSize: CGFloat = sizeClass == .regular ? 40 : 36
                        // Circular Exit QBank button (Kaplan top-left placement)
                        if viewModel.completedAt == nil {
                            Menu {
                                Button {
                                    didExitWithoutSaving = false
                                    viewModel.persist(using: service, forceCreate: true)
                                    dismiss()
                                } label: {
                                    Label("Save & Exit (Resume Later)", systemImage: "square.and.arrow.down")
                                }

                                Button(role: .destructive) {
                                    didExitWithoutSaving = true
                                    viewModel.discardSavedQuiz(using: service)
                                    dismiss()
                                } label: {
                                    Label("Exit Without Saving", systemImage: "xmark.circle")
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(sizeClass == .regular ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: actionBtnSize, height: actionBtnSize)
                                    .background(Color.elevatedSurface, in: Circle())
                                    .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                            }
                            // .borderlessButton becomes a native Mac button that drops the circle styling
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("Exit Quiz")
                            .accessibilityLabel("Exit Quiz")
                        } else {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(sizeClass == .regular ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: actionBtnSize, height: actionBtnSize)
                                    .background(Color.elevatedSurface, in: Circle())
                                    .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Close")
                            .accessibilityLabel("Close")
                        }

                        // Bookmark & Session Flag right beside Question # (fingertip-friendly touch targets)
                        Button {
                            viewModel.toggleBookmark(using: service)
                        } label: {
                            Image(systemName: viewModel.isBookmarked ? "bookmark.fill" : "bookmark")
                                .font(sizeClass == .regular ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                                .foregroundStyle(viewModel.isBookmarked ? Color.brand : .secondary)
                                .frame(width: actionBtnSize, height: actionBtnSize)
                                .background(viewModel.isBookmarked ? Color.brandTint : Color.elevatedSurface, in: Circle())
                                .overlay(
                                    Circle().stroke(viewModel.isBookmarked ? Color.brand.opacity(0.45) : Color.hairline, lineWidth: 1)
                                )
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(viewModel.isBookmarked ? "Remove Bookmark" : "Bookmark Question")
                        .accessibilityLabel(viewModel.isBookmarked ? "Remove bookmark" : "Bookmark question")

                        Button {
                            viewModel.toggleFlag(using: service)
                        } label: {
                            Image(systemName: viewModel.isCurrentFlagged ? "flag.fill" : "flag")
                                .font(sizeClass == .regular ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                                .foregroundStyle(viewModel.isCurrentFlagged ? Color.warning : .secondary)
                                .frame(width: actionBtnSize, height: actionBtnSize)
                                .background(viewModel.isCurrentFlagged ? Color.warningTint : Color.elevatedSurface, in: Circle())
                                .overlay(
                                    Circle().stroke(viewModel.isCurrentFlagged ? Color.warning.opacity(0.45) : Color.hairline, lineWidth: 1)
                                )
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(viewModel.isCurrentFlagged ? "Unflag Question" : "Flag for Review")
                        .accessibilityLabel(viewModel.isCurrentFlagged ? "Unflag question" : "Flag for review")
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.progressText)
                            .font(.headline.weight(.bold))
                            .monospacedDigit()
                        let modLabel = question.module.isEmpty ? question.reading : String(question.module.prefix(while: { $0 != ":" }))
                        Text("Question ID: \(question.id)\(modLabel.isEmpty ? "" : " · \(modLabel)")\(question.los.isEmpty ? "" : " · LOS \(question.los)")")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    // Live timer & 90s pacing badge (isolated so 1s ticks don't re-render the question body)
                    QuizTimerBadge(viewModel: viewModel)
                }
                ProgressBar(value: viewModel.progressFraction, height: 4)

                // Becker-style horizontal question number strip when inline Inspector is hidden (compact/narrow view)
                if !canShowInlineInspector || !showInspector {
                    compactQuestionNumberStrip
                }
            }
            .padding(.horizontal, isNarrowQuiz ? 14 : 18)
            .padding(.vertical, 10)
            .background(Color.cardBackground)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Level II Case Study / Vignette Card (collapsible)
                    if !question.vignette.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isVignetteExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.text.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.brand)
                                    Text("Case Study / Vignette")
                                        .font(.system(size: 11, weight: .bold))
                                        .tracking(0.6)
                                        .foregroundStyle(Color.brand)
                                        .textCase(.uppercase)
                                    Spacer()
                                    Text(isVignetteExpanded ? "Hide" : "Show")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: isVignetteExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isVignetteExpanded {
                                Divider()
                                RichContentView(text: question.vignette, textStyle: .body)
                                if !question.vignetteImageName.isEmpty {
                                    DiagramCardView(imageName: question.vignetteImageName, maxHeight: 360)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                                .stroke(Color.brand.opacity(0.3), lineWidth: 1)
                        )
                    }

                    // Editorial Question Card (660pt max reading measure)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(question.topicName)
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(Color.brand)
                                .textCase(.uppercase)
                            Spacer()
                            Text("ID: \(question.id)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }

                        RichContentView(text: question.text, textStyle: .body)

                        if !question.imageName.isEmpty {
                            DiagramCardView(imageName: question.imageName, maxHeight: 340)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )

                    // Answer choices (A, B, C) with Prometric strike-through elimination
                    VStack(spacing: 10) {
                        ForEach(Array(question.answers.enumerated()), id: \.offset) { idx, answer in
                            answerRow(index: idx, text: answer, question: question)
                        }
                    }

                    // Explanation Card (revealed immediately after submission)
                    if viewModel.isSubmitted {
                        explanationCard(for: question)
                    }
                }
                .padding()
                .frame(maxWidth: CFATheme.Layout.maxReadingWidth)
                .frame(maxWidth: .infinity)
            }

            // Bottom action bar: Previous | Submit Answer | Next / Finish
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: isNarrowQuiz ? 8 : 12) {
                    Button {
                        viewModel.previous(using: service)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            if !isNarrowQuiz {
                                Text("Previous")
                            }
                        }
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.vertical, 10)
                        .padding(.horizontal, isNarrowQuiz ? 12 : 14)
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isFirstQuestion)
                    .keyboardShortcut(.leftArrow, modifiers: [])

                    if !viewModel.isSubmitted {
                        Button {
                            viewModel.submit(using: service)
                        } label: {
                            Text(isNarrowQuiz ? "Submit" : "Submit Answer")
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.brandProminent)
                        .disabled(viewModel.selectedIndex == nil)
                    } else {
                        Spacer()
                    }

                    Button {
                        viewModel.next(using: service)
                    } label: {
                        HStack(spacing: 4) {
                            Text(viewModel.isLastQuestion ? (isNarrowQuiz ? "Finish" : "Finish Quiz") : "Next")
                            if !viewModel.isLastQuestion {
                                Image(systemName: "chevron.right")
                            }
                        }
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.vertical, 10)
                        .padding(.horizontal, isNarrowQuiz ? 14 : 16)
                    }
                    .buttonStyle(.brandProminent)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                }
                .padding(.horizontal, isNarrowQuiz ? 12 : 16)
                .padding(.vertical, 12)
                .frame(maxWidth: CFATheme.Layout.maxReadingWidth)
                .frame(maxWidth: .infinity)
                .background(Color.cardBackground)
            }
        }
    }

    private var compactQuestionNumberStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                // Lazy: a quiz can have hundreds of questions, only a few are on screen.
                LazyHStack(spacing: 6) {
                    ForEach(Array(viewModel.questions.enumerated()), id: \.offset) { idx, q in
                        let isCurrent = idx == viewModel.index
                        let st = viewModel.status(for: q)
                        let flagged = viewModel.isFlagged(q)

                        Button {
                            viewModel.jump(to: idx, using: service)
                        } label: {
                            HStack(spacing: 2) {
                                Text("\(idx + 1)")
                                    .font(isCurrent ? .subheadline.weight(.bold).monospacedDigit() : .caption.weight(.semibold).monospacedDigit())
                                if flagged {
                                    Image(systemName: "flag.fill")
                                        .font(.system(size: 8))
                                        .foregroundStyle(isCurrent ? CFATheme.Colors.onBrand : Color.warning)
                                }
                            }
                            .padding(.horizontal, isCurrent ? 10 : 8)
                            .frame(height: isCurrent ? 28 : 24)
                            .background(
                                isCurrent ? Color.brand
                                : (st == .correct ? Color.correctTint
                                   : (st == .incorrect ? Color.incorrectTint : Color.elevatedSurface)),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .foregroundStyle(
                                isCurrent ? CFATheme.Colors.onBrand
                                : (st == .correct ? Color.correct
                                   : (st == .incorrect ? Color.incorrect : .secondary))
                            )
                        }
                        .buttonStyle(.plain)
                        .id(idx)
                    }
                }
                .frame(height: 28)
                .padding(.vertical, 2)
            }
            .onChange(of: viewModel.index) { _, newIdx in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newIdx, anchor: .center)
                }
            }
        }
    }

    private func answerRow(index: Int, text: String, question: Question) -> some View {
        let isSelected = viewModel.selectedIndex == index
        let isCorrectOption = index == question.correctIndex
        let isEliminated = !viewModel.isSubmitted && viewModel.isEliminated(index)

        let borderColor: Color = {
            if !viewModel.isSubmitted {
                return isSelected ? .brand : .hairline
            }
            if isCorrectOption { return .correct }
            if isSelected { return .incorrect }
            return .hairline
        }()

        let fillColor: Color = {
            if !viewModel.isSubmitted {
                return isSelected ? .brandTint : .cardBackground
            }
            if isCorrectOption { return .correctTint }
            if isSelected { return .incorrectTint }
            return .cardBackground
        }()

        let badgeFill: Color = {
            if viewModel.isSubmitted {
                if isCorrectOption { return .correct }
                if isSelected { return .incorrect }
                return .elevatedSurface
            }
            return isSelected ? .brand : .elevatedSurface
        }()

        let badgeTextIsWhite = (viewModel.isSubmitted && (isCorrectOption || isSelected))
            || (!viewModel.isSubmitted && isSelected)

        return HStack(alignment: .center, spacing: 12) {
            Text(Question.letter(for: index))
                .font(.subheadline.weight(.bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(badgeFill))
                .foregroundStyle(badgeTextIsWhite ? CFATheme.Colors.onBrand : .primary)

            Group {
                if isEliminated {
                    Text(text)
                        .font(.body)
                        .strikethrough(true, color: .secondary)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    SelectableText(
                        text: text,
                        font: .preferredFont(forTextStyle: .body),
                        onTap: {
                            if !viewModel.isSubmitted {
                                viewModel.select(index)
                            }
                        }
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !viewModel.isSubmitted {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.toggleEliminate(index)
                    }
                } label: {
                    Image(systemName: isEliminated ? "arrow.uturn.backward" : "strikethrough")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isEliminated ? Color.brand : .secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-8) // 44pt touch target without making the row taller
                .accessibilityLabel(isEliminated ? "Restore choice \(Question.letter(for: index))" : "Eliminate choice \(Question.letter(for: index))")
            } else if isCorrectOption {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.correct)
            } else if isSelected {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Color.incorrect)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fillColor, in: RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous)
                .stroke(
                    borderColor,
                    style: StrokeStyle(
                        lineWidth: isSelected || (viewModel.isSubmitted && isCorrectOption) ? 2 : 1,
                        dash: isEliminated ? [5, 4] : []
                    )
                )
        )
        .opacity(isEliminated ? 0.5 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous))
        .onTapGesture {
            if !viewModel.isSubmitted {
                viewModel.select(index)
            }
        }
        .contextMenu {
            if !viewModel.isSubmitted {
                Button {
                    viewModel.toggleEliminate(index)
                } label: {
                    Label(isEliminated ? "Restore Choice" : "Eliminate Choice", systemImage: "strikethrough")
                }
            }
            Button {
                UIPasteboard.general.string = "\(Question.letter(for: index))) \(text)"
            } label: {
                Label("Copy Choice \(Question.letter(for: index))", systemImage: "doc.on.doc")
            }
        }
    }

    private func explanationCard(for question: Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: viewModel.wasCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                Text(viewModel.wasCorrect ? "Correct Answer" : "Incorrect — Correct is \(Question.letter(for: question.correctIndex))")
                    .fontWeight(.semibold)
                Spacer()
                if !question.explanation.isEmpty {
                    Button {
                        UIPasteboard.general.string = plainTextFromMath(question.explanation)
                        copiedExplanationFeedback = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedExplanationFeedback = false
                        }
                    } label: {
                        Label(copiedExplanationFeedback ? "Copied" : "Copy",
                              systemImage: copiedExplanationFeedback ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(viewModel.wasCorrect ? Color.correct : Color.incorrect)

            Divider()

            if !question.formula.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Formula")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SelectableText(
                        text: question.formula,
                        font: .monospacedSystemFont(ofSize: 14, weight: .medium)
                    )
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: CFATheme.Layout.badgeRadius, style: .continuous))
                }
            }

            if !question.explanation.isEmpty {
                RichContentView(text: question.explanation, textStyle: .callout)
            }

            if !question.explanationImageName.isEmpty {
                DiagramCardView(imageName: question.explanationImageName, maxHeight: 340)
            }

            HStack {
                Button {
                    inspectorTab = .aiTutor
                    if sizeClass == .regular && canShowInlineInspector {
                        withAnimation(.easeInOut(duration: 0.2)) { showInspector = true }
                    } else {
                        showInspectorSheet = true
                    }
                } label: {
                    Label("Ask OpenAI Tutor", systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
            }

            if !question.source.isEmpty {
                Text("Source: \(question.source) · ID \(question.id)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                .stroke(viewModel.wasCorrect ? Color.correct.opacity(0.45) : Color.incorrect.opacity(0.45), lineWidth: 1)
        )
    }

    private var summaryView: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Hero Score Card
                VStack(spacing: 14) {
                    Image(systemName: viewModel.scorePercent >= 70 ? "checkmark.seal.fill" : "chart.bar.doc.horizontal")
                        .font(.system(size: 46))
                        .foregroundStyle(viewModel.scorePercent >= 70 ? Color.correct : Color.brand)

                    VStack(spacing: 6) {
                        Text("Quiz Complete")
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)

                        HStack(spacing: 8) {
                            Text("\(viewModel.scorePercent)%")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text(viewModel.scorePercent >= 70 ? "≥70% Target" : "Target 70%")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(viewModel.scorePercent >= 70 ? Color.correct : Color.warning)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    (viewModel.scorePercent >= 70 ? Color.correctTint : Color.warningTint),
                                    in: Capsule()
                                )
                        }

                        Text("\(viewModel.correctCount) of \(viewModel.questions.count) correct")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    // Compact 3-stat strip (adapts cleanly to narrow windows)
                    HStack(spacing: 10) {
                        summaryMetric(label: "Correct", value: "\(viewModel.correctCount)", tint: .correct)
                        summaryMetric(label: "Missed", value: "\(viewModel.missed.count)", tint: viewModel.missed.isEmpty ? .secondary : .incorrect)
                        summaryMetric(label: "Avg Pace", value: "\(viewModel.avgSecondsPerQuestion)s", tint: viewModel.avgSecondsPerQuestion > CFATheme.Layout.paceBenchmarkSeconds ? .warning : .brand)
                    }

                    Label("Total Time: \(formatDuration(viewModel.elapsedSeconds))", systemImage: "clock")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )

                // Interactive Question Breakdown (tap any number to jump straight to that question)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Question Breakdown — tap any to review")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 8)], spacing: 8) {
                        ForEach(Array(viewModel.questions.enumerated()), id: \.offset) { idx, q in
                            let st = viewModel.status(for: q)
                            Button {
                                viewModel.jump(to: idx, using: service)
                            } label: {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(
                                        st == .correct ? Color.correctTint : (st == .incorrect ? Color.incorrectTint : Color.elevatedSurface),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .foregroundStyle(
                                        st == .correct ? Color.correct : (st == .incorrect ? Color.incorrect : .secondary)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )

                // Action Buttons
                VStack(spacing: 10) {
                    Button {
                        viewModel.jump(to: 0, using: service)
                    } label: {
                        Text("Review All Questions")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.brandProminent)

                    if !viewModel.missed.isEmpty {
                        Button {
                            let missedQs = viewModel.missed
                            viewModel = QuizViewModel(title: "Missed — \(title)", questions: missedQs)
                            viewModel.attach(using: service)
                        } label: {
                            Text("Practice \(viewModel.missed.count) Missed Questions")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        viewModel.persist(using: service)
                        dismiss()
                    } label: {
                        Text("Done")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color.screenBackground)
    }

    private func summaryMetric(label: String, value: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(Color.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func copyQuestion(_ question: Question) {
        var lines: [String] = []
        if !question.vignette.isEmpty {
            lines.append(plainTextFromMath(question.vignette))
            lines.append("")
        }
        lines.append(plainTextFromMath(question.text))
        lines.append("")
        for (idx, ans) in question.answers.enumerated() {
            lines.append("\(Question.letter(for: idx))) \(plainTextFromMath(ans))")
        }
        if viewModel.isSubmitted && !question.explanation.isEmpty {
            lines.append("")
            lines.append("Correct Answer: \(Question.letter(for: question.correctIndex))")
            lines.append(plainTextFromMath(question.explanation))
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copiedFeedback = false
        }
    }
}

// MARK: - V2 Question Tracker (Scannable Pill Grid + Filterable List)

private struct QuizTrackerPanel: View {
    let viewModel: QuizViewModel
    let onSelect: (Int) -> Void
    let onFinishQuiz: () -> Void

    private enum RowFilter: String, CaseIterable {
        case all = "All"
        case wrong = "Wrong"
        case flagged = "Flagged"
    }

    @State private var rowFilter: RowFilter = .all
    @State private var gridHeight: CGFloat = 0
    /// Six full rows plus a peek at the seventh, so longer quizzes look scrollable.
    private let maxGridHeight: CGFloat = 225

    private var filteredIndices: [Int] {
        viewModel.questions.indices.filter { idx in
            let q = viewModel.questions[idx]
            switch rowFilter {
            case .all: return true
            case .wrong: return viewModel.status(for: q) == .incorrect
            case .flagged: return viewModel.isFlagged(q)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Compact Score + Pacing Header
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        QuizPaceText(viewModel: viewModel)
                    }
                    Spacer()
                    Text(viewModel.answeredCount == 0 ? "—" : "\(viewModel.scorePercent)%")
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(viewModel.answeredCount == 0 ? .secondary : (viewModel.scorePercent >= 70 ? Color.correct : Color.brand))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            (viewModel.answeredCount == 0 ? Color.elevatedSurface : (viewModel.scorePercent >= 70 ? Color.correctTint : Color.brandTint)),
                            in: RoundedRectangle(cornerRadius: CFATheme.Layout.badgeRadius, style: .continuous)
                        )
                }

                // Scannable Question Pill Grid (scrollable & height-bounded for large quizzes)
                let gridContent = LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(Array(viewModel.questions.enumerated()), id: \.element.id) { idx, q in
                        let st = viewModel.status(for: q)
                        let flagged = viewModel.isFlagged(q)
                        let isCurrent = idx == viewModel.index
                        Button {
                            onSelect(idx)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(isCurrent ? .bold : .medium))
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(pillBackground(status: st, isCurrent: isCurrent),
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .foregroundStyle(pillForeground(status: st, isCurrent: isCurrent))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(isCurrent ? Color.brand : Color.hairline, lineWidth: isCurrent ? 2 : 1)
                                    )
                                if flagged {
                                    Circle()
                                        .fill(Color.warning)
                                        .frame(width: 6, height: 6)
                                        .offset(x: -3, y: 3)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .id(idx)
                    }
                }

                if viewModel.questions.count > 25 {
                    ScrollViewReader { gridProxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            gridContent
                                .padding(2)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { gridHeight = $0 }
                        }
                        .frame(height: gridHeight > 0 ? min(gridHeight, maxGridHeight) : maxGridHeight)
                        .onChange(of: viewModel.index) { _, newIdx in
                            withAnimation(.easeInOut(duration: 0.2)) {
                                gridProxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                } else {
                    gridContent
                }
            }
            .padding(12)

            Divider()

            // Filter bar for detailed list
            Picker("Filter", selection: $rowFilter) {
                ForEach(RowFilter.allCases, id: \.self) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.screenBackground)

            Divider()

            // Full-row clickable question list
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredIndices, id: \.self) { idx in
                            let q = viewModel.questions[idx]
                            let st = viewModel.status(for: q)
                            let flagged = viewModel.isFlagged(q)
                            let isCurrent = idx == viewModel.index
                            Button {
                                onSelect(idx)
                            } label: {
                                HStack(spacing: 8) {
                                    Text("#\(idx + 1)")
                                        .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                        .monospacedDigit()
                                        .frame(width: 34, alignment: .leading)

                                    Text(q.id)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    Spacer()

                                    if flagged {
                                        Image(systemName: "flag.fill")
                                            .font(.caption2)
                                            .foregroundStyle(Color.warning)
                                    }

                                    Text(st == .unanswered ? "—" : (st == .correct ? "1/1" : "0/1"))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, alignment: .trailing)

                                    Group {
                                        switch st {
                                        case .correct:
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Color.correct)
                                        case .incorrect:
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(Color.incorrect)
                                        case .unanswered:
                                            Image(systemName: "circle")
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .font(.subheadline)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(isCurrent ? Color.brandTint : Color.clear)
                                .contentShape(Rectangle())
                                .overlay(alignment: .leading) {
                                    if isCurrent {
                                        Rectangle().fill(Color.brand).frame(width: 3)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .id(idx)

                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .onChange(of: viewModel.index) { _, newIdx in
                    withAnimation { proxy.scrollTo(newIdx, anchor: .center) }
                }
            }

            // Kaplan-style bottom SUBMIT QUIZ bar pinned at the bottom of the right panel
            Divider()
            Button {
                onFinishQuiz()
            } label: {
                Text(viewModel.completedAt != nil ? "VIEW SUMMARY" : "SUBMIT QUIZ")
                    .font(.subheadline.weight(.bold))
                    .tracking(0.6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(Color.brand)
            .padding(12)
            .background(Color.cardBackground)
        }
    }

    private func pillBackground(status: QuizViewModel.QuestionStatus, isCurrent: Bool) -> Color {
        switch status {
        case .correct: return .correctTint
        case .incorrect: return .incorrectTint
        case .unanswered: return isCurrent ? .brandTint : .elevatedSurface
        }
    }

    private func pillForeground(status: QuizViewModel.QuestionStatus, isCurrent: Bool) -> Color {
        switch status {
        case .correct: return .correct
        case .incorrect: return .incorrect
        case .unanswered: return isCurrent ? .brand : .primary
        }
    }
}

/// Isolated so 1-second ticks redraw only this line, not the whole tracker panel.
private struct QuizPaceText: View {
    let viewModel: QuizViewModel

    var body: some View {
        Text("Time: \(formatDuration(viewModel.elapsedSeconds)) · Avg \(viewModel.avgSecondsPerQuestion)s/Q")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

/// Isolated timer pill so 1-second ticks only redraw this badge instead of the full question workspace.
private struct QuizTimerBadge: View {
    let viewModel: QuizViewModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
                .font(.caption2)
            Text(formatDuration(viewModel.elapsedSeconds))
                .monospacedDigit()
            if viewModel.isOverPace {
                Text("· >90s")
                    .fontWeight(.semibold)
            }
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(viewModel.isOverPace ? Color.warning : .secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(viewModel.isOverPace ? Color.warningTint : Color.elevatedSurface, in: Capsule())
    }
}
