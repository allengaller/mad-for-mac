import Foundation

/// Tiny fuzzy matcher for the quick-open palette: case-insensitive
/// subsequence matching with simple positional scoring.
enum FuzzyMatcher {
    /// Score for `query` against `candidate`; nil when it does not match.
    /// Direct substring matches outrank subsequence matches; earlier and
    /// longer matches rank higher within each class.
    static func score(query: String, candidate: String) -> Int? {
        let q = query.lowercased()
        let c = candidate.lowercased()
        guard !q.isEmpty else { return 0 }

        if let range = c.range(of: q) {
            let position = c.distance(from: c.startIndex, to: range.lowerBound)
            return 1000 - position * 2 + q.count
        }

        var queryIndex = q.startIndex
        var lastMatch = -1
        var bonus = 0
        for (offset, character) in c.enumerated() {
            guard queryIndex < q.endIndex, character == q[queryIndex] else { continue }
            if lastMatch == offset - 1 { bonus += 4 }
            if offset == 0 || c[c.index(c.startIndex, offsetBy: offset - 1)] == "/" { bonus += 6 }
            lastMatch = offset
            queryIndex = q.index(after: queryIndex)
            if queryIndex == q.endIndex { break }
        }
        guard queryIndex == q.endIndex else { return nil }
        return q.count + bonus
    }
}