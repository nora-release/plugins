import Foundation

/// A pull request's whole diff, for the files GitHub lists without their changes.
public enum GitHubPatch {
    /// The hunks of one file of a Git diff, or nil when it does not change the file's text.
    public static func file(_ path: String, in diff: String) -> String? {
        var lines: [Substring] = []
        var isFile = false, isHunk = false
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("diff --git ") {
                if !lines.isEmpty { break }
                isFile = false; isHunk = false
            } else if !isHunk, line.hasPrefix("--- ") || line.hasPrefix("+++ ") {
                isFile = isFile || name(of: line.dropFirst(4)) == path
            } else if isFile, line.hasPrefix("@@") || isHunk {
                isHunk = true
                lines.append(line)
            }
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The path of a `---` or `+++` line, which Git quotes when it is not plain ASCII.
    private static func name(of field: Substring) -> String {
        var name = String(field.prefix { $0 != "\t" })
        if name.hasPrefix("\""), name.hasSuffix("\""), name.count > 1 { name = unquoted(name.dropFirst().dropLast()) }
        return name.hasPrefix("a/") || name.hasPrefix("b/") ? String(name.dropFirst(2)) : name
    }

    private static func unquoted(_ text: Substring) -> String {
        var bytes: [UInt8] = []
        var rest = Array(text.utf8)[...]
        while let byte = rest.popFirst() {
            guard byte == UInt8(ascii: "\\"), let next = rest.first else { bytes.append(byte); continue }
            if let code = UInt8(String(decoding: rest.prefix(3), as: UTF8.self), radix: 8), rest.count >= 3 {
                bytes.append(code)
                rest = rest.dropFirst(3)
            } else {
                bytes.append([UInt8(ascii: "n"): 10, UInt8(ascii: "t"): 9][next] ?? next)
                rest = rest.dropFirst()
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
