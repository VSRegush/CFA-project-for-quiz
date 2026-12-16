import Foundation
import PDFKit
import AppKit

// Extracts clean text from Kaplan PDFs preserving:
//   1. True visual reading order (sorted top-to-bottom, left-to-right)
//   2. Tab-separated table columns (column gap > 6pt)
//   3. Real Unicode superscripts (0.8², ]¹ᐟ², %²) and numeric subscripts (CF₀, P₁)
//      using PDFPage.attributedString font sizes (body ~9.75pt, scripts ~8.12pt).

let supMap: [Character: Character] = [
    "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
    "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    "+": "⁺", "-": "⁻", "–": "⁻", "−": "⁻", "=": "⁼",
    "(": "⁽", ")": "⁾", "n": "ⁿ", "t": "ᵗ", "/": "ᐟ",
]

let subMap: [Character: Character] = [
    "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
    "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    "+": "₊", "-": "₋", "–": "₋", "−": "₋", "=": "₌",
    "(": "₍", ")": "₎",
]

func isScriptMathChar(_ c: Character) -> Bool {
    supMap[c] != nil
}

let args = Array(CommandLine.arguments.dropFirst())
let outDir = args[0]
let files = Array(args.dropFirst())

for path in files {
    let url = URL(fileURLWithPath: path)
    guard let doc = PDFDocument(url: url) else { continue }
    var out = ""
    for p in 0..<doc.pageCount {
        guard let pg = doc.page(at: p),
              let str = pg.string,
              let sel = pg.selection(for: NSRange(location: 0, length: pg.numberOfCharacters))
        else { continue }
        let ns = str as NSString
        let H = pg.bounds(for: .mediaBox).height

        // Build per-character font size array from attributedString (body = ~9.75pt, sup/sub = ~8.12pt)
        var fontSizes = [CGFloat](repeating: 9.75, count: ns.length)
        if let attr = pg.attributedString, attr.length == ns.length {
            attr.enumerateAttribute(.font, in: NSRange(location: 0, length: attr.length)) { val, range, _ in
                if let f = val as? NSFont {
                    let pt = f.pointSize
                    let end = min(range.location + range.length, ns.length)
                    for idx in range.location..<end { fontSizes[idx] = pt }
                }
            }
        }

        var items: [(y: CGFloat, x: CGFloat, x2: CGFloat, cells: [String])] = []

        for line in sel.selectionsByLine() {
            let lb = line.bounds(for: pg)
            // Skip tiny page header/footer from script conversion (y near top/bottom)
            let yPos = H - (lb.minY + lb.height / 2)
            let allowScripts = yPos > 45 && yPos < H - 40

            var rawCells: [(x: CGFloat, x2: CGFloat, text: String)] = []
            var cur = ""
            var cellStartX: CGFloat? = nil
            var lastX2: CGFloat? = nil

            func flushCell() {
                let trimmed = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    rawCells.append((x: cellStartX ?? lb.minX, x2: lastX2 ?? lb.maxX, text: trimmed))
                }
                cur = ""
                cellStartX = nil
                lastX2 = nil
            }

            // Track previous non-space char & whether it was a small-font letter (subscript like WA in WA²)
            var prevChar: Character = " "
            var prevWasSmallLetter = false
            var inSuperscriptRun = false
            var inSubscriptRun = false

            // Compute the dominant (max) font size on this line so 9pt exponents inside 12pt MathJax
            // equations are detected just as accurately as 8.1pt exponents inside 9.75pt prose.
            var lineMaxPt: CGFloat = 9.75
            for r in 0..<line.numberOfTextRanges(on: pg) {
                let rng = line.range(at: r, on: pg)
                let end = min(rng.location + rng.length, ns.length)
                for idx in rng.location..<end {
                    let p = fontSizes[idx]
                    if p > lineMaxPt && p < 24.0 { lineMaxPt = p }
                }
            }
            let smallThreshold = max(8.8, lineMaxPt * 0.86)

            for r in 0..<line.numberOfTextRanges(on: pg) {
                let rng = line.range(at: r, on: pg)
                let end = min(rng.location + rng.length, ns.length)
                var i = rng.location
                while i < end {
                    let u = ns.character(at: i)
                    let isSpace = (u == 32 || u == 9 || u == 10 || u == 13 || u == 160)
                    if isSpace {
                        inSuperscriptRun = false
                        inSubscriptRun = false
                        prevWasSmallLetter = false
                        var j = i + 1
                        while j < end {
                            let u2 = ns.character(at: j)
                            if !(u2 == 32 || u2 == 9 || u2 == 10 || u2 == 13 || u2 == 160) { break }
                            j += 1
                        }
                        if j < end, let lx2 = lastX2,
                           let nextSel = pg.selection(for: NSRange(location: j, length: 1)) {
                            let nb = nextSel.bounds(for: pg)
                            if nb.width > 0 && (nb.minX - lx2) > 6.0 {
                                flushCell()
                                prevChar = " "
                                i = j
                                continue
                            }
                        }
                        if !cur.isEmpty && !cur.hasSuffix(" ") { cur.append(" ") }
                        prevChar = " "
                        i += 1
                        continue
                    }

                    if cellStartX == nil {
                        if let cs = pg.selection(for: NSRange(location: i, length: 1)) {
                            let b = cs.bounds(for: pg)
                            cellStartX = b.minX
                            lastX2 = b.maxX
                        }
                    } else if i + 1 < end {
                        let nextU = ns.character(at: i + 1)
                        if nextU == 32 || nextU == 9 || nextU == 10 || nextU == 13 || nextU == 160 {
                            if let cs = pg.selection(for: NSRange(location: i, length: 1)) {
                                let b = cs.bounds(for: pg)
                                if b.width > 0 { lastX2 = b.maxX }
                            }
                        }
                    } else {
                        if let cs = pg.selection(for: NSRange(location: i, length: 1)) {
                            let b = cs.bounds(for: pg)
                            if b.width > 0 { lastX2 = b.maxX }
                        }
                    }

                    guard let sc = UnicodeScalar(u) else { i += 1; continue }
                    let ch = Character(sc)
                    let pt = fontSizes[i]
                    let isSmall = allowScripts && pt > 5.0 && pt < smallThreshold

                    if isSmall && isScriptMathChar(ch) {
                        // Do not convert 'n' or 't' to superscript if inside a multi-letter word (e.g. "stock")
                        let isWordLetter = (ch == "n" || ch == "t") && (prevChar.isLetter || (i + 1 < end && Character(UnicodeScalar(ns.character(at: i + 1))!).isLetter))
                        if isWordLetter {
                            cur.append(ch)
                            prevWasSmallLetter = true
                        } else if inSuperscriptRun, let mapped = supMap[ch] {
                            cur.append(mapped)
                            prevWasSmallLetter = false
                        } else if inSubscriptRun, let mapped = subMap[ch] {
                            cur.append(mapped)
                            prevWasSmallLetter = false
                        } else {
                            // Decide superscript vs subscript based on what precedes this small run
                            let startsSegment = (i == rng.location && cur.isEmpty && lb.minX > 95)
                            let isRSquared = ((prevChar == "R" || prevChar == "r") && ch == "2")
                            let isSigmaSquared = ((prevChar == "σ" || prevChar == "s") && ch == "2")
                            let afterBaseForSup = prevChar.isNumber || prevChar == ")" || prevChar == "]" || prevChar == "%" || prevWasSmallLetter || startsSegment || isRSquared || isSigmaSquared
                            // Also peek ahead in this small run: if it contains "/" (e.g. 1/2, 365/60), it's a superscript
                            var hasSlash = (ch == "/")
                            var k = i + 1
                            while k < end && fontSizes[k] > 5.0 && fontSizes[k] < smallThreshold {
                                if ns.character(at: k) == 47 { hasSlash = true; break }
                                if ns.character(at: k) == 32 { break }
                                k += 1
                            }
                            if (afterBaseForSup || hasSlash), let mapped = supMap[ch] {
                                inSuperscriptRun = true
                                cur.append(mapped)
                            } else if prevChar.isLetter, let mapped = subMap[ch] {
                                inSubscriptRun = true
                                cur.append(mapped)
                            } else {
                                cur.append(ch)
                            }
                            prevWasSmallLetter = false
                        }
                    } else {
                        inSuperscriptRun = false
                        inSubscriptRun = false
                        prevWasSmallLetter = isSmall && (ch.isLetter || ch == ",")
                        cur.append(ch)
                    }
                    prevChar = ch
                    i += 1
                }
            }

            flushCell()
            for rc in rawCells {
                items.append((y: yPos, x: rc.x, x2: rc.x2, cells: [rc.text]))
            }
        }

        // First merge horizontally adjacent pieces on the same line (gap <= 6pt, e.g. "D0" + "×(1+g)" or "P" + "0")
        // while keeping distant columns (gap > 6pt, e.g. two fractions side-by-side) separate for fraction pairing!
        items.sort { a, b in
            if abs(a.y - b.y) < 4.5 { return a.x < b.x }
            return a.y < b.y
        }
        var preMerged: [(y: CGFloat, x: CGFloat, x2: CGFloat, cells: [String])] = []
        for it in items {
            if let last = preMerged.last, abs(last.y - it.y) < 4.5 && it.x >= last.x2 - 2 && (it.x - last.x2) <= 6.0 {
                var updated = last
                let joiner = (it.x - last.x2) < 1.2 ? "" : " "
                updated.cells[updated.cells.count - 1] += joiner + it.cells[0]
                updated.x2 = max(last.x2, it.x2)
                preMerged[preMerged.count - 1] = updated
            } else {
                preMerged.append(it)
            }
        }
        items = preMerged

        // Assemble stacked MathJax fractions: a numerator sitting directly above a denominator
        // with a main-line segment sitting horizontally adjacent to their vertical midpoint.
        func isSimpleProseOrLabel(_ s: String) -> Bool {
            if s.hasPrefix("Question #") || s.hasPrefix("A)") || s.hasPrefix("B)") || s.hasPrefix("C)") || s == "Explanation" {
                return true
            }
            return false
        }
        var consumed = Set<Int>()
        var combinedFractions: [(y: CGFloat, x: CGFloat, x2: CGFloat, cells: [String])] = []
        for i in 0..<items.count {
            if consumed.contains(i) || items[i].cells.count != 1 { continue }
            let num = items[i]
            let numStr = num.cells[0]
            let numW = num.x2 - num.x
            let numMidX = (num.x + num.x2) / 2.0
            // Stacked fractions are always indented or inline (x > 95), never flush at the left prose margin (x ≈ 83)
            if num.x <= 95 || numW <= 0 || numW > 260 || isSimpleProseOrLabel(numStr) { continue }

            // Look for a denominator directly below `num` (horizontally centered on each other)
            var bestJ: Int? = nil
            var bestDY: CGFloat = 999
            for j in 0..<items.count where j != i && !consumed.contains(j) {
                if items[j].cells.count != 1 { continue }
                let den = items[j]
                let denStr = den.cells[0]
                let denW = den.x2 - den.x
                let denMidX = (den.x + den.x2) / 2.0
                if den.x <= 95 || denW <= 0 || denW > 260 || isSimpleProseOrLabel(denStr) { continue }
                let dy = den.y - num.y
                guard dy >= 10.0 && dy <= 26.0 else { continue }
                guard abs(numMidX - denMidX) <= 22.0 else { continue }
                let overlap = min(num.x2, den.x2) - max(num.x, den.x)
                guard overlap >= 0.45 * min(numW, denW) else { continue }
                // Must sit beside a mid-line segment (e.g. "is [frac] , where" or "expected return = [frac]")
                let midY = (num.y + den.y) / 2.0
                let hasMidNeighbor = items.enumerated().contains { idx, seg in
                    if idx == i || idx == j || consumed.contains(idx) { return false }
                    guard abs(seg.y - midY) <= 6.5 else { return false }
                    let leftAdjacent = seg.x2 <= min(num.x, den.x) + 12 && (min(num.x, den.x) - seg.x2) < 40
                    let rightAdjacent = seg.x >= max(num.x2, den.x2) - 12 && (seg.x - max(num.x2, den.x2)) < 40
                    return leftAdjacent || rightAdjacent
                }
                if hasMidNeighbor && dy < bestDY {
                    bestDY = dy
                    bestJ = j
                }
            }
            if let j = bestJ {
                let den = items[j]
                consumed.insert(i)
                consumed.insert(j)
                let nText = num.cells[0]
                let dText = den.cells[0]
                let frac = "⟦\(nText)⁄\(dText)⟧"
                combinedFractions.append((
                    y: (num.y + den.y) / 2.0,
                    x: min(num.x, den.x),
                    x2: max(num.x2, den.x2),
                    cells: [frac]
                ))
            }
        }
        if !consumed.isEmpty {
            var nextItems: [(y: CGFloat, x: CGFloat, x2: CGFloat, cells: [String])] = []
            for (idx, it) in items.enumerated() where !consumed.contains(idx) {
                nextItems.append(it)
            }
            nextItems.append(contentsOf: combinedFractions)
            items = nextItems
        }

        // Sort top-to-bottom, grouping segments within 4.5pt onto the same visual line
        items.sort { a, b in
            if abs(a.y - b.y) < 4.5 { return a.x < b.x }
            return a.y < b.y
        }

        var merged: [(y: CGFloat, x: CGFloat, x2: CGFloat, cells: [String])] = []
        for it in items {
            if let last = merged.last, abs(last.y - it.y) < 5.5 && it.x >= last.x2 - 2 {
                var updated = last
                // Only treat as a table column gap if NOT punctuation right after a fraction (e.g. ", where")
                let startsPunct = it.cells.first?.first.map { ",.;:)".contains($0) } ?? false
                if !startsPunct && (it.x - last.x2) > 6.0 && !(last.cells.last?.contains("⟦") ?? false) && !(it.cells.first?.contains("⟦") ?? false) {
                    updated.cells.append(contentsOf: it.cells)
                } else {
                    let joiner = (startsPunct || (it.x - last.x2) < 1.2) ? "" : " "
                    updated.cells[updated.cells.count - 1] += joiner + it.cells.joined(separator: "\t")
                }
                updated.x2 = max(last.x2, it.x2)
                merged[merged.count - 1] = updated
            } else {
                merged.append(it)
            }
        }

        out += "\n=====PAGE \(p + 1)=====\n"
        for m in merged {
            out += m.cells.joined(separator: "\t") + "\n"
        }
    }
    var name = url.lastPathComponent
    while name.lowercased().hasSuffix(".pdf") { name = String(name.dropLast(4)) }
    try! out.write(toFile: "\(outDir)/\(name).txt", atomically: true, encoding: .utf8)
    print("\(name): \(doc.pageCount) pages")
}
