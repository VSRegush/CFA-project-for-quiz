#!/usr/bin/env python3
"""
Parses Kaplanlearn saved Quiz Print HTML files into CFAStudy question records
with clean MathML -> stacked fraction (⟦num⁄den⟧) / superscript (^{exp}) /
Unicode subscript conversion and HTML <table> -> pipe-delimited table conversion.

Usage:
  python3 Tools/parse_kaplan_html.py <html1> [html2 ...] --update <questions.json>
"""
import argparse
import html as html_lib
import json
import re
import sys
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path

# Unicode superscript / subscript tables
SUP_MAP = str.maketrans({
    "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
    "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    "+": "⁺", "-": "⁻", "−": "⁻", "–": "⁻", "=": "⁼",
    "(": "⁽", ")": "⁾", " ": " ",
    "n": "ⁿ", "i": "ⁱ", "x": "ˣ", "t": "ᵗ", "k": "ᵏ",
    "R": "ᴿ", "T": "ᵀ", "N": "ᴺ",
})

SUB_MAP = str.maketrans({
    "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
    "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    "+": "₊", "-": "₋", "−": "₋", "–": "₋", "=": "₌",
    "(": "₍", ")": "₎", ",": ",",
    "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ",
    "k": "ₖ", "l": "ₗ", "m": "ₘ", "n": "ₙ", "o": "ₒ",
    "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ",
    "v": "ᵥ", "x": "ₓ",
})

SUP_CHARS = set("0123456789+-−–=() nixtkRTN")
SUB_CHARS = set("0123456789+-−–=(),aehijklmnoprstuvx")

VOID_TAGS = {
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
}


class DOMNode:
    __slots__ = ("tag", "attrs", "children", "text")

    def __init__(self, tag, attrs=None, text=""):
        self.tag = tag
        self.attrs = attrs or {}
        self.children = []
        self.text = text

    def classes(self):
        return self.attrs.get("class", "").split()

    def has_class_prefix(self, prefix):
        return any(c.startswith(prefix) for c in self.classes())

    def find_all(self, predicate):
        out = []
        if predicate(self):
            out.append(self)
        for ch in self.children:
            if isinstance(ch, DOMNode):
                out.extend(ch.find_all(predicate))
        return out

    def find_first(self, predicate):
        if predicate(self):
            return self
        for ch in self.children:
            if isinstance(ch, DOMNode):
                found = ch.find_first(predicate)
                if found is not None:
                    return found
        return None


