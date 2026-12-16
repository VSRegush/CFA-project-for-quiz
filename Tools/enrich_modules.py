#!/usr/bin/env python3
"""
Enriches CFAStudy/Resources/questions.json with exact Kaplan Reading & Module
titles (Book I, III, IV from Schweser TOCs; Book II by exact Module X.Y number).
"""
import json
import os
import re

READINGS = {
    # Book I — Quantitative Methods
    1: "Rates and Returns",
    2: "The Time Value of Money in Finance",
    3: "Statistical Measures of Asset Returns",
    4: "Probability Trees and Conditional Expectations",
    5: "Portfolio Mathematics",
    6: "Simulation Methods",
    7: "Estimation and Inference",
    8: "Hypothesis Testing",
    9: "Parametric and Non-Parametric Tests of Independence",
    10: "Simple Linear Regression",
    11: "Introduction to Big Data Techniques",
    # Book I — Economics
    12: "Firms and Market Structures",
    13: "Understanding Business Cycles",
    14: "Fiscal Policy",
    15: "Monetary Policy",
    16: "Introduction to Geopolitics",
    17: "International Trade",
    18: "Capital Flows and the FX Market",
    19: "Exchange Rate Calculations",
    # Book I — Corporate Issuers
    20: "Organizational Forms, Corporate Issuer Features, and Ownership",
    21: "Investors and Other Stakeholders",
    22: "Corporate Governance: Conflicts, Mechanisms, Risks, and Benefits",
    23: "Working Capital and Liquidity",
    24: "Capital Investments and Capital Allocation",
    25: "Capital Structure",
    26: "Business Models",
    # Book III — Fixed Income
    47: "Fixed-Income Instrument Features",
    48: "Fixed-Income Cash Flows and Types",
    49: "Fixed-Income Issuance and Trading",
    50: "Fixed-Income Markets for Corporate Issuers",
    51: "Fixed-Income Markets for Government Issuers",
    52: "Fixed-Income Bond Valuation: Prices and Yields",
    53: "Yield and Yield Spread Measures for Fixed-Rate Bonds",
    54: "Yield and Yield Spread Measures for Floating-Rate Instruments",
    55: "The Term Structure of Interest Rates: Spot, Par, and Forward Curves",
    56: "Interest Rate Risk and Return",
    57: "Yield-Based Bond Duration Measures and Properties",
    58: "Yield-Based Bond Convexity and Portfolio Properties",
    59: "Curve-Based and Empirical Fixed-Income Risk Measures",
    60: "Credit Risk",
    61: "Credit Analysis for Government Issuers",
    62: "Credit Analysis for Corporate Issuers",
    63: "Fixed-Income Securitization",
    64: "Asset-Backed Security (ABS) Instrument and Market Features",
    65: "Mortgage-Backed Security (MBS) Instrument and Market Features",
    # Book III — Derivatives
    66: "Derivative Instrument and Derivative Market Features",
    67: "Forward Commitment and Contingent Claim Features and Instruments",
    68: "Derivative Benefits, Risks, and Issuer and Investor Uses",
    69: "Arbitrage, Replication, and the Cost of Carry in Pricing Derivatives",
    70: "Pricing and Valuation of Forward Contracts and for an Underlying with Varying Maturities",
    71: "Pricing and Valuation of Futures Contracts",
    72: "Pricing and Valuation of Interest Rates and Other Swaps",
    73: "Pricing and Valuation of Options",
    74: "Option Replication Using Put–Call Parity",
    75: "Valuing a Derivative Using a One-Period Binomial Model",
    # Book IV — Alternative Investments
    76: "Alternative Investment Features, Methods, and Structures",
    77: "Alternative Investment Performance and Returns",
    78: "Investments in Private Capital: Equity and Debt",
    79: "Real Estate and Infrastructure",
    80: "Natural Resources",
    81: "Hedge Funds",
    82: "Introduction to Digital Assets",
    # Book IV — Portfolio Management
    83: "Portfolio Risk and Return: Part I",
    84: "Portfolio Risk and Return: Part II",
    85: "Portfolio Management: An Overview",
    86: "Basics of Portfolio Planning and Construction",
    87: "The Behavioral Biases of Individuals",
    88: "Introduction to Risk Management",
    # Book IV — Ethical and Professional Standards
    89: "Ethics and Trust in the Investment Profession",
    90: "Code of Ethics and Standards of Professional Conduct",
    91: "Guidance for Standards I–VII",
    92: "Introduction to the Global Investment Performance Standards (GIPS)",
    93: "Ethics Application",
}

