import SwiftUI

/// Lightweight Markdown renderer for AI output: headings, bullet / numbered lists, quotes,
/// fenced code blocks, horizontal rules and inline styles (bold, italic, `code`, links).
struct MarkdownView: View {
    let text: String

    enum Block: Hashable {
        case heading(Int, String)
        case paragraph(String)
        case bullet(Int, String) // indent level
        case numbered(Int, String, String) // indent, number, text
        case quote(String)
        case code(String)
        case rule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, b in view(b) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(_ b: Block) -> some View {
        switch b {
        case .heading(let level, let s):
            Text(Self.inline(s))
                .font(level <= 1 ? .title2.bold() : (level == 2 ? .title3.bold() : .headline))
                .padding(.top, level <= 2 ? 6 : 2)
        case .paragraph(let s):
            Text(Self.inline(s)).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        case .bullet(let indent, let s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(indent == 0 ? "•" : "◦").foregroundStyle(.secondary)
                Text(Self.inline(s)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 18 + 4)
        case .numbered(let indent, let n, let s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(n + ".").monospacedDigit().foregroundStyle(.secondary)
                Text(Self.inline(s)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 18 + 4)
        case .quote(let s):
            Text(Self.inline(s)).foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 3) }
        case .code(let s):
            ScrollView(.horizontal) {
                Text(s).font(.system(.callout, design: .monospaced)).padding(10)
            }
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }

    /// Inline Markdown (bold, italic, code, links); falls back to plain text.
    static func inline(_ s: String) -> AttributedString {
        var opts = AttributedString.MarkdownParsingOptions()
        opts.interpretedSyntax = .inlineOnlyPreservingWhitespace
        opts.failurePolicy = .returnPartiallyParsedIfPossible
        guard var a = try? AttributedString(markdown: s, options: opts) else { return AttributedString(s) }
        // show inline code with a monospaced font
        for run in a.runs where run.inlinePresentationIntent?.contains(.code) == true {
            a[run.range].font = .system(.body, design: .monospaced)
            a[run.range].foregroundColor = .orange
        }
        return a
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var para: [String] = []
        var code: [String]? = nil
        func flush() { if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: " "))); para = [] } }
        func indent(_ line: String) -> Int { (line.prefix { $0 == " " }.count) / 2 }

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if var c = code {
                if t.hasPrefix("```") { blocks.append(.code(c.joined(separator: "\n"))); code = nil } else { c.append(raw); code = c }
                continue
            }
            if t.hasPrefix("```") { flush(); code = []; continue }
            if t.isEmpty { flush(); continue }
            if let m = t.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                flush()
                blocks.append(.heading(t[m].filter { $0 == "#" }.count, String(t[m.upperBound...])))
            } else if t.range(of: #"^(-{3,}|\*{3,}|_{3,})$"#, options: .regularExpression) != nil {
                flush(); blocks.append(.rule)
            } else if let m = t.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
                flush(); blocks.append(.bullet(indent(raw), String(t[m.upperBound...])))
            } else if let m = t.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                flush()
                let num = t[m].prefix { $0.isNumber }
                blocks.append(.numbered(indent(raw), String(num), String(t[m.upperBound...])))
            } else if t.hasPrefix(">") {
                flush(); blocks.append(.quote(t.drop { $0 == ">" || $0 == " " }.description))
            } else {
                para.append(t)
            }
        }
        if let c = code { blocks.append(.code(c.joined(separator: "\n"))) }
        flush()
        return blocks
    }
}
