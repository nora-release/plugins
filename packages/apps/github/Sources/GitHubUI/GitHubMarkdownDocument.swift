import Foundation
import SwiftSoup

enum GitHubMarkdownAlignment: Equatable, Hashable {
    case left, center, right
}

struct GitHubMarkdownTable: Hashable {
    let headers: [String]
    let rows: [[String]]
    let alignments: [GitHubMarkdownAlignment]
}

struct GitHubMarkdownItem: Equatable {
    /// Whether a task is done; nil for an item that is none.
    var isDone: Bool?
    var children: [GitHubMarkdownBlock]
}

struct GitHubMarkdownPicture: Equatable {
    var source: String
    var alt: String
    /// How large the body asks for it to be, as HTML says it.
    var width: String?
    var height: String?
    /// The page the link around it leads to.
    var link: String?
}

indirect enum GitHubMarkdownBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case code(language: String?, text: String)
    case picture(GitHubMarkdownPicture)
    case quote([Self])
    case callout(kind: String, children: [Self])
    case list(start: Int?, items: [GitHubMarkdownItem])
    case table(GitHubMarkdownTable)
    case disclosure(title: String, children: [Self], isExpanded: Bool)
    case footnote(label: String, children: [Self])
    case rule
}

/// A GitHub body as blocks. The text in them is Markdown of one form, whatever mix of Markdown and HTML it
/// was written in: only what is meant as a mark is one.
enum GitHubMarkdownDocument {
    static func parse(_ source: String) -> [GitHubMarkdownBlock] {
        let parser = Parser()
        return parser.restoringFormulas(parser.parse(parser.protectingFormulas(source.replacingOccurrences(of: "\r\n", with: "\n"))))
    }

    /// Plain text that leads to an address, as a paragraph.
    static func link(_ label: String, to destination: String) -> GitHubMarkdownBlock {
        let parser = Parser()
        return .paragraph(parser.link(parser.escape(label), to: destination))
    }

