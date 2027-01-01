import Foundation
import NaturalLanguage

/// Offline word & character segmentation engine powering the "分词选择" (Big Bang) mode
/// inside `SelectableTextSheetView`. Protects URLs, `@handles`, `IP:port`, and dotted versions
/// from being split while using Apple's offline `NLTokenizer` for Chinese/English word tokens.
public enum TextSegmentationHelper {
    public enum Granularity: String, CaseIterable, Equatable {
        case word
        case character
    }

    public struct Token: Identifiable, Equatable, Hashable {
        public let id: Int
        public let text: String
        public let paragraphIndex: Int

        public init(id: Int, text: String, paragraphIndex: Int) {
            self.id = id
            self.text = text
            self.paragraphIndex = paragraphIndex
        }
    }

    private static let protectedRegex: NSRegularExpression? = {
        let pattern = #"(https?://[^\s，。；！？、,]+|@[A-Za-z0-9_]+|\b\d{1,3}(?:\.\d{1,3}){3}(?::\d{1,5})?\b|\bv?\d+(?:\.\d+)+\b)"#
        return try? NSRegularExpression(pattern: pattern, options: [])
    }()

    public static func tokenize(_ input: String, granularity: Granularity) -> [Token] {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let paragraphs = normalized.components(separatedBy: "\n")
        var result: [Token] = []
        var nextId = 0

        for (pIdx, rawPara) in paragraphs.enumerated() {
            let trimmed = rawPara.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let pieces: [String]
            switch granularity {
            case .character:
                pieces = trimmed.compactMap { ch in
                    ch.isWhitespace ? nil : String(ch)
                }
            case .word:
                pieces = tokenizeParagraphWords(trimmed)
            }
            for piece in pieces where !piece.isEmpty {
                result.append(Token(id: nextId, text: piece, paragraphIndex: pIdx))
                nextId += 1
            }
        }
        return result
    }

    private static func tokenizeParagraphWords(_ para: String) -> [String] {
        guard let regex = protectedRegex else {
            return segmentChunkWithNL(para)
        }
        let nsPara = para as NSString
        let fullRange = NSRange(location: 0, length: nsPara.length)
        let matches = regex.matches(in: para, options: [], range: fullRange)
        guard !matches.isEmpty else {
            return segmentChunkWithNL(para)
        }

        var output: [String] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let prefix = nsPara.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output.append(contentsOf: segmentChunkWithNL(prefix))
            }
            let protected = nsPara.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
            if !protected.isEmpty {
                output.append(protected)
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < nsPara.length {
            let suffix = nsPara.substring(with: NSRange(location: cursor, length: nsPara.length - cursor))
            output.append(contentsOf: segmentChunkWithNL(suffix))
        }
        return output
    }

    private static func segmentChunkWithNL(_ chunk: String) -> [String] {
        guard !chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = chunk

        var output: [String] = []
        var lastEnd = chunk.startIndex

        tokenizer.enumerateTokens(in: chunk.startIndex..<chunk.endIndex) { range, _ in
            if range.lowerBound > lastEnd {
                appendNonWhitespaceSymbols(from: chunk[lastEnd..<range.lowerBound], into: &output)
            }
            let word = chunk[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !word.isEmpty {
                output.append(word)
            }
            lastEnd = range.upperBound
            return true
        }
        if lastEnd < chunk.endIndex {
            appendNonWhitespaceSymbols(from: chunk[lastEnd..<chunk.endIndex], into: &output)
        }
        return output
    }

    private static func appendNonWhitespaceSymbols(from slice: Substring, into output: inout [String]) {
        for ch in slice where !ch.isWhitespace {
            output.append(String(ch))
        }
    }

    public static func assemble(tokens: [Token], selectedIds: Set<Int>, smartSpacing: Bool) -> String {
        let picked = tokens.filter { selectedIds.contains($0.id) }
        guard !picked.isEmpty else { return "" }

        var out = ""
        for i in 0..<picked.count {
            let cur = picked[i]
            if i > 0 {
                let prev = picked[i - 1]
                if cur.paragraphIndex != prev.paragraphIndex {
                    out.append("\n")
                } else if smartSpacing && isLatinOrNumberToken(prev.text) && isLatinOrNumberToken(cur.text) {
                    out.append(" ")
                }
            }
            out.append(cur.text)
        }
        return out
    }

    private static func isLatinOrNumberToken(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        for scalar in s.unicodeScalars {
            let v = scalar.value
            let allowed = (0x30...0x39).contains(v) // 0-9
                || (0x41...0x5A).contains(v)        // A-Z
                || (0x61...0x7A).contains(v)        // a-z
                || v == 0x40 || v == 0x2E || v == 0x5F || v == 0x3A || v == 0x2F || v == 0x2B || v == 0x2D
            if !allowed { return false }
        }
        return true
    }
}