MODULES = {
    # Book I
    "1.1": "Interest Rates and Return Measurement",
    "1.2": "Time-Weighted and Money-Weighted Returns",
    "1.3": "Common Measures of Return",
    "2.1": "Discounted Cash Flow Valuation",
    "2.2": "Implied Returns and Cash Flow Additivity",
    "3.1": "Central Tendency and Dispersion",
    "3.2": "Skewness, Kurtosis, and Correlation",
    "4.1": "Probability Models, Expected Values, and Bayes' Formula",
    "5.1": "Probability Models for Portfolio Return and Risk",
    "6.1": "Lognormal Distributions and Simulation Techniques",
    "7.1": "Sampling Techniques and the Central Limit Theorem",
    "8.1": "Hypothesis Testing Basics",
    "8.2": "Types of Hypothesis Tests",
    "9.1": "Tests for Independence",
    "10.1": "Linear Regression Basics",
    "10.2": "Analysis of Variance (ANOVA) and Goodness of Fit",
    "10.3": "Predicted Values and Functional Forms of Regression",
    "11.1": "Introduction to Fintech",
    "12.1": "Breakeven, Shutdown, and Scale",
    "12.2": "Characteristics of Market Structures",
    "12.3": "Identifying Market Structures",
    "13.1": "Business Cycles",
    "14.1": "Fiscal Policy Objectives",
    "14.2": "Fiscal Policy Tools and Implementation",
    "15.1": "Central Bank Objectives and Tools",
    "15.2": "Monetary Policy Effects and Limitations",
    "16.1": "Geopolitics",
    "17.1": "International Trade",
    "18.1": "The Foreign Exchange Market",
    "18.2": "Managing Exchange Rates",
    "19.1": "Foreign Exchange Rates",
    "20.1": "Features of Corporate Issuers",
    "21.1": "Stakeholders and ESG Factors",
    "22.1": "Corporate Governance",
    "23.1": "Liquidity Measures and Management",
    "24.1": "Capital Investments and Project Measures",
    "24.2": "Capital Allocation Principles and Real Options",
    "25.1": "Weighted-Average Cost of Capital",
    "25.2": "Capital Structure Theories",
    "26.1": "Business Model Features and Types",
    # Book III
    "47.1": "Fixed-Income Instrument Features",
    "48.1": "Fixed-Income Cash Flows and Types",
    "49.1": "Fixed-Income Issuance and Trading",
    "50.1": "Fixed-Income Markets for Corporate Issuers",
    "51.1": "Fixed-Income Markets for Government Issuers",
    "52.1": "Fixed-Income Bond Valuation: Prices and Yields",
    "53.1": "Yield and Yield Spread Measures for Fixed-Rate Bonds",
    "54.1": "Yield and Yield Spread Measures for Floating-Rate Instruments",
    "55.1": "The Term Structure of Interest Rates: Spot, Par, and Forward Curves",
    "56.1": "Interest Rate Risk and Return",
    "57.1": "Yield-Based Bond Duration Measures and Properties",
    "58.1": "Yield-Based Bond Convexity and Portfolio Properties",
    "59.1": "Curve-Based and Empirical Fixed-Income Risk Measures",
    "60.1": "Credit Risk",
    "61.1": "Credit Analysis for Government Issuers",
    "62.1": "Credit Analysis for Corporate Issuers",
    "63.1": "Fixed-Income Securitization",
    "64.1": "Asset-Backed Security (ABS) Instrument and Market Features",
    "65.1": "Mortgage-Backed Security (MBS) Instrument and Market Features",
    "66.1": "Derivatives Markets",
    "67.1": "Forwards and Futures",
    "67.2": "Swaps and Options",
    "68.1": "Uses, Benefits, and Risks of Derivatives",
    "69.1": "Arbitrage, Replication, and Carrying Costs",
    "70.1": "Forward Contract Valuation",
    "71.1": "Futures Valuation",
    "72.1": "Swap Valuation",
    "73.1": "Option Valuation",
    "74.1": "Put-Call Parity",
    "75.1": "Binomial Model for Option Values",
    # Book IV
    "76.1": "Alternative Investment Structures",
    "77.1": "Performance Appraisal and Return Calculations",
    "78.1": "Private Capital",
    "79.1": "Real Estate",
    "79.2": "Infrastructure",
    "80.1": "Farmland, Timberland, and Commodities",
    "81.1": "Hedge Funds",
    "82.1": "Distributed Ledger Technology",
    "82.2": "Digital Asset Characteristics",
    "83.1": "Historical Risk and Return",
    "83.2": "Risk Aversion",
    "83.3": "Portfolio Standard Deviation",
    "83.4": "The Efficient Frontier",
    "84.1": "Systematic Risk and Beta",
    "84.2": "The CAPM and the SML",
    "85.1": "Portfolio Management Process",
    "85.2": "Asset Management and Pooled Investments",
    "86.1": "Portfolio Planning and Construction",
    "87.1": "Cognitive Errors vs. Emotional Biases",
    "87.2": "Emotional Biases",
    "88.1": "Introduction to Risk Management",
    "89.1": "Ethics and Trust",
    "90.1": "Code and Standards",
    "91.1": "Guidance for Standards I(A) and I(B)",
    "91.2": "Guidance for Standards I(C), I(D), and I(E)",
    "91.3": "Guidance for Standard II",
    "91.4": "Guidance for Standards III(A) and III(B)",
    "91.5": "Guidance for Standards III(C), III(D), and III(E)",
    "91.6": "Guidance for Standard IV",
    "91.7": "Guidance for Standard V",
    "91.8": "Guidance for Standard VI",
    "91.9": "Guidance for Standard VII",
    "92.1": "Introduction to GIPS",
    "93.1": "Ethics Application",
}

