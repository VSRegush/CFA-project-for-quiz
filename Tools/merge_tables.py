#!/usr/bin/env python3
"""
Enriches CFAStudy/Resources/questions.json with Markdown-style pipe tables
extracted by /tmp/extract_tables (tab-separated columns from PDFKit geometry).

Only updates questions/explanations that actually contain a multi-row table;
keeps IDs, topics, answers, and correctAnswer indices completely unchanged.
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
import parse_kaplan as pk

HEADER_RE = re.compile(r"^\d{1,2}/\d{1,2}/\d{2}, \d{1,2}:\d{2} [AP]M\b")
FOOTER_RE = re.compile(r"^https?://")
PAGE_RE = re.compile(r"^=====PAGE (\d+)=====$")
QSTART_RE = re.compile(r"^Question #(\d+) of (\d+)\s+Question ID: (\d+)")
ANS_START_RE = re.compile(r"^([ABC])\)\s*")
MODULE_RE = re.compile(r"\(Module (\d+)\.(\d+)(?:,\s*(?:LOS )?([^)]*))?\)")


def clean_tbl_lines(text):
    for raw in text.splitlines():
        line = raw.strip()
        if not line or PAGE_RE.match(line) or HEADER_RE.match(line) or FOOTER_RE.match(line):
            continue
        yield line


def split_tbl_questions(lines):
    cur = None
    for line in lines:
        m = QSTART_RE.match(line)
        if m:
            if cur:
                yield cur
            cur = {"kaplan_id": m.group(3), "lines": []}
        elif cur is not None:
            cur["lines"].append(line)
    if cur:
        yield cur


def format_with_tables(lines, fixer):
    """Formats lines into paragraphs + `| col1 | col2 |` table blocks.
    Returns (formatted_text, table_count)."""
    # First fix spaced words inside each cell (preserving tabs)
    fixed = []
    for l in lines:
        if "\t" in l:
            cells = [fixer.fix(c.strip()) for c in l.split("\t") if c.strip()]
            fixed.append("\t".join(cells) if len(cells) >= 2 else (cells[0] if cells else ""))
        else:
            fixed.append(fixer.fix(l))

    out_blocks = []
    prose_buf = []
    table_count = 0

    def flush_prose():
        nonlocal prose_buf
        if prose_buf:
            out_blocks.append(pk.reflow(prose_buf))
            prose_buf = []

    i = 0
    n = len(fixed)
    while i < n:
        if "\t" in fixed[i]:
            # Gather consecutive tabbed lines
            j = i
            while j < n and "\t" in fixed[j]:
                j += 1
            if j - i >= 2:
                flush_prose()
                rows = [r.split("\t") for r in fixed[i:j]]
                max_cols = max(len(r) for r in rows)
                table_lines = []
                for r in rows:
                    padded = r + [""] * (max_cols - len(r))
                    safe = [c.replace("|", "/") for c in padded]
                    table_lines.append("| " + " | ".join(safe) + " |")
                out_blocks.append("\n".join(table_lines))
                table_count += 1
            else:
                # Single stray tabbed line -> treat as normal prose
                prose_buf.append(fixed[i].replace("\t", " "))
            i = j
        else:
            prose_buf.append(fixed[i])
            i += 1
    flush_prose()
    return "\n\n".join(b for b in out_blocks if b), table_count


def extract_stem_and_expl(lines):
    """Splits a question's lines into stem lines (before answer A) and explanation lines."""
    # Find Explanation
    expl_idx = next(
        (i for i, l in enumerate(lines) if l == "Explanation" or l.startswith("Explanation ")),
        None,
    )
    body = lines[:expl_idx] if expl_idx is not None else lines
    expl = lines[expl_idx + 1 :] if expl_idx is not None else []

    # Strip trailing (Module X.Y, LOS Z) from explanation
    for k in range(len(expl) - 1, -1, -1):
        found = list(MODULE_RE.finditer(expl[k]))
        if found:
            mm = found[-1]
            rem = (expl[k][: mm.start()] + " " + expl[k][mm.end() :]).strip()
            expl = expl[:k] + ([rem] if rem else []) + expl[k + 1 :]
            break

    # Stem ends at the first "A)" line (or line before bare "A)")
    a_idx = next((i for i, l in enumerate(body) if re.match(r"^A\)", l)), None)
    if a_idx is None:
        return None, expl
    # If A) is bare (wrapped answer), the previous line belongs to answer A
    if body[a_idx].strip() == "A)" and a_idx > 0:
        a_idx -= 1
    stem = body[:a_idx]
    return stem, expl


def main():
    tbl_dir, json_path = sys.argv[1], sys.argv[2]
    files = sorted(f for f in os.listdir(tbl_dir) if f.endswith(".txt"))
    texts = {f: open(os.path.join(tbl_dir, f), encoding="utf-8").read() for f in files}
    fixer = pk.WordFixer("\n".join(texts.values()))

    by_kaplan_id = {}
    for f in files:
        for q in split_tbl_questions(clean_tbl_lines(texts[f])):
            if q["kaplan_id"] not in by_kaplan_id:
                by_kaplan_id[q["kaplan_id"]] = q["lines"]

    questions = json.load(open(json_path, encoding="utf-8"))
    stem_updated = 0
    expl_updated = 0
    tables_stems = 0
    tables_expls = 0
    for q in questions:
        kid = q["id"].split("-")[-1]
        raw_lines = by_kaplan_id.get(kid)
        if not raw_lines:
            continue
        stem_lines, expl_lines = extract_stem_and_expl(raw_lines)
        if stem_lines:
            new_stem, tc = format_with_tables(stem_lines, fixer)
            if new_stem:
                q["question"] = new_stem
                stem_updated += 1
                if tc > 0:
                    tables_stems += 1
        if expl_lines:
            new_expl, tc = format_with_tables(expl_lines, fixer)
            if new_expl:
                q["explanation"] = new_expl
                expl_updated += 1
                if tc > 0:
                    tables_expls += 1

    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(questions, f, ensure_ascii=False, indent=1)
    print(f"Updated {stem_updated} stems ({tables_stems} with tables) and {expl_updated} explanations ({tables_expls} with tables).")


if __name__ == "__main__":
    main()
