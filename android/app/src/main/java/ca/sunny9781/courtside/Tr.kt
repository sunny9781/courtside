package ca.sunny9781.courtside

import android.content.Context
import android.content.res.Resources
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.util.Locale

/**
 * The app's words in French and Spanish (3.173, Sunny). The code stays written in English; what's about to be shown is
 * looked up in Shared/l10n/translations.tsv (shared with the Apple apps), one "English|Français|Español" per line, `{}`
 * standing for a part that changes (`{2}` puts the second part first). Anything not listed (channel names, programme
 * titles) is shown as it is.
 */
object Tr {
    private const val KEY = "language"
    val names = listOf("en" to "English", "fr" to "Français", "es" to "Español")

    /** "en", "fr" or "es"; reading it redraws what's on screen when it changes. */
    var lang by mutableStateOf("en")
        private set

    private class Template(val head: String, val tail: String, val regex: Regex, val out: String)
    private class Table(val exact: Map<String, String>, val caps: Map<String, String>, val templates: List<Template>)

    private var app: Context? = null
    private val tables = HashMap<String, Table>()
    private val cache = object : LinkedHashMap<String, String>(256, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>?) = size > 3000
    }

    fun init(context: Context) {
        app = context.applicationContext
        val saved = prefs()?.getString(KEY, null)
        // Never chosen: the device's own language when it's one of the three.
        val device = Resources.getSystem().configuration.locales[0]?.language.orEmpty()
        use(saved ?: device.takeIf { d -> names.any { it.first == d } } ?: "en")
    }

    fun choose(code: String) {
        prefs()?.edit()?.putString(KEY, code)?.apply()
        use(code)
    }

    private fun prefs() = app?.getSharedPreferences("language", Context.MODE_PRIVATE)

    private fun use(code: String) {
        synchronized(cache) { cache.clear() }
        lang = code
        // Day and month names follow (dates in addresses all say Locale.US).
        val device = Resources.getSystem().configuration.locales[0] ?: Locale.CANADA
        val supported = names.any { it.first == device.language }
        // A device in some other language keeps its own style while the app is in English.
        Locale.setDefault(if (device.language == code || (code == "en" && !supported)) device else Locale(code, "CA"))
    }

    fun tr(text: String): String {
        val code = lang
        if (code == "en" || text.isBlank()) return text
        synchronized(cache) {
            cache[text]?.let { return it }
            val table = table(code) ?: return text
            val out = find(table, text) ?: text.split(" · ").takeIf { it.size > 1 }
                ?.joinToString(" · ") { find(table, it) ?: it } ?: text
            cache[text] = out
            return out
        }
    }

    private fun find(table: Table, text: String): String? {
        table.exact[text]?.let { return it }
        val bare = text.trim()
        if (bare != text) table.exact[bare]?.let { return text.replace(bare, it) }
        // Headings written in capitals.
        if (text.none { it.isLowerCase() }) table.caps[text]?.let { return it }
        for (t in table.templates) {
            if (text.length < t.head.length + t.tail.length || !text.startsWith(t.head) || !text.endsWith(t.tail)) continue
            val match = t.regex.matchEntire(text) ?: continue
            val parts = match.groupValues.drop(1).map { table.exact[it] ?: it }
            var next = 0
            return Regex("\\{(\\d?)\\}").replace(t.out) { m ->
                val i = m.groupValues[1].toIntOrNull()?.minus(1) ?: next++
                parts.getOrElse(i) { "" }
            }
        }
        return null
    }

    private fun table(code: String): Table? = tables[code] ?: runCatching {
        val column = if (code == "fr") 1 else 2
        val exact = HashMap<String, String>()
        val caps = HashMap<String, String>()
        val templates = ArrayList<Pair<Int, Template>>()
        app!!.assets.open("translations.tsv").bufferedReader().forEachLine { line ->
            val cells = line.split('|')
            if (cells.size != 3 || line.startsWith("#")) return@forEachLine
            val english = cells[0].replace("\\n", "\n")
            val out = cells[column].replace("\\n", "\n")
            if ("{}" in english || "{#}" in english) {
                // `{#}` only takes a number, so "S{#} E{#}" can't catch a channel called "Sportsnet East".
                val slot = Regex("\\{#?\\}")
                val pieces = english.split(slot)
                val kinds = slot.findAll(english).map { if (it.value == "{#}") "([0-9][0-9.,:]*)" else "(.+?)" }.toList()
                val letters = pieces.sumOf { p -> p.count { it.isLetter() } }
                if (letters >= 2) templates.add(pieces.sumOf { it.length } to Template(pieces.first(), pieces.last(),
                    Regex(pieces.mapIndexed { i, p -> Regex.escape(p) + kinds.getOrElse(i) { "" } }.joinToString(""), RegexOption.DOT_MATCHES_ALL), out))
            } else {
                exact[english] = out
                caps[english.uppercase(Locale.US)] = out.uppercase(Locale(code))
            }
        }
        // The most particular template first.
        Table(exact, caps, templates.sortedByDescending { it.first }.map { it.second })
    }.getOrNull()?.also { tables[code] = it }
}
