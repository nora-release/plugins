import Foundation

/// What a body is drawn from: Markdown, and between it what a person folds away, which Markdown has no way
/// to write.
indirect enum GitHubMarkdownPiece: Equatable {
    case text(String)
    case disclosure(title: String, pieces: [Self], isExpanded: Bool)
}

/// Writes a body's blocks as the Markdown Nora.ui draws.
struct GitHubMarkdownWriter {
    /// Whether the picture at an address can be had; one that can't is a link.
    let hasPicture: (String) -> Bool
    /// The footnotes, each written again under every stretch of text that refers to it.
    private var notes: [(label: String, text: String)] = []

    init(hasPicture: @escaping (String) -> Bool) { self.hasPicture = hasPicture }

    /// Nora.ui sets a picture on its own and starts afresh after it, as it does after a fold.
    private enum Line {
        case text(String)
        case picture(String)
        case fold(GitHubMarkdownPiece)
    }

    func pieces(_ blocks: [GitHubMarkdownBlock]) -> [GitHubMarkdownPiece] {
        var writer = self
        var body: [GitHubMarkdownBlock] = []
        for block in blocks {
            guard case let .footnote(label, children) = block else { body.append(block); continue }
            writer.notes.append((label, plainLines(children).joined(separator: " ")))
        }
        return writer.write(body)
    }

    private func plainLines(_ blocks: [GitHubMarkdownBlock]) -> [String] {
        lines(blocks).compactMap { if case let .text(text) = $0, !text.isEmpty { text } else { nil } }
    }

    private func write(_ blocks: [GitHubMarkdownBlock]) -> [GitHubMarkdownPiece] {
        var pieces: [GitHubMarkdownPiece] = []
        var text: [String] = []
        /// How far what follows a picture or a fold in a list is moved back: indented, it would be code.
        var shift = 0
        var isAfresh = false
        func flush() {
            let markdown = text.joined(separator: "\n").trimmingCharacters(in: .newlines)
            let notes = notes.filter { markdown.contains("[^\($0.label)]") }.map { "\n\n[^\($0.label)]: \($0.text)" }
            if !markdown.isEmpty { pieces.append(.text(markdown + notes.joined())) }
            text.removeAll()
        }
        func separate() {
            if text.last?.isEmpty == false { text.append("") }
        }
        for line in lines(blocks) {
            switch line {
            case let .text(line):
                let indentation = line.prefix { $0 == " " }.count
                if !line.isEmpty {
                    if isAfresh { separate() }
                    shift = isAfresh ? indentation : min(shift, indentation)
                    isAfresh = false
                }
                text.append(String(line.dropFirst(min(shift, indentation))))
            case let .picture(picture):
                separate()
                text.append(picture)
                isAfresh = true
            case let .fold(piece):
                flush()
                pieces.append(piece)
                isAfresh = true
            }
        }
        flush()
        return pieces
    }

    private func lines(_ blocks: [GitHubMarkdownBlock], inItem: Bool = false) -> [Line] {
        var output: [Line] = []
        var followsList = false, alternates = false
        for block in blocks {
            // Two lists one after another differ in their markers, or they would be one.
            alternates = followsList && block.isList && !alternates
            if !output.isEmpty, !(inItem && block.isList) { output.append(.text("")) }
            output += lines(block, alternates: alternates)
            followsList = block.isList
        }
        return output
    }

