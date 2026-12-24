import SwiftUI

/// App colours backed by the V2 "Institutional Calm" theme tokens.
extension Color {
    static let brand = CFATheme.Colors.brandPrimary
    static let brandTint = CFATheme.Colors.brandTint
    static let correct = CFATheme.Colors.correct
    static let correctTint = CFATheme.Colors.correctTint
    static let incorrect = CFATheme.Colors.incorrect
    static let incorrectTint = CFATheme.Colors.incorrectTint
    static let warning = CFATheme.Colors.warning
    static let warningTint = CFATheme.Colors.warningTint
    static let cardBackground = CFATheme.Colors.surface
    static let elevatedSurface = CFATheme.Colors.surfaceElevated
    static let diagramPaper = CFATheme.Colors.diagramPaper
    static let screenBackground = CFATheme.Colors.canvas
    static let hairline = CFATheme.Colors.hairline
}

/// `.borderedProminent` always draws a white label, which is hard to read on the
/// light accent colors of the dark themes. This keeps its look but uses `onBrand`.
struct BrandProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            BrandLabel(label: configuration.label)
        }
        .buttonStyle(.borderedProminent)
    }

    private struct BrandLabel<Label: View>: View {
        @Environment(\.isEnabled) private var isEnabled
        let label: Label
        var body: some View {
            label.foregroundStyle(isEnabled ? CFATheme.Colors.onBrand : .secondary)
        }
    }
}

extension PrimitiveButtonStyle where Self == BrandProminentButtonStyle {
    static var brandProminent: BrandProminentButtonStyle { BrandProminentButtonStyle() }
}

/// A practice session to present full screen (new or resumed from a SavedQuiz).
struct QuizSession: Identifiable {
    let id = UUID()
    let title: String
    let questions: [Question]
    var savedQuiz: SavedQuiz? = nil
}

/// Helpers that pick questions for a session.
enum SessionBuilder {
    enum Filter {
        case all, unanswered, incorrect, bookmarked

        func matches(_ p: ProgressInfo?) -> Bool {
            switch self {
            case .all: return true
            case .unanswered: return (p?.timesAnswered ?? 0) == 0
            case .incorrect: return p?.needsReview == true
            case .bookmarked: return p?.isBookmarked == true
            }
        }
    }

    static func questions(from pool: [QuestionInfo], progress: [String: ProgressInfo],
                          filter: Filter, limit: Int?) -> [QuestionInfo] {
        let filtered = pool.filter { filter.matches(progress[$0.id]) }.shuffled()
        if let limit { return Array(filtered.prefix(limit)) }
        return filtered
    }

    /// "Continue studying": a mix of questions to review and new questions.
    static func smartSession(from pool: [QuestionInfo], progress: [String: ProgressInfo],
                             size: Int = 20) -> [QuestionInfo] {
        let review = questions(from: pool, progress: progress, filter: .incorrect, limit: size / 4)
        let reviewIDs = Set(review.map(\.id))
        var result = review
        let fresh = questions(from: pool, progress: progress, filter: .unanswered, limit: size)
        result += fresh.filter { !reviewIDs.contains($0.id) }.prefix(size - result.count)
        if result.count < size {
            let used = Set(result.map(\.id))
            result += pool.shuffled().filter { !used.contains($0.id) }.prefix(size - result.count)
        }
        return result.shuffled()
    }
}

/// Thin horizontal progress bar (zero GeometryReader overhead during live window resizing).
struct ProgressBar: View {
    var value: Double
    var tint: Color = .brand
    var height: CGFloat = 8

    var body: some View {
        let clamped = max(0, min(1, value))
        Canvas { ctx, size in
            let radius = size.height / 2
            let trackRect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: trackRect, cornerRadius: radius),
                     with: .color(Color.secondary.opacity(0.18)))
            let fillWidth = clamped * size.width
            if fillWidth > 0.5 {
                let fillRect = CGRect(x: 0, y: 0, width: max(fillWidth, size.height * 0.5), height: size.height)
                ctx.fill(Path(roundedRect: fillRect, cornerRadius: radius), with: .color(tint))
            }
        }
        .frame(height: height)
        .accessibilityValue("\(Int(clamped * 100)) percent")
    }
}