QSTART_RE = re.compile(r"^Question #\d+ of \d+\s+Question ID: (\d+)")
MOD_RE = re.compile(r"\(Module (\d+)\.(\d+)")


def main():
    # 1. Extract exact (reading_num, module_sub) per kaplan_id from /tmp/kap_clean/*.txt
    mod_by_kid = {}
    for fname in sorted(os.listdir("/tmp/kap_clean")):
        if not fname.endswith(".txt"):
            continue
        cur_kid = None
        for line in open(os.path.join("/tmp/kap_clean", fname), encoding="utf-8"):
            m = QSTART_RE.match(line.strip())
            if m:
                cur_kid = m.group(1)
                continue
            if cur_kid:
                mm = MOD_RE.search(line)
                if mm:
                    mod_by_kid[cur_kid] = (int(mm.group(1)), int(mm.group(2)))

    json_path = "/Users/volodymyrregush/Documents/CFA project for quiz/CFAStudy/Resources/questions.json"
    qs = json.load(open(json_path, encoding="utf-8"))

    with_mod = 0
    with_title = 0
    for q in qs:
        kid = q["id"].split("-")[-1]
        pair = mod_by_kid.get(kid)
        if not pair and q.get("reading", "").startswith("Module "):
            try:
                pair = (int(q["reading"].split()[1]), 1)
            except Exception:
                pair = None
        if pair:
            r_num, m_sub = pair
            code = f"{r_num}.{m_sub}"
            r_title = READINGS.get(r_num)
            m_title = MODULES.get(code)
            q["reading"] = f"Reading {r_num}: {r_title}" if r_title else f"Reading {r_num}"
            q["module"] = f"Module {code}: {m_title}" if m_title else f"Module {code}"
            with_mod += 1
            if m_title:
                with_title += 1
        else:
            q["reading"] = q.get("reading") or "General"
            q["module"] = "General"

    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(qs, f, ensure_ascii=False, indent=1)
    print(f"Enriched {len(qs)} questions: {with_mod} with exact Module X.Y ({with_title} with full Kaplan module titles).")


if __name__ == "__main__":
    main()