    private func lines(_ block: GitHubMarkdownBlock, alternates: Bool) -> [Line] {
        switch block {
        case let .paragraph(text): return paragraph(text)
        case let .heading(level, text): return heading(level: level, text)
        case let .code(language, text): return code(language: language, text)
        case let .picture(picture): return [self.picture(picture)]
        case let .quote(children): return quoted(lines(children))
        case let .callout(kind, children): return quoted([.text("[!\(kind)]")] + lines(children))
        case let .list(start, items):
            return items.enumerated().flatMap { index, item in
                self.item(item.children, marker: start.map { "\($0 + index)\(alternates ? ")" : ".") " } ?? (alternates ? "* " : "- "),
                          box: item.isDone.map { $0 ? "[x] " : "[ ] " } ?? "")
            }
        case let .table(table): return self.table(table).map(Line.text)
        case let .disclosure(title, children, isExpanded):
            return [.fold(.disclosure(title: title, pieces: pieces(children), isExpanded: isExpanded))]
        case .rule: return [.text("___")]
        case .footnote: return []
        }
    }

    private func paragraph(_ text: String) -> [Line] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { .text(literal($0.drop(while: \.isWhitespace))) }
    }

    /// A line of text that would open a list, a heading or a rule, or make a heading of the line before it.
    private func literal(_ line: Substring) -> String {
        if let marker = line.prefixMatch(of: /[0-9]{1,9}(?=[.)](\s|$))/) { return line[marker.range] + "\\" + line[marker.range.upperBound...] }
        let opensBlock = line.prefixMatch(of: /[-+](\s|$)|#{1,6}(\s|$)|[-=]+\s*$/) != nil
        return (opensBlock ? "\\" : "") + line
    }

    private func heading(level: Int, _ text: String) -> [Line] {
        let title = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return [] }
        // Marks at the end would close it.
        return [.text(String(repeating: "#", count: min(6, max(1, level))) + " " + title + (title.hasSuffix("#") ? " &#8203;" : ""))]
    }

    private func code(language: String?, _ text: String) -> [Line] {
        let longest = text.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
        let fence = String(repeating: "`", count: max(3, longest + 1))
        return ([fence + (language ?? "")] + text.components(separatedBy: "\n") + [fence]).map(Line.text)
    }

    /// Markdown has no way to say how large a picture is, so one that does is written as HTML.
    private func picture(_ picture: GitHubMarkdownPicture) -> Line {
        let name = picture.alt.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard hasPicture(picture.source) else {
            let label = name.isEmpty ? GHL("Image unavailable") : name
            return lines(GitHubMarkdownDocument.link(label, to: picture.link ?? picture.source), alternates: false).first ?? .text("")
        }
        func escaped(_ text: String, _ marks: String) -> String {
            text.reduce(into: "") { $0 += marks.contains($1) ? "\\\($1)" : String($1) }
        }
        var written = "![\(escaped(name, "\\[]"))](<\(escaped(picture.source, "\\<>"))>)"
        if picture.width != nil || picture.height != nil {
            let attributes = [("src", picture.source), ("alt", name), ("width", picture.width), ("height", picture.height)]
            written = "<img" + attributes.compactMap { name, value in value.map { " \(name)=\"\(attribute($0))\"" } }.joined() + ">"
        }
        return .picture(picture.link.map { "[\(written)](<\(escaped($0, "\\<>"))>)" } ?? written)
    }

    private func attribute(_ value: String) -> String {
        [("&", "&amp;"), ("\"", "&quot;"), ("<", "&lt;"), (">", "&gt;"), ("\n", " ")].reduce(value) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private func quoted(_ lines: [Line]) -> [Line] {
        lines.map { line in
            guard case let .text(text) = line else { return line }
            return .text(text.isEmpty ? ">" : "> " + text)
        }
    }

    private func item(_ blocks: [GitHubMarkdownBlock], marker: String, box: String = "") -> [Line] {
        var content = lines(blocks, inItem: true)
        var first = ""
        if case let .text(text)? = content.first {
            first = text
            content.removeFirst()
        }
        let indentation = String(repeating: " ", count: marker.count)
        return [.text(marker + box + first)] + content.map { line in
            guard case let .text(text) = line, !text.isEmpty else { return line }
            return .text(indentation + text)
        }
    }

    /// A table without headings takes its first row for them, as Markdown has no table without.
    private func table(_ table: GitHubMarkdownTable) -> [String] {
        let rows = (table.headers.isEmpty ? [] : [table.headers]) + table.rows
        guard let columns = rows.map(\.count).max(), columns > 0 else { return [] }
        func row(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: columns - cells.count)
            return "| " + padded.map(cell).joined(separator: " | ") + " |"
        }
        let rule = (0 ..< columns).map { column in
            switch column < table.alignments.count ? table.alignments[column] : .left {
            case .left: "---"
            case .center: ":-:"
            case .right: "--:"
            }
        }
        return [row(rows[0]), "| " + rule.joined(separator: " | ") + " |"] + rows.dropFirst().map(row)
    }

    private func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").split(whereSeparator: \.isNewline).joined(separator: "<br>")
    }
}

private extension GitHubMarkdownBlock {
    var isList: Bool {
        if case .list = self { true } else { false }
    }
}