/// Small statistic tile, e.g. "Accuracy 72%".
struct StatTile: View {
    let title: String
    let value: String
    var systemImage: String? = nil
    var tint: Color = .brand

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(tint) }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CFATheme.Layout.cardRadius, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
    }
}

/// Interactive diagram card on a softened Warm Paper surface with Tap-to-Zoom lightbox.
struct DiagramCardView: View {
    let imageName: String
    var maxHeight: CGFloat = 340
    @State private var showZoom = false

    private static let imageCache = NSCache<NSString, UIImage>()

    private var loadedImage: UIImage? {
        guard !imageName.isEmpty else { return nil }
        let key = imageName as NSString
        if let cached = Self.imageCache.object(forKey: key) { return cached }
        guard let url = Bundle.main.url(forResource: imageName, withExtension: "png"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        Self.imageCache.setObject(img, forKey: key)
        return img
    }

    var body: some View {
        if let uiImg = loadedImage {
            Button {
                showZoom = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: maxHeight)
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .background(Color.diagramPaper, in: RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CFATheme.Layout.controlRadius, style: .continuous)
                                .stroke(Color.hairline, lineWidth: 1)
                        )
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(10)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showZoom) {
                NavigationStack {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFit()
                            .padding(24)
                            .background(Color.diagramPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding()
                    }
                    .background(Color.screenBackground)
                    .navigationTitle("Diagram")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showZoom = false }
                        }
                    }
                }
            }
        }
    }
}

/// Topic icon in a rounded square.
struct TopicIcon: View {
    let topic: Topic
    var body: some View {
        Image(systemName: topic.systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(CFATheme.Colors.onBrand)
            .frame(width: 34, height: 34)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 8))
    }
}

func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

func formatDuration(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    let s = seconds % 60
    return String(format: "%02d:%02d:%02d", h, m, s)
}

// MARK: - Mac Catalyst window resizing & resize cursor helper

#if targetEnvironment(macCatalyst)
enum MacCursor {
    private static func perform(_ selectorName: String) {
        guard let cls = NSClassFromString("NSCursor") as? NSObject.Type else { return }
        let sel = NSSelectorFromString(selectorName)
        if cls.responds(to: sel), let cursor = cls.perform(sel)?.takeUnretainedValue() as? NSObject {
            let setSel = NSSelectorFromString("set")
            if cursor.responds(to: setSel) { _ = cursor.perform(setSel) }
        }
    }

    static func setResizeLeftRight() { perform("resizeLeftRightCursor") }
    static func setArrow() { perform("arrowCursor") }
}

/// Ensures the Mac Catalyst window can always be freely resized, filled, and full-screened.
func configureMacWindowResizing() {
    DispatchQueue.main.async {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.sizeRestrictions?.minimumSize = CGSize(width: 390, height: 520)
            windowScene.sizeRestrictions?.maximumSize = CGSize(width: 10000, height: 10000)
            windowScene.sizeRestrictions?.allowsFullScreen = true
            windowScene.titlebar?.titleVisibility = .hidden
        }
        // Also ensure the underlying AppKit NSWindow has the resizable styleMask bit (1 << 3 = 8)
        if let nsAppClass = NSClassFromString("NSApplication") as? NSObject.Type,
           let app = nsAppClass.perform(NSSelectorFromString("sharedApplication"))?.takeUnretainedValue() as? NSObject,
           let windows = app.value(forKey: "windows") as? [NSObject] {
            for win in windows {
                if let mask = win.value(forKey: "styleMask") as? UInt {
                    let resizableBit: UInt = 1 << 3 // NSWindowStyleMaskResizable
                    if (mask & resizableBit) == 0 {
                        win.setValue(mask | resizableBit, forKey: "styleMask")
                    }
                }
            }
        }
    }
}
#endif