class MiniDOMBuilder(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = DOMNode("document")
        self.stack = [self.root]
        self._skip_depth = 0

    def handle_starttag(self, tag, attrs):
        tag = tag.lower()
        attr_dict = {k.lower(): (v if v is not None else "") for k, v in attrs}
        node = DOMNode(tag, attr_dict)
        self.stack[-1].children.append(node)
        if tag not in VOID_TAGS:
            self.stack.append(node)

    def handle_startendtag(self, tag, attrs):
        tag = tag.lower()
        attr_dict = {k.lower(): (v if v is not None else "") for k, v in attrs}
        node = DOMNode(tag, attr_dict)
        self.stack[-1].children.append(node)

    def handle_endtag(self, tag):
        tag = tag.lower()
        if tag in VOID_TAGS:
            return
        # Pop back to matching open tag if present in stack
        for i in range(len(self.stack) - 1, 0, -1):
            if self.stack[i].tag == tag:
                del self.stack[i:]
                return

    def handle_data(self, data):
        if data:
            self.stack[-1].children.append(data)


def parse_html_dom(html_text):
    builder = MiniDOMBuilder()
    builder.feed(html_text)
    builder.close()
    return builder.root


# --------------------------------------------------------------------------
# MathML -> CFAStudy text converter
# --------------------------------------------------------------------------

def format_sup(text, inside_frac=False):
    t = text.strip()
    if not t:
        return ""
    # Use crisp Unicode superscripts when representable cleanly
    if all(ch in SUP_CHARS for ch in t) and (len(t) <= 4 or inside_frac):
        return t.translate(SUP_MAP)
    if inside_frac:
        return f"^{t}" if len(t) == 1 else f"^({t})"
    return f"^{{{t}}}"


def format_sub(text):
    t = re.sub(r",\s+", ",", text.strip())
    if not t:
        return ""
    if all(ch in SUB_CHARS for ch in t):
        return t.translate(SUB_MAP)
    return f"_{t}"


def normalize_math_op(op):
    op = op.strip()
    if op == "-":
        return "−"
    if op == "*":
        return "×"
    if op in ("\u2061", "\u2062", "\u2063", "\u2064"):  # invisible function/times
        return ""
    return op


def needs_op_spaces(op):
    return op in {"=", "+", "−", "–", "×", "÷", "<", ">", "≤", "≥", "≠", "≈", "±", "→", "⇒"}


def mml_to_text(el, inside_frac=False):
    tag = el.tag.split("}")[-1]

    if tag in ("mn", "mi", "mtext"):
        return (el.text or "").replace("\u00a0", " ")

    if tag == "mspace":
        return " "

    if tag == "mo":
        op = normalize_math_op(el.text or "")
        return op

    if tag in ("math", "mrow", "mstyle", "mpadded", "mphantom", "semantics"):
        if tag == "mphantom":
            return ""
        if tag == "semantics":
            # Render only the first child (presentation MathML)
            return mml_to_text(el[0], inside_frac=inside_frac) if len(el) else ""
        parts = []
        for idx, ch in enumerate(el):
            ch_tag = ch.tag.split("}")[-1]
            s = mml_to_text(ch, inside_frac=inside_frac)
            if not s:
                continue
            if ch_tag == "mo":
                op = s.strip()
                if op in {",", ";", ":"}:
                    parts.append(op + " ")
                elif op in {"(", "[", "{", "|"}:
                    parts.append(op)
                elif op in {")", "]", "}", "%", "!"}:
                    parts.append(op)
                elif needs_op_spaces(op):
                    # Detect unary minus at start or after '(' / '[' / '=' / ',' / operator
                    prev = "".join(parts).rstrip()
                    if op in {"−", "–", "+", "±"} and (
                        not prev or prev[-1] in "([{=,<>≤≥≠≈+−–×÷"
                    ):
                        parts.append(op)
                    else:
                        parts.append(f" {op} ")
                else:
                    parts.append(op)
            else:
                parts.append(s)
        out = "".join(parts)
        return out

    if tag == "mfenced":
        open_ch = el.attrib.get("open", "(")
        close_ch = el.attrib.get("close", ")")
        seps = el.attrib.get("separators", ",")
        items = [mml_to_text(ch, inside_frac=inside_frac) for ch in el]
        joined = ""
        for i, item in enumerate(items):
            if i > 0:
                sep = seps[min(i - 1, len(seps) - 1)] if seps else ""
                joined += (sep + " ") if sep.strip() else " "
            joined += item
        return f"{open_ch}{joined}{close_ch}"

    if tag == "mfrac":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        num = mml_to_text(el[0], inside_frac=True).strip()
        den = mml_to_text(el[1], inside_frac=True).strip()
        if inside_frac or "⟦" in num or "⟦" in den or "\n" in num or "\n" in den:
            # Inline nested fraction cleanly
            num_s = f"({num})" if (" " in num and not (num.startswith("(") and num.endswith(")"))) else num
            den_s = f"({den})" if (" " in den and not (den.startswith("(") and den.endswith(")"))) else den
            return f"{num_s} / {den_s}"
        return f"⟦{num}⁄{den}⟧"

    if tag == "msup":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        exp = mml_to_text(el[1], inside_frac=True).strip()
        if not base:
            return exp
        return f"{base}{format_sup(exp, inside_frac=inside_frac)}"

    if tag == "msub":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        sub = mml_to_text(el[1], inside_frac=inside_frac).strip()
        if not base:
            return sub
        return f"{base}{format_sub(sub)}"

    if tag == "msubsup":
        if len(el) < 3:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        sub = mml_to_text(el[1], inside_frac=inside_frac).strip()
        sup = mml_to_text(el[2], inside_frac=True).strip()
        if not base:
            return f"{sub}{sup}"
        return f"{base}{format_sub(sub)}{format_sup(sup, inside_frac=inside_frac)}"

    if tag == "msqrt":
        inner = "".join(mml_to_text(c, inside_frac=inside_frac) for c in el).strip()
        if re.fullmatch(r"[A-Za-z0-9.,%]+", inner):
            return f"√{inner}"
        return f"√({inner})"

    if tag == "mroot":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        idx = mml_to_text(el[1], inside_frac=inside_frac).strip()
        idx_sup = format_sup(idx, inside_frac=True)
        if re.fullmatch(r"[A-Za-z0-9.,%]+", base):
            return f"{idx_sup}√{base}"
        return f"{idx_sup}√({base})"

    if tag == "mover":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        over = mml_to_text(el[1], inside_frac=inside_frac).strip()
        if over in {"¯", "\u00af", "\u203e", "_", "-", "−", "–", "\u02c9"}:
            # Put combining macron on the first letter (e.g. X̄_H or X̄)
            if base:
                return base[0] + "\u0304" + base[1:]
            return base
        if over in {"^", "\u02c6", "\u005e"}:
            if base:
                return base[0] + "\u0302" + base[1:]
            return base
        return base

    if tag == "munder":
        if len(el) < 2:
            return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)
        base = mml_to_text(el[0], inside_frac=inside_frac).strip()
        under = mml_to_text(el[1], inside_frac=inside_frac).strip()
        return f"{base}({under})" if under else base

    if tag == "mtable":
        rows = []
        for mtr in el:
            r_tag = mtr.tag.split("}")[-1]
            if r_tag == "mtr":
                cells = [mml_to_text(mtd, inside_frac=inside_frac).strip() for mtd in mtr]
                row_str = " ".join(c for c in cells if c)
                if row_str:
                    rows.append(row_str)
        return "\n".join(rows)

    if tag in ("mtr", "mtd"):
        return mml_to_text(el[0], inside_frac=inside_frac) if len(el) == 1 else "".join(
            f" {mml_to_text(c, inside_frac=inside_frac)} "
            if c.tag.split("}")[-1] == "mo" and needs_op_spaces(normalize_math_op(c.text or ""))
            else mml_to_text(c, inside_frac=inside_frac)
            for c in el
        )

    return "".join(mml_to_text(c, inside_frac=inside_frac) for c in el)


