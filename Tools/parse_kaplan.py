#!/usr/bin/env python3
"""
Converts the text produced by Tools/extract_pdfs.js into questions.json
(the format the CFA Study app imports).

Usage:
  python3 Tools/parse_kaplan.py <folder-with-txt-files> <output questions.json>

Every answer line in the input is tagged like  "§17|OK§ B) owners but not lenders."
where 17 is the id of the icon next to it and OK / X tells whether the icon is
the green check-mark (correct) or the red cross (incorrect).
"""
import json
import os
import re
import sys
from collections import Counter, OrderedDict

# --------------------------------------------------------------------------
# Topics. Kaplan numbers its modules sequentially through the whole Level I
# curriculum, so the module number identifies the topic reliably.
# --------------------------------------------------------------------------
TOPIC_RANGES = [
    (1, 11, "Quantitative Methods"),
    (12, 19, "Economics"),
    (20, 26, "Corporate Issuers"),
    (27, 38, "Financial Statement Analysis"),
    (39, 46, "Equity Investments"),
    (47, 65, "Fixed Income"),
    (66, 75, "Derivatives"),
    (76, 82, "Alternative Investments"),
    (83, 88, "Portfolio Management"),
    (89, 93, "Ethical and Professional Standards"),
]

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


def topic_from_filename(name):
    n = name.lower()
    for key, topic in [
        ("ethic", "Ethical and Professional Standards"),
        ("quant", "Quantitative Methods"),
        ("econom", "Economics"),
        ("corporate", "Corporate Issuers"),
        ("financial statement", "Financial Statement Analysis"),
        ("equity", "Equity Investments"),
        ("fixed income", "Fixed Income"),
    ]:
        if key in n:
            return topic
    return None


def topic_from_module(module):
    if module is None:
        return None
    for lo, hi, t in TOPIC_RANGES:
        if lo <= module <= hi:
            return t
    return None


# --------------------------------------------------------------------------
# Repairing words that the PDF splits into pieces, e.g. "most l i k el y".
# --------------------------------------------------------------------------
SHORT_OK = set(
    "a i an as at be by do go he if in is it me my no of on or so to up us we am "
    "vs pv fv cf".split()
)

TOKEN_RE = re.compile(r"^([^A-Za-z]*)([A-Za-z]+)(.*)$")


class WordFixer:
    def __init__(self, all_text):
        # "known" = words that appear normally in the Kaplan text itself
        counts = Counter(w.lower() for w in re.findall(r"(?<![A-Za-z])[A-Za-z]{3,}(?![A-Za-z])", all_text))
        self.known = {w for w, c in counts.items() if c >= 3} | SHORT_OK
        # "valid" = known words + system dictionary (used to validate joins)
        self.valid = set(self.known)
        if os.path.exists("/usr/share/dict/words"):
            with open("/usr/share/dict/words", encoding="utf-8", errors="ignore") as f:
                self.valid |= {w.strip().lower() for w in f if len(w.strip()) >= 3}

    def fragment(self, tok):
        m = TOKEN_RE.match(tok)
        if not m:
            return False
        raw_w = m.group(2)
        if len(raw_w) == 1 and raw_w.isupper():
            return False  # single-letter variable (Stock R, Firm A, etc.), not a broken word
        w = raw_w.lower()
        if m.group(3) and m.group(3)[0] == "'":  # e.g. company's
            return False
        if w in self.known:
            return False
        # rare but real dictionary words (walk, top, bund...) are not fragments
        return len(w) <= 2 or w not in self.valid

    def fix(self, line):
        tokens = line.split(" ")
        if len(tokens) < 2 or not any(self.fragment(t) for t in tokens):
            return line
        n = len(tokens)
        INF = 10**9
        best = [INF] * (n + 1)
        choice = [0] * (n + 1)
        best[0] = 0
        for i in range(n):
            if best[i] == INF:
                continue
            if best[i] + 1 < best[i + 1]:
                best[i + 1], choice[i + 1] = best[i] + 1, i
            joined, has_frag = "", False
            for j in range(i, min(n, i + 16)):
                m = TOKEN_RE.match(tokens[j])
                if not m or (j > i and m.group(1)):
                    break
                joined += m.group(2)
                has_frag = has_frag or self.fragment(tokens[j])
                if j > i and has_frag and joined.lower() in self.valid:
                    if best[i] + 1 < best[j + 1]:
                        best[j + 1], choice[j + 1] = best[i] + 1, i
                if m.group(3):  # punctuation / hyphen ends the word
                    break
        out, k = [], n
        while k > 0:
            i = choice[k]
            if k - i == 1:
                out.append(tokens[i])
            else:
                parts = [TOKEN_RE.match(t).groups() for t in tokens[i:k]]
                out.append(parts[0][0] + "".join(p[1] for p in parts) + parts[-1][2])
            k = i
        return " ".join(reversed(out))


