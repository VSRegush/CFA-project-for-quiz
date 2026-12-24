import SwiftUI

/// OpenAI Tutor panel: embedded directly as a right-hand sidebar on iPad/Mac
/// (or inside `AITutorSheet` on compact iPhone screens).
struct AITutorPanel: View {
    let question: Question
    let selectedIndex: Int?
    let isSubmitted: Bool
    var onClose: (() -> Void)? = nil

    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var quickAPIKey = ""
    @State private var showKeyEditor = false
    @State private var hasSavedKey = !AITutorService.apiKey.isEmpty

    private let quickPrompts = [
        "Explain this simply",
        "Why are the other options wrong?",
        "Show BA II Plus keystrokes",
        "Key formula & intuition",
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Sidebar header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.brand)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Tutor")
                        .font(.headline)
                    Text("OpenAI · \(AITutorService.model)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    withAnimation { showKeyEditor.toggle() }
                } label: {
                    Image(systemName: "key")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Configure OpenAI API key")

                if let onClose {
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Close AI sidebar")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.cardBackground)

            Divider()

            if !hasSavedKey || showKeyEditor {
                apiKeySetupCard
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Ask about \(question.id)")
                                    .font(.subheadline.weight(.semibold))
                                Text("Choose a quick prompt or ask any follow-up question below.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                VStack(spacing: 6) {
                                    ForEach(quickPrompts, id: \.self) { prompt in
                                        Button {
                                            send(prompt)
                                        } label: {
                                            HStack {
                                                Text(prompt)
                                                    .font(.caption.weight(.medium))
                                                Spacer()
                                                Image(systemName: "arrow.up.right")
                                                    .font(.caption2)
                                            }
                                            .padding(.vertical, 9)
                                            .padding(.horizontal, 10)
                                            .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isLoading || !hasSavedKey)
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color.screenBackground, in: RoundedRectangle(cornerRadius: 12))
                        }

                        ForEach(messages) { msg in
                            HStack {
                                if msg.isUser { Spacer(minLength: 24) }
                                if msg.isUser {
                                    Text(msg.text)
                                        .font(.callout)
                                        .padding(10)
                                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 12))
                                        .foregroundStyle(CFATheme.Colors.onBrand)
                                } else {
                                    SelectableText(
                                        text: msg.text,
                                        font: .preferredFont(forTextStyle: .callout),
                                        parseMarkdown: true
                                    )
                                    .padding(10)
                                    .background(Color.screenBackground, in: RoundedRectangle(cornerRadius: 12))
                                }
                                if !msg.isUser { Spacer(minLength: 16) }
                            }
                            .id(msg.id)
                        }

                        if isLoading {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Thinking…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 4)
                        }

                        if let err = errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(Color.incorrect)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.incorrect.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(12)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            Divider()
            HStack(spacing: 8) {
                TextField("Ask OpenAI…", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isLoading || !hasSavedKey)
                    .onSubmit { sendCurrentInput() }

                Button {
                    sendCurrentInput()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading || !hasSavedKey)
            }
            .padding(12)
            .background(Color.cardBackground)
        }
        .background(Color.cardBackground)
    }

    private var apiKeySetupCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("OpenAI API Key")
                .font(.caption.weight(.semibold))
            HStack(spacing: 6) {
                SecureField("sk-...", text: $quickAPIKey)
                    .textFieldStyle(.roundedBorder)
                Button("Save") {
                    AITutorService.apiKey = quickAPIKey
                    hasSavedKey = !AITutorService.apiKey.isEmpty
                    quickAPIKey = ""
                    showKeyEditor = false
                    errorMessage = nil
                }
                .buttonStyle(.brandProminent)
                .controlSize(.small)
                .disabled(quickAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("Stored locally on your device.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.screenBackground)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func sendCurrentInput() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        input = ""
        send(trimmed)
    }

    private func send(_ prompt: String) {
        let prior = messages
        messages.append(ChatMessage(isUser: true, text: prompt))
        isLoading = true
        errorMessage = nil
        Task {
            do {
                let reply = try await AITutorService.ask(
                    question: question,
                    selectedIndex: selectedIndex,
                    isSubmitted: isSubmitted,
                    history: prior,
                    userPrompt: prompt
                )
                await MainActor.run {
                    messages.append(ChatMessage(isUser: false, text: reply))
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}

/// Sheet wrapper for compact screens (iPhone) and Flashcards.
struct AITutorSheet: View {
    let question: Question
    let selectedIndex: Int?
    let isSubmitted: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AITutorPanel(
            question: question,
            selectedIndex: selectedIndex,
            isSubmitted: isSubmitted,
            onClose: { dismiss() }
        )
    }
}