/// Vertical divider with a native macOS ↔ resize cursor on hover and smooth drag resizing.
struct SidebarResizeHandle: View {
    @Binding var width: CGFloat
    var minWidth: CGFloat = 260
    var maxWidth: CGFloat = 720
    @State private var dragStartWidth: CGFloat? = nil
    @State private var isHovering = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(isHovering ? Color.brand.opacity(0.6) : Color.secondary.opacity(0.22))
                .frame(width: isHovering ? 2 : 1)
            Capsule()
                .fill(isHovering ? Color.brand : Color.secondary.opacity(0.45))
                .frame(width: 4, height: 38)
        }
        .frame(width: 12)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            #if targetEnvironment(macCatalyst)
            if hovering {
                MacCursor.setResizeLeftRight()
            } else if dragStartWidth == nil {
                MacCursor.setArrow()
            }
            #endif
        }
        .gesture(
            DragGesture(coordinateSpace: .global)
                .onChanged { value in
                    if dragStartWidth == nil { dragStartWidth = width }
                    let proposed = (dragStartWidth ?? width) - value.translation.width
                    width = min(max(proposed, minWidth), maxWidth)
                    #if targetEnvironment(macCatalyst)
                    MacCursor.setResizeLeftRight()
                    #endif
                }
                .onEnded { _ in
                    dragStartWidth = nil
                    #if targetEnvironment(macCatalyst)
                    if !isHovering { MacCursor.setArrow() }
                    #endif
                }
        )
    }
}

// MARK: - Native cursor-selectable text (click-and-drag + ⌘C on Mac, drag handles on iOS)

/// UITextView subclass that always keeps its text container width synchronized
/// with its actual laid-out bounds so text never overflows past card borders on iPad/Mac.
private final class WrappingTextView: UITextView {
    private var lastLayoutWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 0 && abs(bounds.width - lastLayoutWidth) > 0.5 {
            lastLayoutWidth = bounds.width
            textContainer.size = CGSize(width: bounds.width, height: .greatestFiniteMagnitude)
            invalidateIntrinsicContentSize()
        }
    }
}

struct SelectableText: UIViewRepresentable {
    let text: String
    var font: UIFont = .preferredFont(forTextStyle: .body)
    var textColor: UIColor = CFATheme.Colors.primaryTextUI
    var parseMarkdown: Bool = false
    var parseMathFractions: Bool = false
    var onTap: (() -> Void)? = nil

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (() -> Void)?
        var lastText: String?
        var lastFont: UIFont?
        var lastColor: UIColor?
        var lastParseMarkdown: Bool = false
        var lastParseMath: Bool = false
        var lastUserInterfaceStyle: UIUserInterfaceStyle = .unspecified
        var contentVersion: Int = 0
        var cachedWidth: CGFloat = -1
        var cachedVersion: Int = -1
        var cachedSize: CGSize = .zero

        @objc func handleTap() { onTap?() }
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let tv = WrappingTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.clipsToBounds = true
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainer.lineBreakMode = .byWordWrapping
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        tv.addGestureRecognizer(tap)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let coord = context.coordinator
        coord.onTap = onTap

        let style = tv.traitCollection.userInterfaceStyle
        let needsUpdate = coord.lastText != text
            || coord.lastFont != font
            || coord.lastColor != textColor
            || coord.lastParseMarkdown != parseMarkdown
            || coord.lastParseMath != parseMathFractions
            || (parseMathFractions && coord.lastUserInterfaceStyle != style)

        guard needsUpdate else { return }

        coord.lastText = text
        coord.lastFont = font
        coord.lastColor = textColor
        coord.lastParseMarkdown = parseMarkdown
        coord.lastParseMath = parseMathFractions
        coord.lastUserInterfaceStyle = style
        coord.contentVersion &+= 1
        coord.cachedWidth = -1

