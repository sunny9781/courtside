package ca.sunny9781.courtside

/**
 * 3.121: a 4K channel's regular (HD) version, found by name: "4K: Sportsnet ONE" -> "Sportsnet ONE HD".
 * Providers often give their 4K channels no guide at all, while the HD version has one, so the matcher reads the
 * HD version's guide to tell which 4K channel carries a game (Sunny 2026-12-18: "4K: Sportsnet" showed NHL hockey
 * while "4K: Sportsnet ONE" had the Raptors). Kept word for word the same as FourKTwin.swift; scripts/fourk-twin checks both.
 */
object FourKTwin {
    /** Words that only say how the channel is sent, not which channel it is. */
    val qualityWords = setOf(
        "4k", "uhd", "2160p", "2160", "ᵁᴴᴰ", "ᵘʰᵈ", "⁴ᴷ", "⁴ᵏ", "fhd", "1080p", "1080", "ᶠᴴᴰ", "ᶠʰᵈ", "hd", "720p", "720",
        "sd", "480p", "hdr", "hdr10", "dv", "hevc", "h265", "h264", "50fps", "60fps", "fps", "raw"
    )
    /** A country tag in front of the name ("CA: Sportsnet ONE"). */
    val countryWords = setOf(
        "uk", "gb", "ca", "can", "canada", "us", "usa", "es", "it", "de", "fr", "au", "aus", "nz", "ie", "mx"
    )
    /** Regional feeds of one network ("Sportsnet Ontario", "Sportsnet Pacific"): used for a 4K channel when the
     *  network has no plain national channel to compare with. */
    val regionWords = listOf(
        "east", "west", "ontario", "pacific", "atlantic", "prairies", "central", "north", "south", "quebec"
    )

    /** The words that name the channel, with quality tags and a leading country tag left out, and "one" written "1". */
    fun base(name: String): List<String> {
        val words = Matcher.tokens(name).filter { it !in qualityWords }.toMutableList()
        if (words.size > 1 && words[0] in countryWords) words.removeAt(0)
        return words.map { if (it == "one") "1" else it }
    }

    fun key(name: String): String = base(name).joinToString(" ")

    /** The keys of the network's regional feeds, for a 4K channel with no exact HD version. */
    fun regionalKeys(name: String): List<String> {
        val k = key(name)
        return if (k.isEmpty()) emptyList() else regionWords.map { "$k $it" }
    }

    /** The first word of the name ("sportsnet"): 4K channels of the same network. */
    fun family(name: String): String = base(name).firstOrNull() ?: ""

    /** The HD versions of [fourK] among [candidates] (indexes): exact name match first, else its regional feeds. */
    fun twins(fourK: String, candidates: List<String>): List<Int> {
        val k = key(fourK)
        if (k.isEmpty()) return emptyList()
        val keys = candidates.map { key(it) }
        val exact = keys.indices.filter { keys[it] == k }
        if (exact.isNotEmpty()) return exact
        val regional = regionalKeys(fourK).toSet()
        return keys.indices.filter { keys[it] in regional }
    }
}
