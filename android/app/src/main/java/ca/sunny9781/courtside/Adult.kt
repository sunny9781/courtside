package ca.sunny9781.courtside

/**
 * 3.26: Settings › Adult content. One switch for every app: when it's on (the default), live categories and
 * channels, and movie and series categories, whose names look adult are left out everywhere (EPG, game streams,
 * search, Movies & Shows). Keep the word list in step with `AppModel.isAdult` in Shared/AppModel.swift.
 */
object Adult {
    private val words = listOf("adult", "xxx", "18+", "porn", "erotic")
    /** Not adult despite the word ("Adult Swim" is cartoons). */
    private val exceptions = listOf("adult swim")

    fun matches(name: String): Boolean {
        var n = name.lowercase()
        if (words.none { n.contains(it) }) return false
        for (e in exceptions) n = n.replace(e, "")
        return words.any { n.contains(it) }
    }
}