        if parseMarkdown {
            tv.attributedText = Self.renderMarkdown(text, baseFont: font, color: textColor)
        } else if parseMathFractions && (text.contains("⟦") || text.contains("^{")) {
            let resolvedColor = textColor.resolvedColor(with: tv.traitCollection)
            tv.attributedText = Self.renderWithStackedFractions(text, baseFont: font, color: resolvedColor)
        } else {
            if tv.text != text { tv.text = text }
            if tv.font != font { tv.font = font }
            if tv.textColor != textColor { tv.textColor = textColor }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else {
            return nil
        }
        let coord = context.coordinator
        if coord.cachedVersion == coord.contentVersion && abs(coord.cachedWidth - width) < 0.5 {
            return coord.cachedSize
        }
        uiView.textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let size = CGSize(width: width, height: ceil(fitting.height))
        coord.cachedWidth = width
        coord.cachedVersion = coord.contentVersion
        coord.cachedSize = size
        return size
    }

    /// Renders `⟦numerator⁄denominator⟧` as inline Retina stacked-fraction NSTextAttachments
    /// and `^{exp}` as crisp native baseline-offset superscripts inside one continuous,
    /// cursor-selectable NSAttributedString.
    static func renderWithStackedFractions(_ raw: String, baseFont: UIFont, color: UIColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let attrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: color]
        let supFont = UIFont.systemFont(ofSize: max(10, round(baseFont.pointSize * 0.72)), weight: .medium)
        let supAttrs: [NSAttributedString.Key: Any] = [
            .font: supFont,
            .foregroundColor: color,
            .baselineOffset: round(baseFont.capHeight * 0.45)
        ]

        func appendTextWithSuperscripts(_ segment: String) {
            var s = segment[...]
            while let start = s.range(of: "^{") {
                let before = String(s[..<start.lowerBound])
                if !before.isEmpty {
                    result.append(NSAttributedString(string: before, attributes: attrs))
                }
                let after = s[start.upperBound...]
                if let end = after.range(of: "}") {
                    let exp = String(after[..<end.lowerBound])
                    result.append(NSAttributedString(string: exp, attributes: supAttrs))
                    s = after[end.upperBound...]
                } else {
                    result.append(NSAttributedString(string: String(s[start.lowerBound...]), attributes: attrs))
                    s = s[s.endIndex...]
                }
            }
            if !s.isEmpty {
                result.append(NSAttributedString(string: String(s), attributes: attrs))
            }
        }

