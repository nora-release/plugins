import cmark_gfm
import cmark_gfm_extensions
import Foundation

/// Markdown as GitHub itself reads it, with cmark-gfm.
enum GitHubMarkdownSyntax {
    struct Item {
        /// Whether a task is done; nil for an item that is none.
        let isDone: Bool?
        let children: [Block]
    }

    indirect enum Block {
        case paragraph([Inline])
        case heading(level: Int, [Inline])
        case code(language: String?, String)
        case html(String)
        case quote([Block])
        case list(start: Int?, items: [Item])
        case table(alignments: [GitHubMarkdownAlignment], rows: [[[Inline]]])
        case footnote(label: String, [Block])
        case rule
    }

    indirect enum Inline {
        case text(String), code(String), html(String), lineBreak
        case emphasis([Inline]), strong([Inline]), strikethrough([Inline])
        case link(destination: String, [Inline])
        case image(source: String, [Inline])
        case footnote(label: String)
    }

    /// Where the document's code and its blocks of HTML stand in the source, but for what is in a list or a quote.
    struct Region {
        enum Kind { case code, html }
        let kind: Kind
        let range: Range<String.Index>
    }

    static func parse(_ source: String) -> [Block] {
        document(source) { root in root.children.compactMap(\.block) }
    }

    static func regions(_ source: String) -> [Region] {
        let lines = Lines(source)
        return document(source) { root in
            root.children.compactMap { node in
                let kinds: [String: Region.Kind] = ["code_block": .code, "html_block": .html]
                guard let kind = kinds[node.name] else { return nil }
                let start = Int(cmark_node_get_start_line(node)), column = Int(cmark_node_get_start_column(node))
                // The last line of a comment is not in the end cmark gives, but it is in the text.
                if kind == .html {
                    let count = node.literal.split(separator: "\n", omittingEmptySubsequences: false).count - (node.literal.hasSuffix("\n") ? 1 : 0)
                    return Region(kind: kind, range: lines.range(from: start, column: column, to: start + count - 1, column: source.utf8.count))
                }
                return Region(kind: kind, range: lines.range(from: start, column: column, to: Int(cmark_node_get_end_line(node)), column: Int(cmark_node_get_end_column(node))))
            }
        }
    }

    private static let registered: Void = cmark_gfm_core_extensions_ensure_registered()

    private static func document<Value>(_ source: String, read: (UnsafeMutablePointer<cmark_node>) -> [Value]) -> [Value] {
        _ = registered
        guard let parser = cmark_parser_new(CMARK_OPT_FOOTNOTES) else { return [] }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tasklist"] {
            if let syntax = cmark_find_syntax_extension(name) { cmark_parser_attach_syntax_extension(parser, syntax) }
        }
        var source = source
        source.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) { cmark_parser_feed(parser, $0.baseAddress, $0.count) }
        }
        guard let root = cmark_parser_finish(parser) else { return [] }
        defer { cmark_node_free(root) }
        return read(root)
    }

    /// The source by line, which is how cmark tells where a block stands: its columns count bytes from one,
    /// and the last is the block's.
    private struct Lines {
        let source: String
        private let starts: [String.Index]

        init(_ source: String) {
            self.source = source
            let bytes = source.utf8
            starts = [source.startIndex] + bytes.indices.filter { bytes[$0] == UInt8(ascii: "\n") }.map(bytes.index(after:))
        }

        func range(from line: Int, column: Int, to endLine: Int, column endColumn: Int) -> Range<String.Index> {
            let start = index(line: line, offset: column - 1), end = index(line: endLine, offset: endColumn)
            return start ..< max(start, end)
        }

        private func index(line: Int, offset: Int) -> String.Index {
            guard starts.indices.contains(line - 1) else { return source.endIndex }
            let end = starts.indices.contains(line) ? source.utf8.index(before: starts[line]) : source.endIndex
            let index = source.utf8.index(starts[line - 1], offsetBy: max(0, offset), limitedBy: end) ?? end
            return index.samePosition(in: source) ?? end
        }
    }
}

