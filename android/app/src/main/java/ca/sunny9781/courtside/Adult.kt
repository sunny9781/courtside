package ca.sunny9781.courtside

/**
 * Names that mark a channel or category as 18+. Since 3.156 (Sunny) this only decides what starts out locked once the
 * parental PIN is switched on (`ChannelLock`); nothing is hidden because of its name any more. Keep the word list in step
 * with `AppModel.isAdult` in Shared/AppModel.swift. The app itself never shows the word "adult" (Sunny 2026-12-22).
 */
object Adult {
    fun matches(channel: Channel): Boolean = matches(channel.name) || matches(channel.categoryName)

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