        var rest = raw[...]
        while let start = rest.range(of: "⟦") {
            let before = String(rest[..<start.lowerBound])
            if !before.isEmpty { appendTextWithSuperscripts(before) }
            let afterStart = rest[start.upperBound...]
            if let end = afterStart.range(of: "⟧") {
                let inner = String(afterStart[..<end.lowerBound])
                let parts = inner.components(separatedBy: "⁄")
                if parts.count == 2 {
                    let attachment = makeFractionAttachment(
                        numerator: parts[0],
                        denominator: parts[1],
                        baseFont: baseFont,
                        color: color
                    )
                    result.append(NSAttributedString(attachment: attachment))
                } else {
                    appendTextWithSuperscripts(inner)
                }
                rest = afterStart[end.upperBound...]
            } else {
                appendTextWithSuperscripts(String(rest[start.lowerBound...]))
                rest = rest[rest.endIndex...]
            }
        }
        if !rest.isEmpty {
            appendTextWithSuperscripts(String(rest))
        }
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 4
        result.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func makeFractionAttachment(
        numerator: String,
        denominator: String,
        baseFont: UIFont,
        color: UIColor
    ) -> NSTextAttachment {
        let fracFont = UIFont.systemFont(ofSize: max(12, baseFont.pointSize * 0.88), weight: .medium)
        let numAttr = NSAttributedString(string: numerator, attributes: [.font: fracFont, .foregroundColor: color])
        let denAttr = NSAttributedString(string: denominator, attributes: [.font: fracFont, .foregroundColor: color])
        let numSize = numAttr.size()
        let denSize = denAttr.size()

        let padX: CGFloat = 5
        let gapY: CGFloat = 2.5
        let barH: CGFloat = 1.2
        let width = ceil(max(numSize.width, denSize.width) + padX * 2)
        let height = ceil(numSize.height + gapY + barH + gapY + denSize.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { ctx in
            let numX = (width - numSize.width) / 2.0
            numAttr.draw(at: CGPoint(x: numX, y: 0))

            let barY = numSize.height + gapY
            color.withAlphaComponent(0.85).setFill()
            ctx.fill(CGRect(x: 2, y: barY, width: width - 4, height: barH))

            let denX = (width - denSize.width) / 2.0
            let denY = barY + barH + gapY
            denAttr.draw(at: CGPoint(x: denX, y: denY))
        }

        let attachment = NSTextAttachment()
        attachment.image = image
        // Center the fraction bar vertically with the middle of surrounding lowercase/cap text
        let yOffset = -(height - baseFont.capHeight) / 2.0
        attachment.bounds = CGRect(x: 0, y: yOffset, width: width, height: height)
        return attachment
    }

    /// Renders Markdown headings, bullets, bold, italic, and inline code into
    /// a clean `NSAttributedString` for cursor-selectable UITextView display.
    static func renderMarkdown(_ raw: String, baseFont: UIFont, color: UIColor) -> NSAttributedString {
        let boldFont = UIFont.systemFont(ofSize: baseFont.pointSize, weight: .semibold)
        let headingFont = UIFont.systemFont(ofSize: baseFont.pointSize + 1.5, weight: .bold)
        let codeFont = UIFont.monospacedSystemFont(ofSize: baseFont.pointSize - 0.5, weight: .regular)

        let result = NSMutableAttributedString()
        let lines = raw.components(separatedBy: "\n")

        for (lineIdx, rawLine) in lines.enumerated() {
            var line = rawLine
            var isHeading = false
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("### ") {
                line = String(trimmed.dropFirst(4)); isHeading = true
            } else if trimmed.hasPrefix("## ") {
                line = String(trimmed.dropFirst(3)); isHeading = true
            } else if trimmed.hasPrefix("# ") {
                line = String(trimmed.dropFirst(2)); isHeading = true
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                line = "• " + String(trimmed.dropFirst(2))
            }

            let lineFont = isHeading ? headingFont : baseFont
            let attrLine = NSMutableAttributedString()
            if let md = try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                let ns = NSMutableAttributedString(md)
                let fullRange = NSRange(location: 0, length: ns.length)
                ns.addAttribute(.foregroundColor, value: color, range: fullRange)
                ns.enumerateAttribute(.inlinePresentationIntent, in: fullRange) { val, rng, _ in
                    if let rawVal = val as? UInt {
                        let intent = InlinePresentationIntent(rawValue: rawVal)
                        if intent.contains(.code) {
                            ns.addAttribute(.font, value: codeFont, range: rng)
                        } else if intent.contains(.stronglyEmphasized) {
                            ns.addAttribute(.font, value: boldFont, range: rng)
                        } else {
                            ns.addAttribute(.font, value: lineFont, range: rng)
                        }
                    } else {
                        ns.addAttribute(.font, value: lineFont, range: rng)
                    }
                }
                attrLine.append(ns)
            } else {
                attrLine.append(NSAttributedString(string: line, attributes: [.font: lineFont, .foregroundColor: color]))
            }

            let para = NSMutableParagraphStyle()
            para.lineSpacing = 3
            para.paragraphSpacing = isHeading ? 4 : 6
            attrLine.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: attrLine.length))

            result.append(attrLine)
            if lineIdx < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: [.font: lineFont]))
            }
        }
        return result
    }
}

// MARK: - Rich text with inline formatted tables

/// Renders question/explanation text with native cursor text selection and
/// automatically turns consecutive `| col1 | col2 |` lines into a bordered SwiftUI table.
struct RichContentView: View {
    let text: String
    var textStyle: UIFont.TextStyle = .body
    @AppStorage(CFATheme.PrefKeys.useSerifReading) private var useSerifReading = false

    private enum Block {
        case text(String)
        case table([[String]])
    }