# --------------------------------------------------------------------------
# Parsing
# --------------------------------------------------------------------------
HEADER_RE = re.compile(r"^\d{1,2}/\d{1,2}/\d{2}, \d{1,2}:\d{2} [AP]M\b")
FOOTER_RE = re.compile(r"^https?://")
PAGE_RE = re.compile(r"^=====PAGE (\d+)=====$")
QSTART_RE = re.compile(r"^Question #(\d+) of (\d+)\s+Question ID: (\d+)")
TAG_RE = re.compile(r"^§(\d+)\|(OK|X)§ ?(.*)$")
LABEL_RE = re.compile(r"^([ABC])\)\s*")
MODULE_RE = re.compile(r"\(Module (\d+)\.(\d+)(?:,\s*(?:LOS )?([^)]*))?\)")


def clean_lines(text):
    page = 0
    for raw in text.splitlines():
        line = raw.strip()
        m = PAGE_RE.match(line)
        if m:
            page = int(m.group(1))
            continue
        if not line or HEADER_RE.match(line) or FOOTER_RE.match(line):
            continue
        yield page, line


def split_questions(lines):
    current = None
    for page, line in lines:
        m = QSTART_RE.match(line)
        if m:
            if current:
                yield current
            current = {"kaplan_id": m.group(3), "page": page, "lines": []}
        elif current is not None:
            current["lines"].append(line)
    if current:
        yield current


def join_lines(lines):
    text = ""
    for l in lines:
        if not text:
            text = l
        elif re.search(r"[A-Za-z]-$", text):
            text += l  # word wrapped after a hyphen, e.g. "short-" + "term"
        else:
            text += " " + l
    return re.sub(r"\s+", " ", text).strip()


def reflow(lines):
    """Joins visually wrapped lines into paragraphs (lines are ~90 chars wide)."""
    paras, cur = [], []
    for l in lines:
        cur.append(l)
        if len(l) < 70 or l.endswith(":"):
            paras.append(join_lines(cur))
            cur = []
    if cur:
        paras.append(join_lines(cur))
    return "\n".join(p for p in paras if p)


