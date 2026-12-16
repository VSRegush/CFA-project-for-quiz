#!/usr/bin/env python3
"""
Audits and repairs all math formatting, broken decimal superscripts,
garbled multi-line equations, subscript/superscript mismatches, and
missing explanations across all 2,672 questions in questions.json.
"""
import json
import re
from pathlib import Path

JSON_PATH = Path("/Users/volodymyrregush/Documents/CFA project for quiz/CFAStudy/Resources/questions.json")

EXACT_EXPLANATION_FIXES = {
    "CI-1644580": (
        "The cash conversion cycle, also called the net operating cycle, is:\n"
        "Cash conversion cycle = (average days of receivables) + (average days of inventory) – (average days of payables)\n\n"
        "The cash conversion cycle measures the length of time required to convert a firm's cash investment in inventory back into cash resulting from the sale of the inventory. A short cash conversion cycle is good because it indicates a relatively low investment in working capital."
    ),
    "DER-1645960": (
        "During the life of a forward contract on an underlying asset with no holding costs or benefits, the value to the long equals the spot price minus the present value of the forward price:\n"
        "Vₜ(T) = Sₜ – F₀(T)(1 + R_f)^{–(T – t)}."
    ),
    "EQ-1645520": (
        "D₁ = $1.65, E₁ = $4.70, k = 12%, g = 10%.\n"
        "⟦P₀⁄E₁⟧ = ⟦D₁ / E₁⁄k − g⟧ = ⟦1.65 / 4.70⁄0.12 − 0.10⟧ = ⟦0.351⁄0.02⟧ = 17.6"
    ),
    "EQ-1866860": (
        "P/E = ⟦dividend payout ratio⁄k − g⟧\n"
        "Dividend payout ratio = 1 − retention ratio = 1 − 0.40 = 0.60\n"
        "Growth rate (g) = retention rate × ROE = 0.40 × 15% = 6%\n"
        "P/E = ⟦0.60⁄0.14 − 0.06⟧ = 7.5"
    ),
    "ETH-1583745": (
        "Under Standard IV(A) Loyalty, departing employees may make preparations to establish a new firm (such as registering the new company) as long as these preparations do not conflict with their duty to their current employer. While still employed, Gee may not solicit her employer's clients or coworkers or notify clients of her departure to direct them to her new firm."
    ),
    "FSA-1866790": (
        "Dilution occurs since the exercise price for the warrants ($45) is less than the average market price for the shares ($50). The incremental number of shares outstanding is found using the treasury stock method:\n"
        "Incremental shares = ⟦market price − exercise price⁄market price⟧ × # warrants = ⟦$50 − $45⁄$50⟧ × 120,000 = 12,000\n"
        "Number of shares to use in diluted EPS calculation = 500,000 + 12,000 = 512,000."
    ),
    "FSA-1866787": (
        "| Component | Weighted Calculation | Share-Months |\n"
        "| Original shares of common stock | 1,000,000 × 12 | 12,000,000 |\n"
        "| 10% stock dividend | 100,000 × 12 | 1,200,000 |\n"
        "| New shares issued Sept 30 | 400,000 × 3 | 1,200,000 |\n"
        "| Total weighted average shares | 14,400,000 / 12 | 1,200,000 |\n\n"
        "Stock dividends are assumed to have been outstanding since the beginning of the year."
    ),
    "FSA-1644880": (
        "FCFF = CFO + Int(1 − tax rate) − capital expenditures\n"
        "Tax rate = ⟦$1,540⁄$4,400⟧ = 35%\n"
        "FCFF = $3,500 + [$195 × (1 − 0.35)] − $727 = $3,500 + $126.75 − $727 = $2,899.75 ≈ $2,900."
    ),
    "FI-1645561": (
        "Inflation-adjusted principal after 6 months = $100,000 × (1 + 0.025 / 2) = $100,000 × 1.0125 = $101,250.\n"
        "Coupon payment = $101,250 × ⟦0.04⁄2⟧ = $2,025."
    ),
    "FI-1645757": (
        "(1 + 1y1y)(1 + s₁) = (1 + s₂)²\n"
        "(1 + 0.05)(1 + s₁) = (1 + 0.06)²\n"
        "1 + s₁ = ⟦(1.06)²⁄1.05⟧ = ⟦1.1236⁄1.05⟧ = 1.0701\n"
        "s₁ = 0.0701, or 7.0%."
    ),
    "FI-1645758": (
        "The one-year spot rate is computed as follows:\n"
        "s₁ = ⟦(1 + s₂)²⁄(1 + f₁,₁)¹⟧ − 1 = ⟦(1 + 0.0589)²⁄(1 + 0.0605)¹⟧ − 1 = 5.73%."
    ),
    "FI-1866869": (
        "The 2-year forward rate two years from today (2y2y) is:\n"
        "2y2y = [⟦(1.07)⁴⁄(1.05)²⟧]^{0.5} − 1 = 0.0904, or 9.04%.\n"
        "As a quick approximation: ⟦(4 × 7%) − (2 × 5%)⁄2⟧ = 9%."
    ),
    "PM-1646102": (
        "ρ₁,₂ = ⟦0.048⁄(0.026)^{0.5} × (0.188)^{0.5}⟧ = 0.69, which is lower than the original 0.79."
    ),
    "PM-1646115": (
        "Variance = (0.40)²(0.18)² + (0.60)²(0.24)² + 2(0.40)(0.60)(0.18)(0.24)(0.60) = 0.03836.\n"
        "Standard deviation = (0.03836)^{0.5} = 0.1959, or 19.59%."
    ),
    "PM-1646118": (
        "The portfolio standard deviation = [(0.4)²(0.25) + (0.6)²(0.4) + 2(0.4)(0.6)(1)(0.25)^{0.5}(0.4)^{0.5}]^{0.5} = 0.5795."
    ),
    "QM-1572642": (
        "The formula to calculate the harmonic mean is:\n"
        "X_H = ⟦4⁄(1/12) + (1/14) + (1/11) + (1/9)⟧ = $11.21.\n"
        "Note that the arithmetic mean stock price is $11.50, and because the harmonic mean will always be less than the arithmetic mean for any dataset with unequal values, $11.75 would never be possible."
    ),
    "QM-1577767": (
        "The arithmetic mean is equal to the average of the four data points, calculated by summing all four returns and dividing by the number of returns:\n"
        "Arithmetic mean = ⟦R₁ + R₂ + R₃ + R₄⁄4⟧ = ⟦0.0526 − 0.0210 + 0.0386 + 0.0818⁄4⟧ = 0.0380, or 3.80%."
    ),
    "QM-1572681": (
        "A zero-coupon bond pays no interest, but it is most often purchased at a price heavily discounted from par value. The relationship between present value, future value, time, and yield to maturity is:\n"
        "$726.27 = ⟦$1,000⁄(1 + r)¹⁰⟧\n"
        "1 + r = (⟦1,000⁄726.27⟧)^{1/10} = 1.0325\n"
        "r = 1.0325 − 1 = 0.0325, or 3.25%.\n"
        "Calculator steps: N = 10; PV = –726.27; PMT = 0; FV = 1,000; CPT I/Y = 3.25%.\n"
        "2.75% is the yield to maturity if the present value is incorrectly input as $762.27 instead of $726.27. The yield on similar bonds does not reflect the yield on a specific bond."
    ),
    "QM-1572682": (
        "With a fixed-coupon, annual-pay bond, the annual interest payment and the principal payment are discounted at the yield to maturity. Set N = 6, PMT = 50 (1,000 × 5%), FV = 1,000, and I/Y = 4.5%:\n"
        "PV = ⟦50⁄1.045⟧ + ⟦50⁄(1.045)²⟧ + ... + ⟦1,050⁄(1.045)⁶⟧ = $1,025.79\n"
        "Calculator steps: N = 6; I/Y = 4.5; PMT = 50; FV = 1,000; CPT PV = –1,025.79.\n"
        "Because the yield to maturity (4.5%) is below the coupon rate (5%), the bond's current price must be above the par value of $1,000. $975 would only be possible if the yield was above the coupon rate."
    ),
    "QM-1572700": (
        "With a future value of $500,000, a present value of $365,000, and a maturity of 10 years, the annualized rate of return is:\n"
        "⟦$500,000⁄(1 + r)¹⁰⟧ = $365,000\n"
        "(1 + r)¹⁰ = ⟦$500,000⁄$365,000⟧ = 1.36986\n"
        "r = (1.36986)^{1/10} − 1 = 0.0320, or 3.20%.\n"
        "Calculator steps: N = 10; PV = –365,000; PMT = 0; FV = 500,000; CPT I/Y = 3.20%.\n"
        "Because the annualized return is 3.20% and the question asks what the bond's price must be to earn above 3.20%, the price must be lower than $365,000 (price and yield move inversely)."
    ),
    "QM-1591287": (
        "Arithmetic mean = (14 + 6 + (−5) + 20) / 4 = 8.75%.\n"
        "Geometric mean = (1.14 × 1.06 × 0.95 × 1.20)^{0.25} – 1 = 8.34%."
    ),
    "QM-1591292": (
        "The geometric return is calculated as follows:\n"
        "G = [(1 + 0.20)(1 + 0.15)(1 + 0.00)(1 – 0.05)(1 – 0.05)]^{1/5} – 1\n"
        "G = (1.20 × 1.15 × 1.00 × 0.95 × 0.95)^{0.2} – 1 = 0.0449, or 4.49%."
    ),
    "QM-1591294": (
        "The geometric return is calculated as follows:\n"
        "G = [(1 + 0.25)(1 + 0.15)(1 + 0.12)(1 – 0.08)(1 – 0.14)]^{1/5} – 1\n"
        "G = (1.25 × 1.15 × 1.12 × 0.92 × 0.86)^{0.2} – 1 = 0.0496, or 4.96%.\n"
        "The geometric return will always be less than or equal to the arithmetic return. In this case the arithmetic return was 6%."
    ),
    "QM-1591296": (
        "G = [(1.10)(0.85)(1.00)(1.05)]^{0.25} – 1\n"
        "G = (0.98175)^{0.25} – 1 = 0.9954 – 1 = –0.00459 ≈ –0.5%\n"
        "Note: Taking a number to the 0.25 power is the same as taking the fourth root of the number."
    ),
    "QM-1816506": (
        "Harmonic mean = ⟦4⁄(1/1.04) + (1/1.03) + (1/1.02) + (1/1.30)⟧ − 1 = 0.0864 = 8.64%\n"
        "Geometric mean = [(1.04)(1.03)(1.02)(1.30)]^{1/4} − 1 = 0.0917 = 9.17%\n"
        "Arithmetic mean = ⟦4% + 3% + 2% + 30%⁄4⟧ = 9.75%"
    ),
    "QM-1572805": (
        "The standard deviation of two stocks that are perfectly positively correlated is the weighted average of the standard deviations: 0.5(18.9%) + 0.5(14.73%) = 16.82%. This relationship is true only when the correlation is +1. Otherwise, you must use the general formula:\n"
        "σₚ = [w₁²σ₁² + w₂²σ₂² + 2w₁w₂σ₁σ₂ρ₁,₂]^{0.5}"
    ),
    "QM-1816529": (
        "| Portfolio | Safety-First Ratio Calculation | SFRatio |\n"
        "| Portfolio X | (12% − 5%) / 14% | 0.50 |\n"
        "| Portfolio Y | (17% − 5%) / 20% | 0.60 |\n"
        "| Portfolio Z | (22% − 5%) / 25% | 0.68 |\n\n"
        "According to the safety-first criterion, Portfolio Z, with the largest ratio (0.68), is the best alternative."
    ),
    "QM-1572878": (
        "At a 10% level of significance, the critical z-values for a two-tailed test are ±1.645, so the decision rule is to reject the null if the test statistic < –1.645 or > +1.645. With a sample size of 252 and a standard deviation of 0.12%, the standard error is:\n"
        "s_x̄ = ⟦s⁄√n⟧ = ⟦0.12%⁄√252⟧ = 0.0075593%\n"
        "The test statistic is:\n"
        "z = ⟦0.0007⁄0.000075593⟧ = 9.26\n"
        "Because the test statistic of 9.26 > 1.645, Rigley will reject the null that the daily equity return is equal to zero."
    ),
}