def convert_mathml_string(raw_mathml):
    xml_str = html_lib.unescape(raw_mathml)
    root = ET.fromstring(xml_str)
    text = mml_to_text(root)
    # Clean up spacing artifacts inside math
    text = re.sub(r"[ \t]{2,}", " ", text)
    text = re.sub(r" \n ?", "\n", text)
    text = re.sub(r"\( ", "(", text)
    text = re.sub(r" \)", ")", text)
    text = re.sub(r"\[ ", "[", text)
    text = re.sub(r" \]", "]", text)
    text = re.sub(r" ,", ",", text)
    text = re.sub(r"(\d), (\d{3})\b", r"\1,\2", text)  # fix 500, 000 -> 500,000
    text = re.sub(r"\$ (\d)", r"$\1", text)
    return text.strip()


# --------------------------------------------------------------------------
# HTML DOM -> CFAStudy text converter
# --------------------------------------------------------------------------

def table_to_pipe_markdown(table_node):
    """Converts an HTML <table> (including colspan/rowspan) into pipe-delimited rows."""
    tr_nodes = table_node.find_all(lambda n: n.tag == "tr")
    grid = []  # list of lists of strings
    occupied = {}  # (r, c) -> text

    for r_idx, tr in enumerate(tr_nodes):
        c_idx = 0
        cells = [ch for ch in tr.children if isinstance(ch, DOMNode) and ch.tag in ("th", "td")]
        for cell in cells:
            while (r_idx, c_idx) in occupied:
                c_idx += 1
            text = render_inline_children(cell).strip()
            text = re.sub(r"\s*\n\s*", " ", text)
            text = re.sub(r"[ \t]{2,}", " ", text)
            text = text.replace("|", "/")
            try:
                colspan = max(1, int(cell.attrs.get("colspan", "1")))
            except ValueError:
                colspan = 1
            try:
                rowspan = max(1, int(cell.attrs.get("rowspan", "1")))
            except ValueError:
                rowspan = 1
            for dr in range(rowspan):
                for dc in range(colspan):
                    # Put text in top-left cell; leave spanned duplicates blank for colspan,
                    # repeat label for rowspan if helpful (or blank for visual cleanliness).
                    val = text if (dr == 0 and dc == 0) else ""
                    occupied[(r_idx + dr, c_idx + dc)] = val
            c_idx += colspan

    if not occupied:
        return ""

    max_r = max(r for r, _ in occupied) + 1
    max_c = max(c for _, c in occupied) + 1

    lines = []
    for r in range(max_r):
        row = [occupied.get((r, c), "") for c in range(max_c)]
        # Skip completely empty rows
        if all(not cell.strip() for cell in row):
            continue
        lines.append("| " + " | ".join(row) + " |")
    return "\n".join(lines)


