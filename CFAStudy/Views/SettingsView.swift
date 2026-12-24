import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// V2 Settings: Exam Profile (countdown & reading font), Question Bank import,
/// OpenAI Tutor configuration with live status badge, and Reset Progress.
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(QuestionBank.self) private var bank
    @Environment(StudyData.self) private var study

    @AppStorage(CFATheme.PrefKeys.selectedLevel) private var selectedLevel = 1
    @AppStorage(CFATheme.PrefKeys.useSerifReading) private var useSerifReading = false
    @AppStorage(CFATheme.PrefKeys.appTheme) private var appThemeRaw = AppTheme.system.rawValue
    @AppStorage(CFATheme.PrefKeys.hasExamDate) private var hasExamDate = false
    @AppStorage(CFATheme.PrefKeys.examDateEpoch) private var examDateEpoch: Double = Date().addingTimeInterval(86400 * 90).timeIntervalSince1970

    @State private var showingImporter = false
    @State private var statusMessage: String?
    @State private var showingResetConfirm = false
    @State private var openaiKey = AITutorService.apiKey
    @State private var openaiModel = AITutorService.model

    private var examDateBinding: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: examDateEpoch > 0 ? examDateEpoch : Date().addingTimeInterval(86400 * 90).timeIntervalSince1970) },
            set: { examDateEpoch = $0.timeIntervalSince1970 }
        )
    }

    var body: some View {
        Form {
            Section {
                Text("Settings")
                    .font(.system(size: 28, weight: .bold))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
            }

            Section("Appearance & Theme") {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = appThemeRaw == theme.rawValue
                    let (c1, c2, c3) = theme.swatchHexes
                    Button {
                        appThemeRaw = theme.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            HStack(spacing: 3) {
                                Circle().fill(CFATheme.Colors.hex(c1)).frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(Color.hairline, lineWidth: 0.7))
                                Circle().fill(CFATheme.Colors.hex(c2)).frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(Color.hairline, lineWidth: 0.7))
                                Circle().fill(CFATheme.Colors.hex(c3)).frame(width: 14, height: 14)
                            }
                            Text(theme.displayName)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.brand)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowBackground(Color.cardBackground)

            Section("Exam Profile & Reading") {
                Toggle("Set CFA Exam Date", isOn: $hasExamDate)
                if hasExamDate {
                    DatePicker("Exam Date", selection: examDateBinding, in: Date()..., displayedComponents: .date)
                }

                Picker("Question Reading Font", selection: $useSerifReading) {
                    Text("SF Pro (Sans-Serif)").tag(false)
                    Text("New York (Serif)").tag(true)
                }
            }
            .listRowBackground(Color.cardBackground)

            Section("CFA Exam Level") {
                Picker("Active Curriculum", selection: $selectedLevel) {
                    Text("CFA Level I").tag(1)
                    Text("CFA Level II").tag(2)
                }
                .pickerStyle(.segmented)

                let l1Count = bank.level(1).questions.count
                let l2Count = bank.level(2).questions.count
                LabeledContent("Level I Questions", value: "\(l1Count)")
                LabeledContent("Level II Questions", value: "\(l2Count)")
            }
            .listRowBackground(Color.cardBackground)

            Section("Question Bank") {
                LabeledContent("Total Questions Loaded", value: "\(bank.totalCount)")
                LabeledContent("Questions Studied", value: "\(study.studiedCount)")

                Button {
                    showingImporter = true
                } label: {
                    Label("Import JSON or CSV File…", systemImage: "square.and.arrow.down")
                }

                Button {
                    do {
                        if let res = try QuestionImporter.importBundledQuestionsIfNeeded(into: context, force: true) {
                            bank.reload()
                            study.refreshNow()
                            statusMessage = "Bundled bank synced: \(res.message)"
                        } else {
                            statusMessage = "No bundled questions.json found."
                        }
                    } catch {
                        statusMessage = "Import failed: \(error.localizedDescription)"
                    }
                } label: {
                    Label("Reload Bundled Question Bank", systemImage: "arrow.clockwise")
                }
            }
            .listRowBackground(Color.cardBackground)

            Section {
                HStack {
                    Text("Status")
                    Spacer()
                    let configured = !openaiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Text(configured ? "Configured" : "Not Configured")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(configured ? Color.correct : Color.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(configured ? Color.correctTint : Color.warningTint, in: Capsule())
                }

                SecureField("sk-... (OpenAI API Key)", text: $openaiKey)
                    .onChange(of: openaiKey) { _, newValue in
                        AITutorService.apiKey = newValue
                    }

                Picker("Model", selection: $openaiModel) {
                    Text("gpt-4o-mini (Fast & Low Cost)").tag("gpt-4o-mini")
                    Text("gpt-4o (Most Capable)").tag("gpt-4o")
                }
                .onChange(of: openaiModel) { _, newValue in
                    AITutorService.model = newValue
                }

                Text("Your OpenAI API key stays locally on this device and is only sent directly to OpenAI when you ask a question in the AI Tutor inspector.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("AI Tutor (OpenAI)")
            }
            .listRowBackground(Color.cardBackground)

            Section("Danger Zone") {
                Button(role: .destructive) {
                    showingResetConfirm = true
                } label: {
                    Label("Reset All Study Progress", systemImage: "trash")
                }
            }
            .listRowBackground(Color.cardBackground)
        }
        .scrollContentBackground(.hidden)
        .background(Color.screenBackground)
        .navigationTitle("Settings")
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.json, .commaSeparatedText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let dtos = try QuestionImporter.decodeFile(at: url)
                    let res = try QuestionImporter.upsert(dtos, into: context)
                    bank.reload()
                    study.refreshNow()
                    statusMessage = "Imported \(url.lastPathComponent): \(res.message)"
                } catch {
                    statusMessage = "Import failed: \(error.localizedDescription)"
                }
            case .failure(let error):
                statusMessage = "Could not open file: \(error.localizedDescription)"
            }
        }
        .alert("Question Bank", isPresented: .constant(statusMessage != nil)) {
            Button("OK") { statusMessage = nil }
        } message: {
            Text(statusMessage ?? "")
        }
        .confirmationDialog("Reset all study progress?", isPresented: $showingResetConfirm, titleVisibility: .visible) {
            Button("Reset Progress", role: .destructive) {
                do {
                    try StudyService(context: context).resetAllProgress()
                    statusMessage = "Study progress has been reset. Your question bank was kept."
                } catch {
                    statusMessage = "Reset failed: \(error.localizedDescription)"
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears your answered history, saved quizzes, accuracy statistics, FSRS schedules, and bookmarks. Your questions will not be deleted.")
        }
    }
}