private extension UnsafeMutablePointer<cmark_node> {
    var name: String {
        // cmark has no names for these.
        switch cmark_node_get_type(self) {
        case CMARK_NODE_FOOTNOTE_DEFINITION: "footnote_definition"
        case CMARK_NODE_FOOTNOTE_REFERENCE: "footnote_reference"
        default: String(cString: cmark_node_get_type_string(self))
        }
    }
    var literal: String { cmark_node_get_literal(self).map(String.init(cString:)) ?? "" }
    var url: String { cmark_node_get_url(self).map(String.init(cString:)) ?? "" }
    var children: [Self] { Array(sequence(first: cmark_node_first_child(self), next: { cmark_node_next($0) }).prefix { $0 != nil }).compactMap(\.self) }
    /// Text that cmark took apart at what might have been a mark is one again.
    var inlines: [GitHubMarkdownSyntax.Inline] {
        children.compactMap(\.inline).reduce(into: []) { result, next in
            if case let .text(text) = next, case let .text(earlier)? = result.last { result[result.count - 1] = .text(earlier + text) } else { result.append(next) }
        }
    }

    var block: GitHubMarkdownSyntax.Block? {
        switch name {
        case "paragraph": .paragraph(inlines)
        case "heading": .heading(level: Int(cmark_node_get_heading_level(self)), inlines)
        case "code_block":
            .code(language: cmark_node_get_fence_info(self).map(String.init(cString:)).flatMap { $0.isEmpty ? nil : $0 }, literal)
        case "html_block": .html(literal)
        case "block_quote": .quote(children.compactMap(\.block))
        case "list":
            .list(start: cmark_node_get_list_type(self) == CMARK_ORDERED_LIST ? Int(cmark_node_get_list_start(self)) : nil, items: children.map(\.item))
        case "table": .table(alignments: alignments, rows: children.map { $0.children.map(\.inlines) })
        case "thematic_break": .rule
        case "footnote_definition": .footnote(label: literal, children.compactMap(\.block))
        default: nil
        }
    }

    private var inline: GitHubMarkdownSyntax.Inline? {
        switch name {
        case "text": .text(literal)
        case "softbreak", "linebreak": .lineBreak
        case "code": .code(literal)
        case "html_inline": .html(literal)
        case "emph": .emphasis(inlines)
        case "strong": .strong(inlines)
        case "strikethrough": .strikethrough(inlines)
        case "link": .link(destination: url, inlines)
        case "image": .image(source: url, inlines)
        case "footnote_reference": cmark_node_parent_footnote_def(self).map { .footnote(label: $0.literal) }
        default: nil
        }
    }

    /// In a quote cmark leaves a task's box in its text.
    private var item: GitHubMarkdownSyntax.Item {
        var blocks = children.compactMap(\.block)
        if name == "tasklist" { return .init(isDone: cmark_gfm_extensions_get_tasklist_item_checked(self), children: blocks) }
        guard case var .paragraph(content)? = blocks.first, case let .text(text)? = content.first,
              let box = text.prefixMatch(of: /\[([ xX])\](\s+|$)/) else { return .init(isDone: nil, children: blocks) }
        content[0] = .text(String(text[box.range.upperBound...]))
        blocks[0] = .paragraph(content)
        return .init(isDone: box.output.1 != " ", children: blocks)
    }

    private var alignments: [GitHubMarkdownAlignment] {
        let count = Int(cmark_gfm_extensions_get_table_columns(self))
        guard let values = cmark_gfm_extensions_get_table_alignments(self) else { return [] }
        return (0 ..< count).map { values[$0] == UInt8(ascii: "c") ? .center : values[$0] == UInt8(ascii: "r") ? .right : .left }
    }
}