    private var blocks: [Block] {
        let lines = text.components(separatedBy: "\n")
        var result: [Block] = []
        var textLines: [String] = []
        var tableRows: [[String]] = []

        func flushText() {
            let joined = textLines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { result.append(.text(joined)) }
            textLines.removeAll()
        }

        func flushTable() {
            if !tableRows.isEmpty {
                result.append(.table(tableRows))
                tableRows.removeAll()
            }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count > 2 {
                flushText()
                let inner = trimmed.dropFirst().dropLast()
                let cells = inner.components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                tableRows.append(cells)
            } else {
                flushTable()
                textLines.append(line)
            }
        }
        flushText()
        flushTable()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let str):
                    SelectableText(
                        text: str,
                        font: CFATheme.readingUIFont(style: textStyle, useSerif: useSerifReading && textStyle == .body),
                        parseMathFractions: true
                    )
                case .table(let rows):
                    FormattedTableView(rows: rows)
                }
            }
        }
    }
}

/// Converts internal `⟦num⁄den⟧` and `^{exp}` math tags into plain text for clipboard/AI.
func plainTextFromMath(_ text: String) -> String {
    var out = ""
    var rest = text[...]
    while let start = rest.range(of: "⟦") {
        out += rest[..<start.lowerBound]
        let afterStart = rest[start.upperBound...]
        if let end = afterStart.range(of: "⟧") {
            let inner = String(afterStart[..<end.lowerBound])
            let parts = inner.components(separatedBy: "⁄")
            if parts.count == 2 {
                out += "(\(parts[0])) / (\(parts[1]))"
            } else {
                out += inner
            }
            rest = afterStart[end.upperBound...]
        } else {
            out += rest[start.lowerBound...]
            break
        }
    }
    out += rest
    var clean = ""
    var r2 = out[...]
    while let s = r2.range(of: "^{") {
        clean += r2[..<s.lowerBound]
        let after = r2[s.upperBound...]
        if let e = after.range(of: "}") {
            clean += "^(" + after[..<e.lowerBound] + ")"
            r2 = after[e.upperBound...]
        } else {
            clean += r2[s.lowerBound...]
            break
        }
    }
    clean += r2
    return clean
}

/// Renders a paragraph containing inline `⟦numerator⁄denominator⟧` stacked fractions
/// using a wrapping flow layout with vertically centered fraction bars (MathJax style).
struct MathParagraphView: View {
    let text: String
    var textStyle: UIFont.TextStyle = .body

    private enum Token: Identifiable {
        case word(Int, String)
        case fraction(Int, String, String)

        var id: Int {
            switch self {
            case .word(let i, _): return i
            case .fraction(let i, _, _): return i
            }
        }
    }

    private var paragraphs: [String] {
        text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private func tokenize(_ line: String) -> [Token] {
        var tokens: [Token] = []
        var nextID = 0
        var rest = line[...]
        while let start = rest.range(of: "⟦") {
            let before = String(rest[..<start.lowerBound])
            for w in before.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                tokens.append(.word(nextID, String(w)))
                nextID += 1
            }
            let afterStart = rest[start.upperBound...]
            if let end = afterStart.range(of: "⟧") {
                let inner = String(afterStart[..<end.lowerBound])
                let parts = inner.components(separatedBy: "⁄")
                if parts.count == 2 {
                    tokens.append(.fraction(nextID, parts[0], parts[1]))
                    nextID += 1
                } else {
                    tokens.append(.word(nextID, inner))
                    nextID += 1
                }
                rest = afterStart[end.upperBound...]
            } else {
                tokens.append(.word(nextID, String(rest[start.lowerBound...])))
                nextID += 1
                rest = rest[rest.endIndex...]
            }
        }
        for w in String(rest).split(whereSeparator: { $0 == " " || $0 == "\t" }) {
            tokens.append(.word(nextID, String(w)))
            nextID += 1
        }
        return tokens
    }

    private var swiftUIFont: Font {
        textStyle == .callout ? .callout : .body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, para in
                if para.contains("⟦") && para.contains("⁄") {
                    MathFlowLayout(horizontalSpacing: 4, verticalSpacing: 6) {
                        ForEach(tokenize(para)) { token in
                            switch token {
                            case .word(_, let w):
                                Text(w)
                                    .font(swiftUIFont)
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                            case .fraction(_, let num, let den):
                                StackedFractionView(numerator: num, denominator: den)
                            }
                        }
                    }
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = plainTextFromMath(para)
                        } label: {
                            Label("Copy Paragraph", systemImage: "doc.on.doc")
                        }
                    }
                } else {
                    SelectableText(text: para, font: .preferredFont(forTextStyle: textStyle))
                }
            }
        }
    }
}