def parse_question(q, fixer):
    all_lines = q["lines"]
    # 1. Split at "Explanation" first so untagged wrapped answer lines don't end answer parsing.
    expl_idx = next(
        (i for i, l in enumerate(all_lines) if l == "Explanation" or l.startswith("Explanation ")),
        None,
    )
    if expl_idx is None:
        return None, "no explanation"
    body = all_lines[:expl_idx]
    expl = [fixer.fix(l) for l in all_lines[expl_idx + 1 :]]

    # 2. Locate the 3 icon-tagged answer groups inside `body`.
    groups = OrderedDict()
    line_gid = [None] * len(body)
    for idx, line in enumerate(body):
        m = TAG_RE.match(line)
        if m:
            gid, mark, txt = m.groups()
            line_gid[idx] = gid
            groups.setdefault(gid, {"mark": mark, "indices": [], "texts": {}})
            groups[gid]["indices"].append(idx)
            groups[gid]["texts"][idx] = txt

    if len(groups) != 3:
        return None, f"found {len(groups)} answers"

    # 3. Attach untagged lines of 3-line wrapped answers (top/bottom lines >13pt from icon).
    gid_list = list(groups.keys())
    claimed = {i for i, g in enumerate(line_gid) if g is not None}

    def starts_wrapped_middle(g):
        first_txt = g["texts"][g["indices"][0]]
        m = LABEL_RE.match(first_txt)
        if not m:
            return False
        after = first_txt[m.end() :].lstrip()
        # e.g. "A) response to changes..." (lowercase continuation) or bare "A)"
        return not after or (after[0].islower())

    for gid in gid_list:
        g = groups[gid]
        first_i = g["indices"][0]
        if first_i > 0 and (first_i - 1) not in claimed and starts_wrapped_middle(g):
            prev_line = body[first_i - 1]
            if not prev_line.endswith((":", "?")):
                g["indices"].insert(0, first_i - 1)
                g["texts"][first_i - 1] = prev_line
                claimed.add(first_i - 1)

    first_ans_idx = min(groups[gid_list[0]]["indices"])
    # Any remaining untagged line after the first answer belongs to the preceding answer group.
    cur_gid = gid_list[0]
    for i in range(first_ans_idx, len(body)):
        if line_gid[i] is not None:
            cur_gid = line_gid[i]
        elif i not in claimed:
            groups[cur_gid]["indices"].append(i)
            groups[cur_gid]["texts"][i] = body[i]
            claimed.add(i)

    stem = [body[i] for i in range(first_ans_idx)]

    answers, marks = [], []
    for g in groups.values():
        cleaned = []
        for idx in sorted(g["indices"]):
            l = g["texts"][idx]
            l = LABEL_RE.sub("", l, count=1) if LABEL_RE.match(l) else l
            if l:
                cleaned.append(fixer.fix(l))
        answers.append(join_lines(cleaned))
        marks.append(g["mark"])
    if marks.count("OK") != 1:
        return None, f"marks {marks}"
    if any(not a for a in answers):
        return None, "empty answer"

    module = los = None
    for k in range(len(expl) - 1, -1, -1):
        found = list(MODULE_RE.finditer(expl[k]))
        if found:
            mm = found[-1]
            module = int(mm.group(1))
            los = (mm.group(3) or "").strip() or None
            remainder = (expl[k][: mm.start()] + " " + expl[k][mm.end():]).strip()
            expl = expl[:k] + ([remainder] if remainder else []) + expl[k + 1 :]
            break

    stem_text = reflow([fixer.fix(l) for l in stem])
    if not stem_text:
        return None, "empty stem"
    return {
        "kaplan_id": q["kaplan_id"],
        "module": module,
        "los": los,
        "question": stem_text,
        "answers": answers,
        "correctAnswer": marks.index("OK"),
        "explanation": reflow(expl),
        "page": q["page"],
    }, None


def main():
    folder, out_path = sys.argv[1], sys.argv[2]
    files = sorted(f for f in os.listdir(folder) if f.endswith(".txt"))
    texts = {f: open(os.path.join(folder, f), encoding="utf-8").read() for f in files}
    fixer = WordFixer("\n".join(texts.values()))

    questions, seen = [], set()
    per_topic, problems = Counter(), Counter()
    for f in files:
        file_topic = topic_from_filename(f)
        ok = bad = dup = 0
        for q in split_questions(clean_lines(texts[f])):
            parsed, err = parse_question(q, fixer)
            if not parsed:
                bad += 1
                problems[err] += 1
                print(f"  skip {f} ID {q['kaplan_id']} p{q['page']}: {err}", file=sys.stderr)
                continue
            if parsed["kaplan_id"] in seen:
                dup += 1
                continue
            seen.add(parsed["kaplan_id"])
            topic = topic_from_module(parsed["module"]) or file_topic or "Portfolio Management"
            per_topic[topic] += 1
            module = parsed["module"]
            questions.append(
                {
                    "id": f"{TOPIC_PREFIX[topic]}-{parsed['kaplan_id']}",
                    "topic": topic,
                    "reading": f"Module {module}" if module else "",
                    "los": parsed["los"] or "",
                    "question": parsed["question"],
                    "answers": parsed["answers"],
                    "correctAnswer": parsed["correctAnswer"],
                    "explanation": parsed["explanation"],
                    "difficulty": "Medium",
                    "source": f"{f[:-4]}, p. {parsed['page']}",
                }
            )
            ok += 1
        print(f"{f}: {ok} ok, {bad} skipped, {dup} duplicates", file=sys.stderr)

    questions.sort(key=lambda q: (q["topic"], q["reading"], q["id"]))
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(questions, f, ensure_ascii=False, indent=1)
    print(f"\nTotal: {len(questions)} questions -> {out_path}", file=sys.stderr)
    for t, c in sorted(per_topic.items()):
        print(f"  {t}: {c}", file=sys.stderr)
    if problems:
        print(f"Problems: {dict(problems)}", file=sys.stderr)


if __name__ == "__main__":
    main()
