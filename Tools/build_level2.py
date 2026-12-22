#!/usr/bin/env python3
"""
Builds CFAStudy/Resources/questions_l2.json (and converts bundled diagram PNGs
into CFAStudy/Resources/Images/) from Kaplanlearn CFA Level II HTML exports:
  - Answer/Explanation HTML files (level2_html)
  - Vignette HTML files (level2_vignette_html)

Usage:
  python3 Tools/build_level2.py <answers_dir> <vignettes_dir> \
      --output CFAStudy/Resources/questions_l2.json \
      --images CFAStudy/Resources/Images
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import parse_kaplan_html as pkh

TOPIC_PREFIX = {
    "Quantitative Methods": "QM",
    "Economics": "ECO",
    "Corporate Issuers": "CI",
    "Financial Statement Analysis": "FSA",
    "Equity Investments": "EQ",
    "Fixed Income": "FI",
    "Derivatives": "DER",
    "Alternative Investments": "ALT",
    "Portfolio Management": "PM",
    "Ethical and Professional Standards": "ETH",
}

L2_READINGS = {
    1: "Reading 1: Basics of Multiple Regression and Underlying Assumptions",
    2: "Reading 2: Evaluating Regression Model Fit and Interpreting Model Results",
    3: "Reading 3: Model Misspecification",
    4: "Reading 4: Extensions of Multiple Regression & Time-Series Analysis",
    5: "Reading 5: Currency Exchange Rates: Understanding Equilibrium Value",
    6: "Reading 6: Economic Growth",
    7: "Reading 7: Intercorporate Investments",
    8: "Reading 8: Employee Compensation: Post-Employment and Share-Based",
    9: "Reading 9: Multinational Operations",
    10: "Reading 10: Analysis of Financial Institutions",
    11: "Reading 11: Evaluating Quality of Financial Reports",
    12: "Reading 12: Integration of Financial Statement Analysis Techniques",
    13: "Reading 13: Analysis of Dividends and Share Repurchases",
    14: "Reading 14: Environmental, Social, and Governance (ESG) Considerations",
    15: "Reading 15: Cost of Capital: Advanced Topics",
    16: "Reading 16: Corporate Restructuring",
    17: "Reading 17: Equity Valuation: Applications and Processes",
    18: "Reading 18: Discounted Dividend Valuation",
    19: "Reading 19: Free Cash Flow Valuation",
    20: "Reading 20: Market-Based Valuation: Price and Enterprise Value Multiples",
    21: "Reading 21: Residual Income Valuation",
    22: "Reading 22: Private Company Valuation",
    23: "Reading 23: The Term Structure and Interest Rate Dynamics",
    24: "Reading 24: The Arbitrage-Free Valuation Framework",
    25: "Reading 25: Valuation and Analysis of Bonds with Embedded Options",
    26: "Reading 26: Credit Analysis Models",
    27: "Reading 27: Credit Default Swaps",
    28: "Reading 28: Pricing and Valuation of Forward Commitments",
    29: "Reading 29: Valuation of Contingent Claims",
    30: "Reading 30: Introduction to Commodities and Commodity Derivatives",
    31: "Reading 31: Overview of Types of Real Estate Investment",
    32: "Reading 32: Investments in Real Estate through Publicly Traded Securities",
    33: "Reading 33: Hedge Fund Strategies",
    34: "Reading 34: Economics and Investment Markets",
    35: "Reading 35: Analysis of Active Portfolio Management",
    36: "Reading 36: Exchange-Traded Funds: Mechanics and Applications",
    37: "Reading 37: Using Multifactor Models",
    38: "Reading 38: Measuring and Managing Market Risk",
    39: "Reading 39: Backtesting and Simulation",
    40: "Reading 40: Code of Ethics and Standards of Professional Conduct",
    41: "Reading 41: Guidance for Standards I–VII",
    42: "Reading 42: Application of the Code and Standards: Level II",
}

UI_IMGS = {
    "Kaplan_logo_PNG1.png", "achieved-icon.svg", "dotted-border.svg",
    "down-arrow.svg", "failed-icon.svg", "house.svg", "kaplan-k-logo.svg",
    "kaplan_k.svg", "loading.gif", "powered_by_logo.svg", "schweserCommunity.svg",
    "arrow-cr.gif", "arrow-t.gif",
}


def topic_from_filename_and_module(filename, mod_num, text_hint=""):
    fn = filename.lower()
    if "quantitative" in fn:
        return "Quantitative Methods"
    if "financial statement" in fn:
        return "Financial Statement Analysis"
    if "equit" in fn:
        return "Equity Investments"
    if "fixed income" in fn:
        return "Fixed Income"
    if "derivative" in fn:
        return "Derivatives"
    if "alternative" in fn:
        return "Alternative Investments"
    if "portfolio" in fn:
        return "Portfolio Management"
    if "ethic" in fn:
        return "Ethical and Professional Standards"
    if "economics" in fn and "corporate" in fn:
        if mod_num is not None:
            if mod_num in (5, 6):
                return "Economics"
            if mod_num in (13, 14, 15, 16):
                return "Corporate Issuers"
        # Heuristic fallback for item-set questions without trailing Module tag
        low = text_hint.lower()
        econ_kws = (
            "exchange rate", "currency", "spot rate", "forward rate", "gdp",
            "purchasing power parity", "carry trade", "mundell", "convergence",
            "neoclassical", "endogenous", "classical growth", "central bank",
            "inflation", "tfp", "labor productivity", "capital deepening",
            "cobb-douglas", "fx ", "usd/", "eur/", "gbp/", "jpy/", "cad/",
        )
        if any(k in low for k in econ_kws):
            return "Economics"
        return "Corporate Issuers"
    return "Economics"


def convert_to_png(src_path, dst_png_path):
    dst_png_path = Path(dst_png_path)
    dst_png_path.parent.mkdir(parents=True, exist_ok=True)
    if not Path(src_path).exists():
        print(f"  WARN: image not found: {src_path}")
        return False
    subprocess.run(
        ["sips", "-s", "format", "png", str(src_path), "--out", str(dst_png_path)],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return True


def find_content_img_src(node):
    if node is None:
        return None
    for img in node.find_all(lambda n: n.tag == "img"):
        src = img.attrs.get("src", "")
        if src and os.path.basename(src) not in UI_IMGS:
            return src
    return None


def parse_vignette_files(vignettes_dir, images_out_dir):
    """Returns dict: qid_num -> (vignette_text, vignette_image_name)."""
    vig_map = {}
    vig_img_cache = {}  # src_abs -> imageName

    for html_path in sorted(glob.glob(os.path.join(vignettes_dir, "*.html"))):
        base_dir = os.path.dirname(html_path)
        with open(html_path, encoding="utf-8") as f:
            raw_html = f.read()
        dom = pkh.parse_html_dom(raw_html)
        container = dom.find_first(lambda n: n.has_class_prefix("PrintQuiz-module__questionsContainer"))
        if container is None:
            continue

        current_vig_text = ""
        current_vig_img = ""

        for ch in container.children:
            if not isinstance(ch, pkh.DOMNode):
                continue
            if ch.has_class_prefix("PrintQuiz-module__questionText"):
                current_vig_text = pkh.clean_block_text(pkh.render_children(ch))
                src = find_content_img_src(ch)
                if src:
                    abs_src = os.path.normpath(os.path.join(base_dir, src))
                    if abs_src not in vig_img_cache:
                        stem = re.sub(r"[^A-Za-z0-9_-]", "_", Path(src).stem)
                        img_name = f"L2-VIG-{stem}"
                        if convert_to_png(abs_src, os.path.join(images_out_dir, f"{img_name}.png")):
                            vig_img_cache[abs_src] = img_name
                        else:
                            vig_img_cache[abs_src] = ""
                    current_vig_img = vig_img_cache[abs_src]
                else:
                    current_vig_img = ""
            elif ch.attrs.get("data-test-id") == "quiz-print-question":
                hdr_node = ch.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionNumber"))
                id_node = ch.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionId"))
                hdr_txt = pkh.clean_block_text(pkh.render_children(hdr_node)) if hdr_node else ""
                id_txt = pkh.clean_block_text(pkh.render_children(id_node)) if id_node else ""
                m_id = re.search(r"Question\s*ID:\s*(\d+)", id_txt)
                if not m_id:
                    continue
                qid = m_id.group(1)
                if " - " in hdr_txt and current_vig_text:
                    vig_map[qid] = (current_vig_text, current_vig_img)
                elif " - " not in hdr_txt:
                    current_vig_text = ""
                    current_vig_img = ""

    return vig_map


def parse_answer_file(html_path, vig_map, images_out_dir):
    fn = os.path.basename(html_path)
    base_dir = os.path.dirname(html_path)
    source_name = Path(html_path).stem

    with open(html_path, encoding="utf-8") as f:
        raw_html = f.read()

    dom = pkh.parse_html_dom(raw_html)
    q_blocks = dom.find_all(lambda n: n.attrs.get("data-test-id") == "quiz-print-question")
    results = []

    for qb in q_blocks:
        id_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionId"))
        id_text = pkh.clean_block_text(pkh.render_children(id_node)) if id_node else ""
        m_id = re.search(r"Question\s*ID:\s*(\d+)", id_text)
        if not m_id:
            continue
        qid_num = m_id.group(1)

        qtext_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionText"))
        question_text = pkh.clean_block_text(pkh.render_children(qtext_node)) if qtext_node else ""

        opt_wrappers = qb.find_all(lambda n: n.has_class_prefix("Option-module__optionWrapper"))
        answers = []
        correct_idx = -1
        for i, ow in enumerate(opt_wrappers):
            opt_node = ow.find_first(lambda n: n.attrs.get("data-test-id") == "quiz-question-option")
            opt_text = pkh.clean_block_text(pkh.render_children(opt_node)) if opt_node else ""
            if opt_text.startswith("|") and opt_text.endswith("|") and "\n" not in opt_text:
                cells = [c.strip() for c in opt_text.strip("|").split("|") if c.strip()]
                opt_text = "  |  ".join(cells)
            elif "|" not in opt_text:
                opt_text = re.sub(r"\s*\n\s*", " ", opt_text).strip()
            opt_text = re.sub(
                r"\^\{([^}]+)\}",
                lambda m: m.group(1).translate(pkh.SUP_MAP)
                if all(c in pkh.SUP_CHARS for c in m.group(1))
                else f"^({m.group(1)})",
                opt_text,
            )
            answers.append(opt_text)

            img = ow.find_first(lambda n: n.tag == "img")
            if img and (
                img.attrs.get("alt", "").lower() == "achieved"
                or "achieved-icon" in img.attrs.get("src", "")
            ):
                correct_idx = i

        exp_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionExplanation"))
        explanation = pkh.clean_block_text(pkh.render_children(exp_node)) if exp_node else ""

        parsed_mod = None
        parsed_los = None
        while True:
            m_ref = pkh.MODULE_LOS_RE.search(explanation)
            if not m_ref:
                break
            if parsed_mod is None:
                parsed_mod = m_ref.group(1)
                parsed_los = m_ref.group(2).strip()
            explanation = explanation[:m_ref.start()].strip()

        mod_major = int(parsed_mod.split(".")[0]) if parsed_mod else None
        vignette_text, vignette_img = vig_map.get(qid_num, ("", ""))

        topic = topic_from_filename_and_module(
            fn, mod_major, text_hint=f"{vignette_text} {question_text} {explanation}"
        )
        prefix = TOPIC_PREFIX[topic]
        full_id = f"L2-{prefix}-{qid_num}"

        # Reading & Module labels
        if mod_major in L2_READINGS:
            reading = L2_READINGS[mod_major]
        elif mod_major is not None and topic == "Ethical and Professional Standards":
            reading = "Reading 40: Code of Ethics and Standards of Professional Conduct"
        else:
            reading = topic
        module_label = f"Module {parsed_mod}" if parsed_mod else ""

        # Question & Explanation diagram images
        q_img_name = ""
        q_img_src = find_content_img_src(qtext_node)
        if q_img_src:
            abs_src = os.path.normpath(os.path.join(base_dir, q_img_src))
            q_img_name = full_id
            if not convert_to_png(abs_src, os.path.join(images_out_dir, f"{q_img_name}.png")):
                q_img_name = ""

        exp_img_name = ""
        exp_img_src = find_content_img_src(exp_node)
        if exp_img_src:
            abs_src = os.path.normpath(os.path.join(base_dir, exp_img_src))
            exp_img_name = f"L2-EXP-{qid_num}"
            if not convert_to_png(abs_src, os.path.join(images_out_dir, f"{exp_img_name}.png")):
                exp_img_name = ""

        rec = {
            "id": full_id,
            "level": 2,
            "topic": topic,
            "reading": reading,
            "module": module_label,
            "los": parsed_los or "",
            "question": question_text,
            "answers": answers,
            "correctAnswer": correct_idx,
            "explanation": explanation,
            "difficulty": "Medium",
            "source": source_name,
        }
        if vignette_text:
            rec["vignette"] = vignette_text
        if q_img_name:
            rec["imageName"] = q_img_name
        if vignette_img:
            rec["vignetteImageName"] = vignette_img
        if exp_img_name:
            rec["explanationImageName"] = exp_img_name

        results.append(rec)

    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("answers_dir")
    ap.add_argument("vignettes_dir")
    ap.add_argument("--output", required=True)
    ap.add_argument("--images", required=True)
    args = ap.parse_args()

    vig_map = parse_vignette_files(args.vignettes_dir, args.images)
    print(f"Loaded {len(vig_map)} question->vignette mappings.")

    all_records = []
    seen_ids = set()
    for p in sorted(glob.glob(os.path.join(args.answers_dir, "*.html"))):
        recs = parse_answer_file(p, vig_map, args.images)
        for r in recs:
            if r["id"] not in seen_ids:
                seen_ids.add(r["id"])
                all_records.append(r)

    # Sort cleanly by topic, then reading, then ID
    all_records.sort(key=lambda r: (r["topic"], r["reading"], r["id"]))

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(all_records, f, indent=2, ensure_ascii=False)

    print(f"\nWrote {len(all_records)} Level II questions to {args.output}:")
    counts = Counter(r["topic"] for r in all_records)
    vig_counts = Counter(r["topic"] for r in all_records if r.get("vignette"))
    for t in sorted(counts):
        print(f"  {t:38s}: {counts[t]:4d} total ({vig_counts[t]:3d} with vignette)")


if __name__ == "__main__":
    main()