/// A native MathJax-style stacked fraction with a crisp horizontal bar.
struct StackedFractionView: View {
    let numerator: String
    let denominator: String

    var body: some View {
        VStack(spacing: 2) {
            Text(numerator)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize()
            Rectangle()
                .fill(Color.primary.opacity(0.85))
                .frame(height: 1.2)
            Text(denominator)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize()
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .textSelection(.enabled)
    }
}

/// Wrapping horizontal layout that vertically centers inline math fractions with surrounding text.
struct MathFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 4
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        let totalH = rows.reduce(0) { $0 + $1.height } + max(0, CGFloat(rows.count - 1)) * verticalSpacing
        return CGSize(width: maxW, height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                let itemY = y + (row.height - item.size.height) / 2.0
                item.subview.place(at: CGPoint(x: x, y: itemY),
                                   proposal: ProposedViewSize(item.size))
                x += item.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let subview: LayoutSubview
        let size: CGSize
    }
    private struct Row {
        var items: [RowItem] = []
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var cur = Row()
        var curW: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            let needed = cur.items.isEmpty ? size.width : curW + horizontalSpacing + size.width
            if !cur.items.isEmpty && needed > maxWidth {
                rows.append(cur)
                cur = Row()
                curW = 0
            }
            cur.items.append(RowItem(subview: sub, size: size))
            cur.height = max(cur.height, size.height)
            curW = cur.items.count == 1 ? size.width : curW + horizontalSpacing + size.width
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}

/// Clean bordered table for financial data in questions and explanations.
struct FormattedTableView: View {
    let rows: [[String]]

    private var columnCount: Int {
        rows.map(\.count).max() ?? 0
    }

    /// True if the first row looks like column headers rather than numeric data.
    private var hasHeaderRow: Bool {
        guard rows.count >= 2, let first = rows.first else { return false }
        let numericChars = CharacterSet(charactersIn: "0123456789.,%$€£¥+-–—() ")
        return first.allSatisfy { cell in
            let t = cell.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return true }
            return t.rangeOfCharacter(from: numericChars.inverted) != nil
        }
    }

    private func looksNumeric(_ cell: String) -> Bool {
        let t = cell.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789.,%$€£¥+-–—()xX ")
        return t.rangeOfCharacter(from: .decimalDigits) != nil
            && t.rangeOfCharacter(from: allowed.inverted) == nil
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    let isHeader = hasHeaderRow && rIdx == 0
                    GridRow {
                        ForEach(0..<columnCount, id: \.self) { cIdx in
                            let cell = cIdx < row.count ? row[cIdx] : ""
                            let numeric = !isHeader && looksNumeric(cell)
                            Text(cell)
                                .font(isHeader ? .subheadline.weight(.semibold) : .subheadline)
                                .monospacedDigit()
                                .textSelection(.enabled)
                                .multilineTextAlignment(numeric ? .trailing : (isHeader ? .center : .leading))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .frame(minWidth: 64, maxWidth: .infinity, alignment: numeric ? .trailing : (isHeader ? .center : .leading))
                                .overlay(alignment: .trailing) {
                                    if cIdx < columnCount - 1 {
                                        Rectangle()
                                            .fill(Color.secondary.opacity(0.22))
                                            .frame(width: 1)
                                    }
                                }
                        }
                    }
                    .background(
                        isHeader
                        ? Color.brand.opacity(0.14)
                        : (rIdx.isMultiple(of: 2) ? Color.clear : Color.secondary.opacity(0.06))
                    )
                    .overlay(alignment: .bottom) {
                        if rIdx < rows.count - 1 {
                            Rectangle()
                                .fill(Color.secondary.opacity(isHeader ? 0.35 : 0.22))
                                .frame(height: 1)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.secondary.opacity(0.32), lineWidth: 1)
            )
        }
    }
}
