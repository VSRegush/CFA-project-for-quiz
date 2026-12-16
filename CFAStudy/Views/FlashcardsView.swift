import SwiftUI
import SwiftData

/// V2 FSRS Flashcard Session: centered 620pt focus stage, Warm Paper diagram card,
/// keyboard shortcuts (Space to flip, 1–4 for Again/Hard/Good/Easy), and OpenAI Tutor.
struct FlashcardSessionView: View {
    let title: String
    let cards: [Question]

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var isFlipped = false
    @State private var showAITutor = false

    private var service: StudyService { StudyService(context: context) }
    private var current: Question? { cards.indices.contains(index) ? cards[index] : nil }

    var body: some View {
        NavigationStack {
            Group {
                if let q = current {
                    VStack(spacing: 0) {
                        ProgressBar(value: Double(index) / Double(max(1, cards.count)), height: 4)
                            .padding(.horizontal)
                            .padding(.top, 8)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                // Front of card
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        Text(q.topicName)
                                            .font(.system(size: 11, weight: .semibold))
                                            .tracking(0.6)
                                            .foregroundStyle(Color.brand)
                                            .textCase(.uppercase)
                                        Spacer()
                                        Text("Card \(index + 1) of \(cards.count)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }

                                    RichContentView(text: q.text, textStyle: .body)

                                    if !q.imageName.isEmpty {
                                        DiagramCardView(imageName: q.imageName, maxHeight: 280)
                                    }
                                }
                                .padding(18)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                                        .stroke(Color.hairline, lineWidth: 1)
                                )

                                // Back of card (revealed answer + explanation)
                                if isFlipped {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Label("Correct Answer: \(Question.letter(for: q.correctIndex))",
                                              systemImage: "checkmark.circle.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color.correct)

                                        if q.answers.indices.contains(q.correctIndex) {
                                            SelectableText(
                                                text: q.answers[q.correctIndex],
                                                font: .systemFont(ofSize: 16, weight: .semibold)
                                            )
                                        }

                                        if !q.explanation.isEmpty {
                                            Divider()
                                            RichContentView(text: q.explanation, textStyle: .callout)
                                        }

                                        Button {
                                            showAITutor = true
                                        } label: {
                                            Label("Ask OpenAI Tutor", systemImage: "sparkles")
                                                .font(.caption.weight(.medium))
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    .padding(18)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                                            .stroke(Color.correct.opacity(0.45), lineWidth: 1)
                                    )
                                }
                            }
                            .padding()
                            .frame(maxWidth: 620)
                            .frame(maxWidth: .infinity)
                        }

                        // Bottom FSRS Dock (with Space and 1–4 keyboard shortcuts)
                        VStack(spacing: 0) {
                            Divider()
                            if isFlipped {
                                ratingBar(for: q)
                            } else {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) { isFlipped = true }
                                } label: {
                                    Text("Show Answer")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.borderedProminent)
                                .keyboardShortcut(.space, modifiers: [])
                                .padding()
                                .frame(maxWidth: 620)
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .background(Color.cardBackground)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(Color.correct)
                        Text("Flashcard Session Complete")
                            .font(.title2.weight(.bold))
                        Text("Reviewed \(cards.count) cards with FSRS spaced repetition.")
                            .foregroundStyle(.secondary)
                        Button("Done") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                }
            }
            .background(Color.screenBackground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $showAITutor) {
                if let q = current {
                    AITutorSheet(question: q, selectedIndex: q.correctIndex, isSubmitted: true)
                }
            }
        }
    }

    private func ratingBar(for question: Question) -> some View {
        let p = service.progress(for: question)
        return HStack(spacing: 8) {
            ForEach(FSRSRating.allCases) { rating in
                let preview = FSRSScheduler.schedule(
                    stability: p.fsrsStability,
                    difficulty: p.fsrsDifficulty,
                    reps: p.fsrsReps,
                    rating: rating
                )
                Button {
                    FSRSScheduler.apply(rating, to: question, using: service)
                    isFlipped = false
                    index += 1
                } label: {
                    VStack(spacing: 3) {
                        Text(rating.label)
                            .font(.subheadline.weight(.semibold))
                        Text(FSRSScheduler.formatInterval(preview.intervalDays))
                            .font(.caption2.monospacedDigit())
                            .opacity(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(ratingTint(rating), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(ratingColor(rating))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(ratingColor(rating).opacity(0.3), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(rating.rawValue)")), modifiers: [])
            }
        }
        .padding()
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    private func ratingColor(_ rating: FSRSRating) -> Color {
        switch rating {
        case .again: return .incorrect
        case .hard: return .warning
        case .good: return .brand
        case .easy: return .correct
        }
    }

    private func ratingTint(_ rating: FSRSRating) -> Color {
        switch rating {
        case .again: return .incorrectTint
        case .hard: return .warningTint
        case .good: return .brandTint
        case .easy: return .correctTint
        }
    }
}
