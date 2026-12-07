import Foundation

/*
 * Movies & Shows (3.35, Apple; Android 3.1): the provider's films and series ("video on demand"), in two tabs of their
 * own (Movies, TV Shows). The same models and rules as Android's Vod.kt, so both sort and show them the same way.
 * Film and episode addresses contain the login: never log them (items are named by id in the connection log).
 */

enum VodKind: String, Codable, Hashable {
    case movie = "MOVIE", series = "SERIES"
}

struct VodCategory: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: VodKind
    /// Unique across both tabs: "MOVIE:12".
    var key: String { kind.rawValue + ":" + id }
    /// The name as shown, without "Movies" / "Series" (the tab already says it): "Kurdish Movies" → Kurdish.
    let label: String

    init(id: String, name: String, kind: VodKind) {
        self.id = id
        self.name = name
        self.kind = kind
        label = vodLabel(name, kind)
    }
}

/// Words a category name drops in its tab (Android 3.27).
private let movieWordsRE = try! NSRegularExpression(pattern: #"(?i)(?<![\p{L}\p{N}])(movies?|films?|filmes?|pel[ií]culas?|vod)(?![\p{L}\p{N}])"#)
private let seriesWordsRE = try! NSRegularExpression(pattern: #"(?i)(?<![\p{L}\p{N}])(tv[\s-]*series|tv[\s-]*shows|s[eé]ries?|shows)(?![\p{L}\p{N}])"#)
private let emptyBracketsRE = try! NSRegularExpression(pattern: #"\(\s*\)|\[\s*]"#)
private let repeatedDashesRE = try! NSRegularExpression(pattern: #"\s*([\-–—|:])\s*([\-–—|:]\s*)+"#)
private let leftoversRE = try! NSRegularExpression(pattern: #"^[\s\-–—|:•·,/]+|[\s\-–—|:•·,/]+$"#)
private let spacesRE = try! NSRegularExpression(pattern: #"\s+"#)

extension NSRegularExpression {
    func replace(_ s: String, with template: String) -> String {
        stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// The capture groups of the first match (index 0 = the whole match), nil when it doesn't match.
    func groups(_ s: String) -> [String]? {
        guard let m = firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }
}

/// A category's name without the tab's own word, and without the dashes or bars left around it; never empty.
func vodLabel(_ name: String, _ kind: VodKind) -> String {
    var cut = (kind == .movie ? movieWordsRE : seriesWordsRE).replace(name, with: " ")
    cut = emptyBracketsRE.replace(cut, with: " ")
    cut = repeatedDashesRE.replace(cut, with: " $1 ")
    cut = leftoversRE.replace(cut, with: "")
    cut = spacesRE.replace(cut, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    return cut.count < 2 || !cut.contains(where: { $0.isLetter || $0.isNumber }) ? name : cut
}

/// Finder-style order, the same as Android's NaturalOrder: numbers before letters, "2" before "10".
enum NaturalOrder {
    static func compare(_ a: String, _ b: String) -> Int {
        let x = Array(a.utf16), y = Array(b.utf16)
        func digit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
        func lower(_ c: UInt16) -> UInt16 {
            guard let s = Unicode.Scalar(c) else { return c }
            let l = String(Character(s)).lowercased().utf16
            return l.count == 1 ? l.first! : c
        }
        var i = 0, j = 0
        while i < x.count && j < y.count {
            if digit(x[i]) && digit(y[j]) {
                var ei = i; while ei < x.count && digit(x[ei]) { ei += 1 }
                var ej = j; while ej < y.count && digit(y[ej]) { ej += 1 }
                let na = Array(x[i..<ei].drop(while: { $0 == 48 })), nb = Array(y[j..<ej].drop(while: { $0 == 48 }))
                if na.count != nb.count { return na.count - nb.count }
                for k in 0..<na.count where na[k] != nb[k] { return Int(na[k]) - Int(nb[k]) }
                i = ei; j = ej
            } else {
                let ca = lower(x[i]), cb = lower(y[j])
                if ca != cb { return Int(ca) - Int(cb) }
                i += 1; j += 1
            }
        }
        return (x.count - i) - (y.count - j)
    }

    static func less(_ a: String, _ b: String) -> Bool { compare(a, b) < 0 }
}
