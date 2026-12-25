import SwiftUI

/*
 French and Spanish (3.173, Sunny). Text written straight into views is translated by the system from
 l10n/fr.lproj and es.lproj (made by scripts/l10n-apple.py from l10n/translations.tsv, the file Android reads too).
 `tr()` does the same for text that's put together in code, with `{}` standing for the part that changes.
 Anything not listed (channel names, programme titles) is shown as it is.
*/
enum Tr {
    static let names = [("en", "English"), ("fr", "Français"), ("es", "Español")]

    /// The language the app opened in.
    static let lang: String = {
        let code = String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2))
        return names.contains { $0.0 == code } ? code : "en"
    }()

    /// Takes effect the next time the app opens (how Apple's own per-app language works).
    static func choose(_ code: String) {
        UserDefaults.standard.set([code], forKey: "AppleLanguages")
    }

    private struct Template {
        let head: String, tail: String
        let regex: NSRegularExpression
        let out: String
    }

    private static let table: (exact: [String: String], templates: [Template]) = {
        var exact: [String: String] = [:]
        var templates: [(Int, Template)] = []
        let column = lang == "fr" ? 1 : 2
        guard lang != "en", let url = Bundle.main.url(forResource: "translations", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ([:], []) }
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let cells = line.components(separatedBy: "|")
            guard cells.count == 3 else { continue }
            let english = cells[0].replacingOccurrences(of: "\\n", with: "\n")
            let out = cells[column].replacingOccurrences(of: "\\n", with: "\n")
            // `{#}` only takes a number, so "S{#} E{#}" can't catch a channel called "Sportsnet East".
            let pieces = english.replacingOccurrences(of: "{#}", with: "{}").components(separatedBy: "{}")
            let kinds = english.components(separatedBy: "{").dropFirst().map { $0.hasPrefix("#") ? "([0-9][0-9.,:]*)" : "(.+?)" }
            if pieces.count == 1 {
                exact[english] = out
            } else if pieces.joined().filter(\.isLetter).count >= 2,
                      let regex = try? NSRegularExpression(
                        pattern: "^" + pieces.enumerated().map { i, p in NSRegularExpression.escapedPattern(for: p) + (i < kinds.count ? kinds[i] : "") }.joined() + "$",
                        options: .dotMatchesLineSeparators) {
                templates.append((pieces.joined().count, Template(head: pieces[0], tail: pieces[pieces.count - 1], regex: regex, out: out)))
            }
        }
        // The most particular template first.
        return (exact, templates.sorted { $0.0 > $1.0 }.map(\.1))
    }()

    private static let cache = NSCache<NSString, NSString>()

    static func text(_ s: String) -> String {
        guard lang != "en", !s.isEmpty else { return s }
        if let done = cache.object(forKey: s as NSString) { return done as String }
        var out = find(s)
        if out == nil {
            let parts = s.components(separatedBy: " · ")
            if parts.count > 1 { out = parts.map { find($0) ?? $0 }.joined(separator: " · ") }
        }
        cache.setObject((out ?? s) as NSString, forKey: s as NSString)
        return out ?? s
    }

    private static func find(_ s: String) -> String? {
        if let hit = table.exact[s] { return hit }
        for t in table.templates where s.hasPrefix(t.head) && s.hasSuffix(t.tail) {
            let ns = s as NSString
            guard let m = t.regex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { continue }
            var parts = (1..<m.numberOfRanges).map { i -> String in
                let part = ns.substring(with: m.range(at: i))
                return table.exact[part] ?? part
            }
            var out = t.out
            // {2} and {1} first (a language that puts them the other way round), then {} in order.
            for (i, part) in parts.enumerated() { out = out.replacingOccurrences(of: "{\(i + 1)}", with: part) }
            while let gap = out.range(of: "{}"), !parts.isEmpty { out.replaceSubrange(gap, with: parts.removeFirst()) }
            return out
        }
        return nil
    }
}

/// Text made in code, in the app's language. Anything that isn't a String passes through untouched.
func tr(_ s: String) -> String { Tr.text(s) }
func tr<T>(_ other: T) -> T { other }

/// The Language row in Settings (all three Apple apps).
struct LanguagePicker: View {
    @State private var chosen = Tr.lang

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(tr("App language"), selection: $chosen) {
                ForEach(Tr.names, id: \.0) { code, name in Text(verbatim: name).tag(code) }
            }
            .onChange(of: chosen) { Tr.choose(chosen) }
            if chosen != Tr.lang {
                Text("Close the app and open it again to finish.").foregroundStyle(Theme.muted)
            }
            Text("Channel and show names stay as your provider sends them.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
}
