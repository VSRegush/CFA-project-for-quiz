import SwiftUI
import SwiftData

/// App entry point. Creates the SwiftData database (stored on the device,
/// works fully offline) and shows the root view.
@main
struct CFAStudyApp: App {
    @AppStorage(CFATheme.PrefKeys.appTheme) private var appThemeRaw = AppTheme.system.rawValue

    let container: ModelContainer = {
        let schema = Schema([Question.self, QuestionProgress.self, AnswerRecord.self, SavedQuiz.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not create the database: \(error)")
        }
    }()

    /// Lives above RootView so switching theme (which rebuilds RootView) keeps it loaded.
    @State private var bank: QuestionBank
    @State private var study: StudyData

    init() {
        let bank = QuestionBank(context: container.mainContext)
        _bank = State(initialValue: bank)
        _study = State(initialValue: StudyData(container: container, bank: bank))
    }

    private var activeTheme: AppTheme {
        AppTheme(rawValue: appThemeRaw) ?? .system
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(appThemeRaw)
                .environment(bank)
                .environment(study)
                .tint(CFATheme.Colors.brandPrimary)
                .foregroundColor(activeTheme == .ryujinscales ? CFATheme.Colors.hex(0xFFE4BC) : nil)
                .preferredColorScheme(activeTheme.preferredColorScheme)
        }
        #if targetEnvironment(macCatalyst)
        .defaultSize(width: 1220, height: 840)
        .windowResizability(.automatic)
        #endif
        .modelContainer(container)
    }
}
