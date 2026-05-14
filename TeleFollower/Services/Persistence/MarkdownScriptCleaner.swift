import Foundation

enum MarkdownScriptCleaner {
    static func plainText(from markdown: String) -> String {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")

        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let closing = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            lines.removeSubrange(0...closing)
        }

        var output: [String] = []
        var inCodeFence = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence {
                continue
            }

            var line = rawLine
            line = replace(#"^\s{0,3}#{1,6}\s+"#, in: line, with: "")
            line = replace(#"^\s{0,3}>\s?"#, in: line, with: "")
            line = replace(#"^\s*[-*+]\s+\[[ xX]\]\s+"#, in: line, with: "")
            line = replace(#"^\s*[-*+]\s+"#, in: line, with: "")
            line = replace(#"^\s*\d+[.)]\s+"#, in: line, with: "")
            line = replace(#"!\[([^\]]*)\]\([^)]+\)"#, in: line, with: "$1")
            line = replace(#"\[([^\]]+)\]\([^)]+\)"#, in: line, with: "$1")
            line = line.replacingOccurrences(of: "`", with: "")
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "*", with: "")

            output.append(line.trimmingCharacters(in: .whitespaces))
        }

        return collapseBlankLines(output).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    private static func collapseBlankLines(_ lines: [String]) -> [String] {
        var result: [String] = []
        var blankCount = 0
        for line in lines {
            if line.isEmpty {
                blankCount += 1
                if blankCount <= 1 {
                    result.append(line)
                }
            } else {
                blankCount = 0
                result.append(line)
            }
        }
        return result
    }
}