def render_inline_children(node):
    parts = []
    for ch in node.children:
        if isinstance(ch, str):
            parts.append(ch)
        else:
            parts.append(render_node(ch, inline_only=True))
    return "".join(parts)


def render_node(node, inline_only=False):
    if isinstance(node, str):
        return node

    tag = node.tag
    cls = node.classes()

    # Ignore scripts, styles, MathJax preview duplicates
    if tag in ("script", "style", "noscript"):
        return ""
    if "MathJax_Preview" in cls:
        return ""

    # MathJax element: extract exact MathML from data-mathml attribute
    if "data-mathml" in node.attrs:
        return convert_mathml_string(node.attrs["data-mathml"])

    if tag == "br":
        return "\n"

    if tag == "sup":
        inner = render_inline_children(node).strip()
        return format_sup(inner, inside_frac=False)

    if tag == "sub":
        inner = render_inline_children(node).strip()
        return format_sub(inner)

    if tag == "table":
        tbl = table_to_pipe_markdown(node)
        return f"\n\n{tbl}\n\n" if tbl else ""

    if tag == "ul":
        items = []
        for ch in node.children:
            if isinstance(ch, DOMNode) and ch.tag == "li":
                item_txt = clean_block_text(render_children(ch))
                if item_txt:
                    items.append(f"• {item_txt}")
        return ("\n" + "\n".join(items) + "\n") if items else ""

    if tag == "ol":
        items = []
        idx = 1
        for ch in node.children:
            if isinstance(ch, DOMNode) and ch.tag == "li":
                item_txt = clean_block_text(render_children(ch))
                if item_txt:
                    items.append(f"{idx}. {item_txt}")
                    idx += 1
        return ("\n" + "\n".join(items) + "\n") if items else ""

    if tag in ("p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"):
        inner = render_children(node)
        if inline_only:
            return inner
        if not inner.strip():
            return ""
        return f"\n\n{inner.strip()}\n\n"

    if tag == "img":
        return ""

    # Inline formatting tags (em, strong, b, i, u, span, a, font, etc.)
    return render_children(node)


def render_children(node):
    parts = []
    for ch in node.children:
        if isinstance(ch, str):
            parts.append(ch)
        else:
            parts.append(render_node(ch))
    return "".join(parts)


def clean_block_text(text):
    text = text.replace("\u00a0", " ")
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    # Collapse horizontal whitespace per line
    lines = []
    for line in text.split("\n"):
        if line.strip().startswith("|") and line.strip().endswith("|"):
            lines.append(line.strip())
        else:
            cleaned = re.sub(r"[ \t]+", " ", line).strip()
            lines.append(cleaned)
    text = "\n".join(lines)
    # Collapse 3+ newlines to 2
    text = re.sub(r"\n{3,}", "\n\n", text)
    # Single newline between consecutive list items
    text = re.sub(r"(\n(?:• |\d+\. )[^\n]+)\n\n((?:• |\d+\. ))", r"\1\n\2", text)
    return text.strip()


MODULE_LOS_RE = re.compile(
    r"\s*\((?:(?:Study Session|Reading)\s+\d+,\s*)?Module\s+(\d+(?:\.\d+)?),\s*LOS\s+([^\n)]+)\)\s*$",
    re.IGNORECASE,
)