    /// The text of a title, which stands outside the Markdown Nora.ui draws.
    static func title(_ source: String) -> AttributedString {
        guard let text = try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(source)
        }
        var output = AttributedString()
        for run in text.runs where run.inlinePresentationIntent?.contains(.inlineHTML) != true { output += text[run.range] }
        return output
    }

    private final class Parser {
        private let maxDepth = 24
        private var literalHTMLCode: [String: [GitHubMarkdownBlock]] = [:]
        private var literalHTMLInlineCode: [String: String] = [:]
        private var formulas: [String] = []
        private let formulaMark = "NORAMATH\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))N"
        private let inlineMarkerExpression = try? NSRegularExpression(pattern: #"NORAINLINE[A-F0-9]{32}N[0-9]+END"#)
        /// Tags kept as they are, which Nora.ui draws.
        private let styleTags = ["b": "b", "strong": "b", "i": "i", "em": "i", "s": "del", "del": "del", "strike": "del",
                                 "sub": "sub", "sup": "sup", "ins": "ins", "u": "u", "mark": "mark", "kbd": "kbd"]
        private let ignoredTags: Set<String> = ["script", "style", "iframe", "object", "embed", "noscript", "template"]
        private let containerTags: Set<String> = ["div", "section", "article", "main", "header", "footer", "aside", "p", "figure", "figcaption", "dl", "dt", "dd"]

        func parse(_ source: String, depth: Int = 0) -> [GitHubMarkdownBlock] {
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
            guard depth < maxDepth else { return [.paragraph(escape(source))] }
            let prepared = prepareHTML(source, depth: depth)
            return GitHubMarkdownSyntax.parse(prepared.source).flatMap { convert($0, replacements: prepared.blocks, depth: depth) }
        }

        private func convert(_ node: GitHubMarkdownSyntax.Block, replacements: [String: [GitHubMarkdownBlock]], depth: Int) -> [GitHubMarkdownBlock] {
            guard depth < maxDepth else { return [.paragraph(flatten(node))] }
            func inside(_ children: [GitHubMarkdownSyntax.Block]) -> [GitHubMarkdownBlock] {
                children.flatMap { convert($0, replacements: replacements, depth: depth + 1) }
            }
            switch node {
            case let .paragraph(content):
                let key = inline(content).trimmingCharacters(in: .whitespacesAndNewlines)
                return replacements[key] ?? literalHTMLCode[key] ?? paragraph(content)
            case let .heading(level, content): return [.heading(level: level, text: inline(content))]
            case let .code(language, content):
                return [.code(language: language, text: content.hasSuffix("\n") ? String(content.dropLast()) : content)]
            case let .html(content): return htmlBlocks(content, depth: depth + 1)
            case let .quote(children):
                var blocks = inside(children)
                guard case let .paragraph(text)? = blocks.first, let callout = callout(text) else { return [.quote(blocks)] }
                if callout.text.isEmpty { blocks.removeFirst() } else { blocks[0] = .paragraph(callout.text) }
                return [.callout(kind: callout.kind, children: blocks)]
            case let .list(start, items):
                return [.list(start: start, items: items.map { .init(isDone: $0.isDone, children: inside($0.children)) })]
            case let .table(alignments, rows):
                let cells = rows.map { $0.map(inline) }
                guard let headers = cells.first else { return [] }
                return [.table(.init(headers: headers, rows: Array(cells.dropFirst()), alignments: alignments))]
            case let .footnote(label, children): return [.footnote(label: label, children: inside(children))]
            case .rule: return [.rule]
            }
        }

        /// `link` is where the link around all of them leads.
        private func paragraph(_ nodes: [GitHubMarkdownSyntax.Inline], link: String? = nil) -> [GitHubMarkdownBlock] {
            var output: [GitHubMarkdownBlock] = []
            var prose: [GitHubMarkdownSyntax.Inline] = []
            func flush() {
                let value = inline(prose)
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    output.append(.paragraph(link.map { self.link(value.trimmingCharacters(in: .whitespacesAndNewlines), to: $0) } ?? value))
                }
                prose.removeAll()
            }
            for node in linked(nodes) {
                switch node {
                case let .image(source, children):
                    flush(); output.append(.picture(.init(source: source, alt: plain(children), link: link.flatMap(page))))
                case let .link(destination, children) where children.contains(where: isPicture):
                    flush(); output += paragraph(children, link: destination)
                case let .html(value) where htmlTag(value)?.name == "img":
                    flush()
                    if let image = (try? SwiftSoup.parseBodyFragment(value))?.body()?.getChildNodes().first as? Element {
                        output.append(.picture(picture(image, link: link)))
                    }
                default: prose.append(node)
                }
            }
            flush()
            return output
        }

        private func isPicture(_ node: GitHubMarkdownSyntax.Inline) -> Bool {
            switch node {
            case .image: true
            case let .html(value): htmlTag(value)?.name == "img"
            default: false
            }
        }

        private func picture(_ image: Element, link: String?) -> GitHubMarkdownPicture {
            func attribute(_ name: String) -> String? { (try? image.attr(name)).flatMap { $0.isEmpty ? nil : $0 } }
            return .init(source: attribute("src") ?? "", alt: attribute("alt") ?? "", width: attribute("width"), height: attribute("height"), link: link.flatMap(page))
        }

        /// The nodes with each `<a href>` among them, and what it holds, made the link it is.
        private func linked(_ nodes: [GitHubMarkdownSyntax.Inline]) -> [GitHubMarkdownSyntax.Inline] {
            var output: [GitHubMarkdownSyntax.Inline] = []
            var opening: (destination: String, start: Int)?
            for node in nodes {
                guard case let .html(value) = node, let tag = htmlTag(value), tag.name == "a" else { output.append(node); continue }
                if tag.isClosing {
                    if let link = opening {
                        let children = output[link.start...].flatMap { if case let .link(_, children) = $0 { children } else { [$0] } }
                        output.replaceSubrange(link.start..., with: children.isEmpty ? [] : [.link(destination: link.destination, children)])
                    }
                    opening = nil
                } else if let element = (try? SwiftSoup.parseBodyFragment(value))?.body()?.getChildNodes().first as? Element,
                          let destination = try? element.attr("href"), !destination.isEmpty {
                    opening = (destination, output.count)
                }
            }
            return output
        }

        private func flatten(_ node: GitHubMarkdownSyntax.Block) -> String {
            switch node {
            case let .paragraph(content), let .heading(_, content): inline(content)
            case let .code(_, content), let .html(content): codeSpan(content)
            case let .table(_, rows): rows.map { $0.map(inline).joined(separator: " · ") }.joined(separator: "\n")
            case let .quote(children), let .footnote(_, children): children.map(flatten).joined(separator: "\n")
            case let .list(_, items): items.flatMap(\.children).map(flatten).joined(separator: "\n")
            case .rule: ""
            }
        }

        func inline(_ nodes: [GitHubMarkdownSyntax.Inline]) -> String {
            var output = ""
            var hiddenTag: String?
            var codeTag: String?
            var codeText = ""
            for node in linked(nodes) {
                if case let .html(value) = node {
                    if let tag = htmlTag(value), ignoredTags.contains(tag.name) {
                        if tag.isClosing, hiddenTag == tag.name {
                            hiddenTag = nil
                        } else if !tag.isClosing {
                            hiddenTag = tag.name
                        }
                        continue
                    }
                    if let tag = htmlTag(value), ["code", "samp"].contains(tag.name) {
                        if tag.isClosing, codeTag == tag.name {
                            output += codeSpan(codeText)
                            codeText = ""
                            codeTag = nil
                        } else if !tag.isClosing {
                            codeTag = tag.name
                        }
                        continue
                    }
                    if codeTag != nil {
                        codeText += value; continue
                    }
                    if let tag = htmlTag(value), let style = styleTags[tag.name] {
                        if hiddenTag == nil { output += tag.isClosing ? "</\(style)>" : "<\(style)>" }
                        continue
                    }
                    if hiddenTag == nil {
                        output += htmlInline(value)
                    }
                    continue
                }
                guard hiddenTag == nil else { continue }
                if codeTag != nil {
                    switch node {
                    case let .text(value), let .code(value): codeText += value
                    case .lineBreak: codeText += "\n"
                    default: codeText += plain([node])
                    }
                    continue
                }
                switch node {
                case let .text(value): output += escape(value)
                case .lineBreak: output += "\n"
                case let .code(value): output += codeSpan(value)
                case let .emphasis(children): output += "*\(inline(children))*"
                case let .strong(children): output += "**\(inline(children))**"
                case let .strikethrough(children): output += "~~\(inline(children))~~"
                case let .link(destination, children):
                    output += link(inline(children), to: destination)
                case let .image(source, children):
                    output += escape(imageLabel(source: source, fallback: plain(children)))
                case let .footnote(label): output += "[^\(label)]"
                case .html: break
                }
            }
            if codeTag != nil {
                output += codeSpan(codeText)
            }
            return output
        }

        /// What inline nodes say, without their marks.
        private func plain(_ nodes: [GitHubMarkdownSyntax.Inline]) -> String {
            nodes.map { node in
                switch node {
                case let .text(value), let .code(value): value
                case .lineBreak: " "
                case let .emphasis(children), let .strong(children), let .strikethrough(children), let .link(_, children), let .image(_, children): plain(children)
                case .html, .footnote: ""
                }
            }.joined()
        }

        /// Text put together from HTML, in the form the rest of the document is in.
        private func settled(_ source: String) -> String {
            GitHubMarkdownSyntax.parse(source).map { node in
                switch node {
                case let .paragraph(content), let .heading(_, content): inline(content)
                default: escape(source)
                }
            }.joined(separator: "\n")
        }

        private func callout(_ text: String) -> (kind: String, text: String)? {
            guard text.hasPrefix("&#91;!"), let end = text.range(of: "\\]") else { return nil }
            let kind = text[..<end.lowerBound].dropFirst("&#91;!".count).uppercased()
            guard ["NOTE", "TIP", "IMPORTANT", "WARNING", "CAUTION"].contains(kind) else { return nil }
            return (kind, text[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines))
        }

        /// Marks that are meant as text. `\[` and `$` would open a formula, so these are written as entities.
        func escape(_ source: String) -> String {
            source.reduce(into: "") { result, character in
                switch character {
                case "[": result += "&#91;"
                case "$": result += "&#36;"
                case "&": result += "&amp;"
                case "\\", "`", "*", "_", "]", "<", ">", "~": result += "\\\(character)"
                default: result.append(character)
                }
            }
        }

        /// An address that may be opened: a page, or an address to write to.
        private func page(_ destination: String) -> String? {
            guard let scheme = destination.split(separator: ":").first?.lowercased(), ["https", "http", "mailto"].contains(scheme) else { return nil }
            return destination
        }

        /// A link; what points at no page stays its label.
        func link(_ label: String, to destination: String) -> String {
            guard let destination = page(destination), !label.isEmpty else { return label }
            let encoded = destination.reduce(into: "") { result, character in
                if let byte = character.asciiValue, " ()<>[]\\|$\n\t".contains(character) { result += String(format: "%%%02X", byte) } else { result.append(character) }
            }
            return "[\(label)](\(encoded))"
        }

        /// Formulas are set aside while the rest is read: what looks like a mark in one is none. A dollar opens
        /// one as on GitHub, after a space or a bracket and before what isn't a space, and prices have none.
        func protectingFormulas(_ source: String) -> String {
            guard source.contains("$") else { return source }
            let code = GitHubMarkdownSyntax.regions(source).filter { $0.kind == .code }.map(\.range) + codeSpans(source).map(\.range)
            var output = ""
            var cursor = source.startIndex
            for match in Self.formula?.matches(in: source, range: NSRange(source.startIndex..., in: source)) ?? [] {
                func group(_ name: String) -> Substring? { Range(match.range(withName: name), in: source).map { source[$0] } }
                guard let range = Range(match.range, in: source) else { continue }
                let display = group("display"), quoted = group("quoted")
                guard !code.contains(where: { quoted == nil ? $0.overlaps(range) : $0.contains(range.lowerBound) }) else { continue }
                let body = (display ?? quoted ?? group("inline") ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
                guard body.contains(/[A-Za-z\\^_{}=+*\/]/) else { continue }
                output += source[cursor ..< range.lowerBound] + "\(formulaMark)\(formulas.count)END"
                formulas.append(display == nil ? "$\(body)$" : "$$\(body)$$")
                cursor = range.upperBound
            }
            return output + source[cursor...]
        }

        private static let formula = try? NSRegularExpression(
            pattern: #"(?<![^\s(\[{"'*_,:;>-])(?:\$\$(?<display>(?:(?!\n\s*\n)[^$])+)\$\$|\$`(?<quoted>[^`\n]+)`\$|\$(?<inline>[^\s$`](?:[^$\n`]*[^\s$\\`])?)\$)(?![\w$])"#
        )

        func restoringFormulas(_ blocks: [GitHubMarkdownBlock]) -> [GitHubMarkdownBlock] {
            guard !formulas.isEmpty else { return blocks }
            return blocks.map { $0.mapped { text in
                guard text.contains(formulaMark) else { return text }
                return formulas.indices.reversed().reduce(text) { $0.replacingOccurrences(of: "\(formulaMark)\($1)END", with: formulas[$1]) }
            } }
        }

        private func codeSpan(_ text: String) -> String {
            let text = text.replacingOccurrences(of: "\n", with: " ")
            let longest = text.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
            let fence = String(repeating: "`", count: longest + 1)
            let padding = text.hasPrefix("`") || text.hasSuffix("`") || text.hasPrefix(" ") && text.hasSuffix(" ") ? " " : ""
            return "\(fence)\(padding)\(text)\(padding)\(fence)"
        }

        private func imageLabel(source: String, fallback: String = "") -> String {
            if !fallback.isEmpty {
                return fallback
            }
            guard let url = URL(string: source) else { return "—" }
            let name = url.deletingPathExtension().lastPathComponent
            if !name.isEmpty, name.count < 64, !name.allSatisfy(\.isNumber) {
                return name
            }
            return url.host ?? "—"
        }

        private struct PreparedHTML {
            let source: String
            let blocks: [String: [GitHubMarkdownBlock]]
        }

        private func prepareHTML(_ source: String, depth: Int) -> PreparedHTML {
            let regions = GitHubMarkdownSyntax.regions(source)
            guard regions.contains(where: { $0.kind == .html }) else { return .init(source: source, blocks: [:]) }
            let codeRanges = regions.filter { $0.kind == .code }.map(\.range) + codeSpans(source).map(\.range)
            var cursor = source.startIndex
            var result = ""
            var replacements: [String: [GitHubMarkdownBlock]] = [:]
            let nonce = "NORAHTML\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
            for range in regions.filter({ $0.kind == .html }).map(\.range) {
                guard range.lowerBound >= cursor else { continue }
                let end = htmlBlockEnd(source, range: range, codeRanges: codeRanges)
                guard end > range.lowerBound else { continue }
                result += source[cursor ..< range.lowerBound]
                let key = "\(nonce)\(replacements.count)"
                let fragment = String(source[range.lowerBound ..< end])
                replacements[key] = htmlBlocks(fragment, depth: depth + 1)
                result += "\n\n\(key)\n\n"
                cursor = end
            }
            result += source[cursor...]
            return .init(source: result, blocks: replacements)
        }

        private struct HTMLTag {
            let name: String
            let isClosing: Bool
            let isSelfClosing: Bool
        }

        private func htmlTag(_ text: String) -> HTMLTag? {
            guard let expression = try? NSRegularExpression(pattern: #"^<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9:-]*)"#),
                  let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let nameRange = Range(match.range(at: 2), in: text),
                  let closingRange = Range(match.range(at: 1), in: text) else { return nil }
            return .init(name: text[nameRange].lowercased(), isClosing: !text[closingRange].isEmpty, isSelfClosing: text.hasSuffix("/>"))
        }

        private func htmlBlockEnd(_ source: String, range: Range<String.Index>, codeRanges: [Range<String.Index>]) -> String.Index {
            let fragment = String(source[range])
            let trimmed = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let first = tagEnd(trimmed, start: trimmed.startIndex).flatMap({ htmlTag(String(trimmed[..<$0])) }), ["details", "table", "div", "section", "article", "pre", "script", "style", "blockquote", "ul", "ol"].contains(first.name),
                  !first.isClosing, !first.isSelfClosing,
                  let expression = try? NSRegularExpression(pattern: #"<!--[\s\S]*?-->|<(?:(?:\"[^\"]*\")|(?:'[^']*')|[^'\">])*>"#) else { return range.upperBound }
            var nesting = 0
            for match in expression.matches(in: source, range: NSRange(range.lowerBound..., in: source)) {
                guard let tokenRange = Range(match.range, in: source),
                      !codeRanges.contains(where: { $0.contains(tokenRange.lowerBound) }),
                      let tag = htmlTag(String(source[tokenRange])), tag.name == first.name else { continue }
                if tag.isClosing {
                    nesting -= 1
                } else if !tag.isSelfClosing {
                    nesting += 1
                }
                if nesting == 0 {
                    return tokenRange.upperBound
                }
            }
            return first.name == "details" ? source.endIndex : range.upperBound
        }

        private func htmlBlocks(_ source: String, depth: Int) -> [GitHubMarkdownBlock] {
            var protectedSource = ""
            var cursor = source.startIndex
            let nonce = "NORACODE\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
            for range in GitHubMarkdownSyntax.regions(source).filter({ $0.kind == .code }).map(\.range) {
                protectedSource += source[cursor ..< range.lowerBound]
                let key = "\(nonce)\(literalHTMLCode.count)"
                literalHTMLCode[key] = GitHubMarkdownSyntax.parse(String(source[range])).flatMap { convert($0, replacements: [:], depth: depth) }
                protectedSource += "\n\n\(key)\n\n"
                cursor = range.upperBound
            }
            protectedSource += source[cursor...]
            protectedSource = protectInlineCode(protectedSource)
            guard let document = try? SwiftSoup.parseBodyFragment(protectedSource), let body = document.body() else { return [] }
            return htmlNodes(body.getChildNodes(), depth: depth)
        }

        private struct CodeSpan {
            let range: Range<String.Index>
            let text: String
        }

        private func codeSpans(_ source: String) -> [CodeSpan] {
            var spans: [CodeSpan] = []
            var cursor = source.startIndex
            while cursor < source.endIndex {
                if source[cursor] == "<", let end = tagEnd(source, start: cursor) {
                    cursor = end
                    continue
                }
                guard source[cursor] == "`" else { cursor = source.index(after: cursor); continue }
                var before = cursor
                var escapes = 0
                while before > source.startIndex {
                    before = source.index(before: before)
                    guard source[before] == "\\" else { break }
                    escapes += 1
                }
                let opening = cursor
                while cursor < source.endIndex, source[cursor] == "`" {
                    cursor = source.index(after: cursor)
                }
                guard escapes.isMultiple(of: 2) else { continue }
                let count = source.distance(from: opening, to: cursor)
                var closing = cursor
                while closing < source.endIndex {
                    guard let run = source[closing...].firstIndex(of: "`") else { break }
                    var end = run
                    while end < source.endIndex, source[end] == "`" {
                        end = source.index(after: end)
                    }
                    if source.distance(from: run, to: end) == count {
                        let candidate = String(source[opening ..< end])
                        if case let .paragraph(content)? = GitHubMarkdownSyntax.parse(candidate).first,
                           content.count == 1, case let .code(text) = content[0]
                        {
                            spans.append(.init(range: opening ..< end, text: codeSpan(text)))
                            cursor = end
                        }
                        break
                    }
                    closing = end
                }
            }
            return spans
        }

        private func tagEnd(_ source: String, start: String.Index) -> String.Index? {
            let next = source.index(after: start)
            guard next < source.endIndex, source[next].isLetter || "/!?".contains(source[next]) else { return nil }
            var cursor = next
            var quote: Character?
            while cursor < source.endIndex {
                let character = source[cursor]
                if let current = quote {
                    if character == current {
                        quote = nil
                    }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    return source.index(after: cursor)
                }
                cursor = source.index(after: cursor)
            }
            return nil
        }

        private func protectInlineCode(_ source: String) -> String {
            let nonce = "NORAINLINE\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
            var output = ""
            var cursor = source.startIndex
            for span in codeSpans(source) {
                output += source[cursor ..< span.range.lowerBound]
                let key = "\(nonce)N\(literalHTMLInlineCode.count)END"
                literalHTMLInlineCode[key] = span.text
                output += key
                cursor = span.range.upperBound
            }
            output += source[cursor...]
            return output
        }

        private func restoreInlineCode(_ source: String) -> String {
            guard source.contains("NORAINLINE"), let expression = inlineMarkerExpression else { return source }
            var output = ""
            var cursor = source.startIndex
            for match in expression.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                guard let range = Range(match.range, in: source) else { continue }
                output += source[cursor ..< range.lowerBound]
                output += literalHTMLInlineCode[String(source[range])] ?? String(source[range])
                cursor = range.upperBound
            }
            output += source[cursor...]
            return output
        }

        /// Text of an element, which goes on to be read as Markdown: what was written as `&lt;` is no tag there either.
        private func markup(_ node: TextNode) -> String {
            restoreInlineCode(node.getWholeText().replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;"))
        }

        private func htmlNodes(_ nodes: [Node], depth: Int) -> [GitHubMarkdownBlock] {
            guard depth < maxDepth else {
                let text = nodes.map { plainHTML($0) }.joined()
                return text.isEmpty ? [] : [.paragraph(escape(text))]
            }
            var output: [GitHubMarkdownBlock] = []
            var prose = ""
            func flush() {
                output += parse(prose, depth: depth + 1)
                prose = ""
            }
            for node in nodes {
                if let text = node as? TextNode {
                    prose += markup(text); continue
                }
                guard let element = node as? Element else { continue }
                let tag = element.tagNameNormal()
                guard !ignoredTags.contains(tag) else { continue }
                switch tag {
                case "details":
                    flush()
                    let summary = element.getChildNodes().compactMap { $0 as? Element }.first { $0.tagNameNormal() == "summary" }
                    let title = summary.map { settled(htmlInlineNodes($0.getChildNodes())) }.flatMap { $0.isEmpty ? nil : $0 } ?? GHL("Details")
                    let children = element.getChildNodes().filter { $0 !== summary }
                    output.append(.disclosure(title: title, children: htmlNodes(children, depth: depth + 1), isExpanded: element.hasAttr("open")))
                case "table":
                    flush()
                    output += htmlTable(element, depth: depth)
                case "pre":
                    flush()
                    output.append(.code(language: nil, text: plainHTML(element)))
                case "blockquote":
                    flush()
                    output.append(.quote(htmlNodes(element.getChildNodes(), depth: depth + 1)))
                case "ul", "ol":
                    flush()
                    let items = element.getChildNodes().compactMap { $0 as? Element }.filter { $0.tagNameNormal() == "li" }
                    let start = tag == "ol" ? Int((try? element.attr("start")) ?? "") ?? 1 : nil
                    output.append(.list(start: start, items: items.map { .init(children: htmlNodes($0.getChildNodes(), depth: depth + 1)) }))
                case "img":
                    flush()
                    let link = sequence(first: element, next: { $0.parent() }).first { $0.tagNameNormal() == "a" }
                    output.append(.picture(picture(element, link: try? link?.attr("href"))))
                case "hr": flush(); output.append(.rule)
                case "h1", "h2", "h3", "h4", "h5", "h6":
                    flush()
                    output.append(.heading(level: Int(tag.dropFirst()) ?? 3, text: settled(htmlInlineNodes(element.getChildNodes()))))
                default:
                    if containerTags.contains(tag) || isPicture(element) {
                        flush()
                        output += htmlNodes(element.getChildNodes(), depth: depth + 1)
                    } else {
                        prose += htmlInlineNode(element)
                    }
                }
            }
            flush()
            return output
        }

        /// Whether an element, such as a link, holds a picture and nothing to read.
        private func isPicture(_ element: Element) -> Bool {
            guard ["a", "picture", "center", "span"].contains(element.tagNameNormal()), let pictures = try? element.select("img"), !pictures.isEmpty() else { return false }
            return plainHTML(element).allSatisfy(\.isWhitespace)
        }

        private func htmlTable(_ element: Element, depth: Int) -> [GitHubMarkdownBlock] {
            func rows(_ node: Node) -> [Element] {
                var output: [Element] = []
                var pending = [node]
                while let current = pending.popLast() {
                    guard let element = current as? Element else { continue }
                    if element.tagNameNormal() == "tr" {
                        output.append(element); continue
                    }
                    pending += element.getChildNodes().compactMap { $0 as? Element }.filter { $0.tagNameNormal() != "table" }.reversed()
                }
                return output
            }
            let rowElements = rows(element)
            let rowCells = rowElements.map { row in row.getChildNodes().compactMap { $0 as? Element }.filter { ["th", "td"].contains($0.tagNameNormal()) } }
            let cells = rowCells.map { $0.map { settled(htmlInlineNodes($0.getChildNodes()).trimmingCharacters(in: .whitespacesAndNewlines)) } }
            guard let first = cells.first else { return htmlNodes(element.getChildNodes(), depth: depth + 1) }
            guard cells.count <= 500, cells.allSatisfy({ $0.count <= 32 }) else {
                return [.paragraph(cells.map { $0.joined(separator: " · ") }.joined(separator: "\n"))]
            }
            let hasHeader = rowCells.first?.contains { $0.tagNameNormal() == "th" } == true
            let alignments: [GitHubMarkdownAlignment] = (rowCells.first ?? []).map { cell in
                let alignment = ((try? cell.attr("align")) ?? "").lowercased()
                let style = ((try? cell.attr("style")) ?? "").replacingOccurrences(of: " ", with: "").lowercased()
                if alignment == "center" || style.contains("text-align:center") {
                    return .center
                }
                if alignment == "right" || style.contains("text-align:right") {
                    return .right
                }
                return .left
            }
            return [.table(.init(headers: hasHeader ? first : [], rows: hasHeader ? Array(cells.dropFirst()) : cells, alignments: alignments))]
        }

        private func htmlInline(_ source: String) -> String {
            guard let body = (try? SwiftSoup.parseBodyFragment(source))?.body() else { return "" }
            return htmlInlineNodes(body.getChildNodes())
        }

        private func htmlInlineNodes(_ nodes: [Node], depth: Int = 0) -> String {
            guard depth < maxDepth else { return escape(nodes.map { plainHTML($0) }.joined()) }
            return nodes.map { htmlInlineNode($0, depth: depth + 1) }.joined()
        }

        private func htmlInlineNode(_ node: Node, depth: Int = 0) -> String {
            if let text = node as? TextNode {
                return markup(text)
            }
            guard let element = node as? Element else { return "" }
            let tag = element.tagNameNormal()
            guard !ignoredTags.contains(tag) else { return "" }
            guard depth < maxDepth else { return escape(plainHTML(element)) }
            let children = htmlInlineNodes(element.getChildNodes(), depth: depth + 1)
            if let style = styleTags[tag] { return styled(children, style) }
            switch tag {
            case "br": return "\n"
            case "code", "samp": return codeSpan(plainHTML(element))
            case "img":
                let alt = (try? element.attr("alt")) ?? ""
                // A picture described as nothing is only there for its looks.
                if alt.isEmpty, element.hasAttr("alt") { return "" }
                let title = (try? element.attr("title")) ?? ""
                let source = (try? element.attr("src")) ?? ""
                let parentLink = element.parent()?.tagNameNormal() == "a" ? ((try? element.parent()?.attr("href")) ?? "") : ""
                return escape(imageLabel(source: source.isEmpty ? parentLink : source, fallback: alt.isEmpty ? title : alt))
            case "a":
                if !children.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let href = (try? element.attr("href")) ?? ""
                    let label = children.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                    return link(label.trimmingCharacters(in: .whitespaces), to: href)
                }
                return escape(imageLabel(source: (try? element.attr("href")) ?? ""))
            default: return children
            }
        }

        /// A tag begins and ends in one paragraph, and never stands alone on a line, where it would open a
        /// block of HTML.
        private func styled(_ children: String, _ tag: String) -> String {
            let text = children.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return children }
            let lines = text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.joined(separator: "\n")
            return (children.first?.isWhitespace == true ? " " : "") + "<\(tag)>\(lines)</\(tag)>" + (children.last?.isWhitespace == true ? " " : "")
        }

        private func plainHTML(_ node: Node) -> String {
            var output = ""
            var pending = [node]
            while let current = pending.popLast() {
                if let text = current as? TextNode {
                    output += restoreInlineCode(text.getWholeText())
                    continue
                }
                guard let element = current as? Element, !ignoredTags.contains(element.tagNameNormal()) else { continue }
                pending += element.getChildNodes().reversed()
            }
            return output
        }
    }
}

private extension GitHubMarkdownBlock {
    /// The block with each of its texts changed.
    func mapped(_ change: (String) -> String) -> Self {
        func each(_ blocks: [Self]) -> [Self] { blocks.map { $0.mapped(change) } }
        return switch self {
        case let .paragraph(text): .paragraph(change(text))
        case let .heading(level, text): .heading(level: level, text: change(text))
        case let .code(language, text): .code(language: language, text: change(text))
        case let .picture(picture):
            .picture(.init(source: change(picture.source), alt: change(picture.alt), width: picture.width, height: picture.height, link: picture.link.map(change)))
        case let .quote(children): .quote(each(children))
        case let .callout(kind, children): .callout(kind: kind, children: each(children))
        case let .list(start, items): .list(start: start, items: items.map { .init(isDone: $0.isDone, children: each($0.children)) })
        case let .table(table): .table(.init(headers: table.headers.map(change), rows: table.rows.map { $0.map(change) }, alignments: table.alignments))
        case let .disclosure(title, children, isExpanded): .disclosure(title: change(title), children: each(children), isExpanded: isExpanded)
        case let .footnote(label, children): .footnote(label: label, children: each(children))
        case .rule: .rule
        }
    }
}
