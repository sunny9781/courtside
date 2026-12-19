import Foundation

/// 3.121: a 4K channel's regular (HD) version, found by name: "4K: Sportsnet ONE" -> "Sportsnet ONE HD".
/// Providers often give their 4K channels no guide at all, while the HD version has one, so the matcher reads the
/// HD version's guide to tell which 4K channel carries a game (Sunny 2026-12-18: "4K: Sportsnet" showed NHL hockey
/// while "4K: Sportsnet ONE" had the Raptors). Kept word for word the same as FourKTwin.kt; scripts/fourk-twin checks both.
enum FourKTwin {
    /// Words that only say how the channel is sent, not which channel it is.
    static let qualityWords: Set<String> = [
        "4k", "uhd", "2160p", "2160", "ᵁᴴᴰ", "ᵘʰᵈ", "⁴ᴷ", "⁴ᵏ", "fhd", "1080p", "1080", "ᶠᴴᴰ", "ᶠʰᵈ", "hd", "720p", "720",
        "sd", "480p", "hdr", "hdr10", "dv", "hevc", "h265", "h264", "50fps", "60fps", "fps", "raw"
    ]
    /// A country tag in front of the name ("CA: Sportsnet ONE").
    static let countryWords: Set<String> = [
        "uk", "gb", "ca", "can", "canada", "us", "usa", "es", "it", "de", "fr", "au", "aus", "nz", "ie", "mx"
    ]
    /// Regional feeds of one network ("Sportsnet Ontario", "Sportsnet Pacific"): used for a 4K channel when the network
    /// has no plain national channel to compare with.
    static let regionWords: [String] = [
        "east", "west", "ontario", "pacific", "atlantic", "prairies", "central", "north", "south", "quebec"
    ]

    /// The words that name the channel, with quality tags and a leading country tag left out, and "one" written "1".
    static func base(_ name: String) -> [String] {
        var words = Matcher.tokens(name).filter { !qualityWords.contains($0) }
        if words.count > 1, countryWords.contains(words[0]) { words.removeFirst() }
        return words.map { $0 == "one" ? "1" : $0 }
    }

    static func key(_ name: String) -> String { base(name).joined(separator: " ") }

    /// The keys of the network's regional feeds, for a 4K channel with no exact HD version.
    static func regionalKeys(_ name: String) -> [String] {
        let k = key(name)
        return k.isEmpty ? [] : regionWords.map { k + " " + $0 }
    }

    /// The first word of the name ("sportsnet"): 4K channels of the same network.
    static func family(_ name: String) -> String { base(name).first ?? "" }

    /// The HD versions of `fourK` among `candidates` (indexes): exact name match first, else its regional feeds.
    static func twins(of fourK: String, among candidates: [String]) -> [Int] {
        let k = key(fourK)
        guard !k.isEmpty else { return [] }
        let keys = candidates.map(key)
        let exact = keys.indices.filter { keys[$0] == k }
        if !exact.isEmpty { return exact }
        let regional = Set(regionalKeys(fourK))
        return keys.indices.filter { regional.contains(keys[$0]) }
    }
}
