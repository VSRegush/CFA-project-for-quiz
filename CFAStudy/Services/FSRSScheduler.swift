import Foundation

/// Rating choices for spaced-repetition flashcard reviews (FSRS).
enum FSRSRating: Int, CaseIterable, Identifiable {
    case again = 1
    case hard = 2
    case good = 3
    case easy = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .again: return "Again"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

/// Lightweight FSRS-4.5 inspired spaced-repetition scheduler (Rondo / Anki style)
/// running 100% locally on SwiftData.
enum FSRSScheduler {
    // Initial stability in days for first review (Again, Hard, Good, Easy)
    private static let initialStability: [Double] = [0.4, 1.0, 3.0, 7.0]

    struct ScheduleOutcome {
        let stability: Double
        let difficulty: Double
        let intervalDays: Double
        let nextDue: Date
    }

    static func schedule(
        stability: Double,
        difficulty: Double,
        reps: Int,
        rating: FSRSRating,
        now: Date = .now
    ) -> ScheduleOutcome {
        let r = Double(rating.rawValue)

        // First-time card
        if reps == 0 || stability <= 0 {
            let s0 = initialStability[rating.rawValue - 1]
            let d0 = clamp(5.0 - (r - 3.0) * 0.8, min: 1.0, max: 10.0)
            let days = rating == .again ? (10.0 / 1440.0) : s0 // 10 min for Again
            return ScheduleOutcome(
                stability: s0,
                difficulty: d0,
                intervalDays: days,
                nextDue: now.addingTimeInterval(days * 86400)
            )
        }

        // Update difficulty with mean reversion toward 5.0
        let rawD = difficulty - 0.6 * (r - 3.0)
        let nextD = clamp(0.9 * rawD + 0.1 * 5.0, min: 1.0, max: 10.0)

        let nextS: Double
        let intervalDays: Double
        switch rating {
        case .again:
            nextS = max(0.4, stability * 0.35)
            intervalDays = 10.0 / 1440.0 // 10 minutes
        case .hard:
            nextS = max(1.0, stability * 1.2)
            intervalDays = nextS
        case .good:
            let factor = max(1.3, 2.5 - (nextD - 1.0) * 0.12)
            nextS = min(365.0, max(stability + 1.0, stability * factor))
            intervalDays = nextS
        case .easy:
            let factor = max(1.8, 3.2 - (nextD - 1.0) * 0.12)
            nextS = min(365.0, max(stability + 2.0, stability * factor))
            intervalDays = nextS
        }

        return ScheduleOutcome(
            stability: nextS,
            difficulty: nextD,
            intervalDays: intervalDays,
            nextDue: now.addingTimeInterval(intervalDays * 86400)
        )
    }

    /// Applies an FSRS rating to a `QuestionProgress` record and saves it.
    static func apply(_ rating: FSRSRating, to question: Question, using service: StudyService) {
        let p = service.progress(for: question)
        let outcome = schedule(
            stability: p.fsrsStability,
            difficulty: p.fsrsDifficulty,
            reps: p.fsrsReps,
            rating: rating
        )
        p.fsrsStability = outcome.stability
        p.fsrsDifficulty = outcome.difficulty
        p.fsrsDueDate = outcome.nextDue
        p.fsrsReps += 1
        p.lastAnsweredAt = .now
        if rating == .again {
            p.needsReview = true
        } else if rating == .good || rating == .easy {
            p.needsReview = false
        }
        try? service.context.saveStudyChanges()
    }

    static func formatInterval(_ days: Double) -> String {
        if days < 1.0 / 24.0 {
            return "\(max(1, Int((days * 1440).rounded())))m"
        } else if days < 1.0 {
            return "\(max(1, Int((days * 24).rounded())))h"
        } else if days < 30 {
            return "\(Int(days.rounded()))d"
        } else {
            let months = days / 30.0
            return String(format: "%.1fmo", months)
        }
    }

    private static func clamp(_ v: Double, min lo: Double, max hi: Double) -> Double {
        Swift.max(lo, Swift.min(hi, v))
    }
}