EXACT_QUESTION_FIXES = {
    "QM-1591296": (
        "An analyst observes the following four annual returns: R₁ = +10%, R₂ = –15%, R₃ = 0%, and R₄ = +5%. The average compound annual rate over the four years is closest to:"
    ),
    "QM-1816532": (
        "Student's t-distribution, level of significance for a two-tailed test:\n\n"
        "| df | 0.20 | 0.10 | 0.05 | 0.02 | 0.01 | 0.001 |\n"
        "| 16 | 1.337 | 1.746 | 2.120 | 2.583 | 2.921 | 4.015 |\n"
        "| 17 | 1.333 | 1.740 | 2.110 | 2.567 | 2.898 | 3.965 |\n"
        "| 18 | 1.330 | 1.734 | 2.101 | 2.552 | 2.878 | 3.922 |\n"
        "| 19 | 1.328 | 1.729 | 2.093 | 2.539 | 2.861 | 3.883 |\n"
        "| 20 | 1.325 | 1.725 | 2.086 | 2.528 | 2.845 | 3.850 |\n\n"
        "Based on a sample correlation coefficient of −0.525 from a sample size of 19, an analyst calculates a t-statistic of ⟦−0.525√(19 − 2)⁄√(1 − (−0.525)²)⟧ = −2.5433. The analyst can reject the hypothesis that the population correlation coefficient equals zero:"
    ),
}

