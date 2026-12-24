import SwiftUI

/// The 10 topic areas of the CFA Level I and Level II curricula.
///
/// The raw value is the full topic name used in questions.json / CSV files.
enum Topic: String, CaseIterable, Identifiable, Codable {
    case ethics = "Ethical and Professional Standards"
    case quantitative = "Quantitative Methods"
    case economics = "Economics"
    case financialStatementAnalysis = "Financial Statement Analysis"
    case corporateIssuers = "Corporate Issuers"
    case equity = "Equity Investments"
    case fixedIncome = "Fixed Income"
    case derivatives = "Derivatives"
    case alternatives = "Alternative Investments"
    case portfolioManagement = "Portfolio Management"

    var id: String { rawValue }

    /// Short name for compact places such as charts.
    var shortName: String {
        switch self {
        case .ethics: return "Ethics"
        case .quantitative: return "Quant"
        case .economics: return "Economics"
        case .financialStatementAnalysis: return "FSA"
        case .corporateIssuers: return "Corp. Issuers"
        case .equity: return "Equity"
        case .fixedIncome: return "Fixed Income"
        case .derivatives: return "Derivatives"
        case .alternatives: return "Alternatives"
        case .portfolioManagement: return "Portfolio Mgmt"
        }
    }

    /// SF Symbol shown next to the topic.
    var systemImage: String {
        switch self {
        case .ethics: return "checkmark.shield"
        case .quantitative: return "function"
        case .economics: return "globe.americas"
        case .financialStatementAnalysis: return "doc.text.magnifyingglass"
        case .corporateIssuers: return "building.2"
        case .equity: return "chart.line.uptrend.xyaxis"
        case .fixedIncome: return "banknote"
        case .derivatives: return "arrow.triangle.branch"
        case .alternatives: return "square.stack.3d.up"
        case .portfolioManagement: return "chart.pie"
        }
    }

    /// Exam weight range published by CFA Institute for the given level (1 or 2).
    func examWeight(level: Int) -> String {
        if level == 2 {
            return isHighWeight(level: 2) ? "10–15%" : "5–10%"
        }
        switch self {
        case .ethics: return "15–20%"
        case .quantitative: return "6–9%"
        case .economics: return "6–9%"
        case .financialStatementAnalysis: return "11–14%"
        case .corporateIssuers: return "6–9%"
        case .equity: return "11–14%"
        case .fixedIncome: return "11–14%"
        case .derivatives: return "5–8%"
        case .alternatives: return "7–10%"
        case .portfolioManagement: return "8–12%"
        }
    }

    /// Topics that carry the largest share of the exam at the given level.
    func isHighWeight(level: Int) -> Bool {
        switch self {
        case .ethics, .financialStatementAnalysis, .equity, .fixedIncome: return true
        case .portfolioManagement: return level == 2
        default: return false
        }
    }

    /// Numeric midpoint weight (sums to about 1.00 per level) used for the Exam-Weighted Readiness Score.
    func examWeightMidpoint(level: Int) -> Double {
        if level == 2 {
            return isHighWeight(level: 2) ? 0.125 : 0.075
        }
        switch self {
        case .ethics: return 0.175
        case .financialStatementAnalysis: return 0.125
        case .equity: return 0.125
        case .fixedIncome: return 0.125
        case .portfolioManagement: return 0.100
        case .alternatives: return 0.085
        case .quantitative: return 0.075
        case .economics: return 0.075
        case .corporateIssuers: return 0.075
        case .derivatives: return 0.065
        }
    }

    /// Converts a topic name from an imported file into a `Topic`.
    /// Accepts the full name as well as common abbreviations ("FSA", "Quant", ...).
    static func from(_ text: String) -> Topic? {
        // Fast path: stored questions always use the exact full name.
        if let exact = Topic(rawValue: text) { return exact }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = Topic.allCases.first(where: { $0.rawValue.lowercased() == key }) {
            return exact
        }
        let aliases: [String: Topic] = [
            "ethics": .ethics, "ethical standards": .ethics,
            "quant": .quantitative, "quantitative": .quantitative, "qm": .quantitative,
            "econ": .economics,
            "fsa": .financialStatementAnalysis, "financial reporting": .financialStatementAnalysis,
            "financial reporting and analysis": .financialStatementAnalysis,
            "corporate finance": .corporateIssuers, "corporate issuer": .corporateIssuers,
            "equity": .equity, "equities": .equity,
            "fixed-income": .fixedIncome, "bonds": .fixedIncome,
            "derivative": .derivatives,
            "alternatives": .alternatives, "alternative": .alternatives,
            "portfolio": .portfolioManagement, "pm": .portfolioManagement,
        ]
        return aliases[key]
    }
}