def parse_quiz_html(html_path):
    with open(html_path, encoding="utf-8") as f:
        raw_html = f.read()

    dom = parse_html_dom(raw_html)
    q_blocks = dom.find_all(lambda n: n.attrs.get("data-test-id") == "quiz-print-question")
    results = []

    for qb in q_blocks:
        # Question ID
        id_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionId"))
        id_text = clean_block_text(render_children(id_node)) if id_node else ""
        m_id = re.search(r"Question\s*ID:\s*(\d+)", id_text)
        if not m_id:
            continue
        qid_num = m_id.group(1)

        # Question stem
        qtext_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionText"))
        question_text = clean_block_text(render_children(qtext_node)) if qtext_node else ""

        # Options
        opt_wrappers = qb.find_all(lambda n: n.has_class_prefix("Option-module__optionWrapper"))
        answers = []
        correct_idx = -1
        for i, ow in enumerate(opt_wrappers):
            opt_node = ow.find_first(lambda n: n.attrs.get("data-test-id") == "quiz-question-option")
            opt_text = clean_block_text(render_children(opt_node)) if opt_node else ""
            # Flatten single-row tables in answer choices (answerRow uses plain SelectableText)
            if opt_text.startswith("|") and opt_text.endswith("|") and "\n" not in opt_text:
                cells = [c.strip() for c in opt_text.strip("|").split("|") if c.strip()]
                opt_text = "  |  ".join(cells)
            elif "|" not in opt_text:
                opt_text = re.sub(r"\s*\n\s*", " ", opt_text).strip()
            # Convert any ^{...} in answer choices to Unicode superscripts (answerRow doesn't parse ^{...})
            opt_text = re.sub(
                r"\^\{([^}]+)\}",
                lambda m: m.group(1).translate(SUP_MAP) if all(c in SUP_CHARS for c in m.group(1)) else f"^({m.group(1)})",
                opt_text,
            )
            answers.append(opt_text)

            img = ow.find_first(lambda n: n.tag == "img")
            if img and (
                img.attrs.get("alt", "").lower() == "achieved"
                or "achieved-icon" in img.attrs.get("src", "")
            ):
                correct_idx = i

        # Explanation
        exp_node = qb.find_first(lambda n: n.has_class_prefix("QuestionItem-module__questionExplanation"))
        explanation = clean_block_text(render_children(exp_node)) if exp_node else ""

        # Extract & strip trailing (Module X.Y, LOS ...) references from explanation
        parsed_mod = None
        parsed_los = None
        while True:
            m_ref = MODULE_LOS_RE.search(explanation)
            if not m_ref:
                break
            if parsed_mod is None:
                parsed_mod = m_ref.group(1)
                parsed_los = m_ref.group(2).strip()
            explanation = explanation[:m_ref.start()].strip()

        results.append({
            "qid_num": qid_num,
            "question": question_text,
            "answers": answers,
            "correctAnswer": correct_idx,
            "explanation": explanation,
            "parsed_module_num": parsed_mod,
            "parsed_los": parsed_los,
        })

    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("html_files", nargs="+", help="Kaplanlearn Quiz Print HTML files")
    ap.add_argument("--update", help="Path to existing questions.json to update in-place")
    ap.add_argument("--dump", help="Optional path to dump parsed JSON for inspection")
    args = ap.parse_args()

    parsed_by_num = {}
    for p in args.html_files:
        items = parse_quiz_html(p)
        print(f"Parsed {len(items)} questions from {Path(p).name}")
        for it in items:
            parsed_by_num[it["qid_num"]] = it

    print(f"Total unique parsed questions: {len(parsed_by_num)}")

    if args.dump:
        with open(args.dump, "w", encoding="utf-8") as f:
            json.dump(list(parsed_by_num.values()), f, indent=2, ensure_ascii=False)

    if args.update:
        json_path = Path(args.update)
        with open(json_path, encoding="utf-8") as f:
            questions = json.load(f)

        updated = 0
        skipped_no_answer = 0
        updated_by_topic = {}
        answer_changes = []
        for q in questions:
            num = q["id"].split("-", 1)[-1]
            if num not in parsed_by_num:
                continue
            new = parsed_by_num[num]
            if new["correctAnswer"] not in range(len(new["answers"])) or len(new["answers"]) < 2:
                skipped_no_answer += 1
                continue
            if new["correctAnswer"] != q.get("correctAnswer"):
                answer_changes.append((q["id"], q.get("correctAnswer"), new["correctAnswer"]))
            q["question"] = new["question"]
            q["answers"] = new["answers"]
            q["correctAnswer"] = new["correctAnswer"]
            if new["explanation"]:
                q["explanation"] = new["explanation"]
            if new["parsed_los"] and not q.get("los"):
                q["los"] = new["parsed_los"]
            updated += 1
            t = q.get("topic", "Unknown")
            updated_by_topic[t] = updated_by_topic.get(t, 0) + 1

        print(f"Updated {updated} questions in {json_path} (skipped {skipped_no_answer} without answers):")
        for t, cnt in sorted(updated_by_topic.items()):
            print(f"  {t}: {cnt}")
        if answer_changes:
            print(f"Note: {len(answer_changes)} questions had different correctAnswer index (shuffled choice order).")

        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(questions, f, indent=2, ensure_ascii=False)


if __name__ == "__main__":
    main()