def clean_general(text: str) -> str:
    if not text:
        return text
    # Broken decimal superscripts -> crisp native ^{...}
    text = text.replace("⁰.2⁵", "^{0.25}")
    text = text.replace("⁰.5", "^{0.5}")
    text = text.replace("⁰.2", "^{0.2}")
    # Subscript/superscript mismatches in portfolio & return formulas
    text = text.replace("σ²²", "σ₂²")
    text = text.replace("σ² ²", "σ₂²")
    text = text.replace("σ₁σ²", "σ₁σ₂")
    text = text.replace("σ₁ σ²", "σ₁ σ₂")
    text = text.replace("σRandy =YBranton", "σRandy = σBranton")
    text = text.replace("HPR²", "HPR₂")
    text = text.replace("W₂σ²", "W₂σ₂")
    text = text.replace("(σ²)²", "(σ₂)²")
    text = text.replace("r₁,²", "r₁,₂")
    text = text.replace("ρ₁,²", "ρ₁,₂")
    text = text.replace("p₁,²", "ρ₁,₂")
    text = text.replace("E(R²)", "E(R₂)")
    text = text.replace("The vari ance", "The variance")
    return text

def strip_stray_module_tag(exp: str) -> str:
    # Remove trailing or inline "(Module 28.4, LOS 28.d)" since module/LOS is already shown in the header
    return re.sub(r"\s*\(Module\s+\d+(?:\.\d+)?,\s*LOS\s+[^\)]+\)\s*", " ", exp).strip()

with open(JSON_PATH) as f:
    qs = json.load(f)

updated = 0
for q in qs:
    qid = q["id"]
    orig_q = q.get("question", "")
    orig_e = q.get("explanation", "")
    orig_a = list(q.get("answers", []))

    if qid in EXACT_QUESTION_FIXES:
        q["question"] = EXACT_QUESTION_FIXES[qid]
    else:
        q["question"] = clean_general(orig_q)

    if qid in EXACT_EXPLANATION_FIXES:
        q["explanation"] = EXACT_EXPLANATION_FIXES[qid]
    else:
        q["explanation"] = strip_stray_module_tag(clean_general(orig_e))

    q["answers"] = [clean_general(a) for a in orig_a]

    if q["question"] != orig_q or q["explanation"] != orig_e or q["answers"] != orig_a:
        updated += 1

with open(JSON_PATH, "w") as f:
    json.dump(qs, f, indent=2, ensure_ascii=False)

print(f"Repaired {updated} questions in {JSON_PATH.name} (total {len(qs)}).")
