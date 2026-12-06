package ca.sunny9781.courtside

import android.content.Context
import org.json.JSONObject
import java.text.Normalizer

/**
 * 3.22: the sorting dictionary (assets/sorting.json, made by android/sorting_dictionary.py, written by Claude, no
 * outside AI): place words → country folder, and genre, sports, streaming-service and quality words, in many languages.
 * VodGrouping asks it first and keeps its own rules as the backup. Loaded once, in the background, ~19 KB.
 */
object SortingDictionary {
    @Volatile var places: Map<String, String> = emptyMap(); private set
    @Volatile var genres: Set<String> = emptySet(); private set
    @Volatile var sports: Set<String> = emptySet(); private set
    @Volatile var services: Set<String> = emptySet(); private set
    @Volatile var quality: Set<String> = emptySet(); private set
    @Volatile var generic: Set<String> = emptySet(); private set
    @Volatile private var loaded = false

    fun load(context: Context) {
        if (loaded) return
        runCatching {
            val o = JSONObject(context.assets.open("sorting.json").bufferedReader().use { it.readText() })
            fromJson(o)
        }.onFailure { ConnLog.add("Sorting dictionary didn't load: ${it.javaClass.simpleName}") }
        loaded = true
    }

    fun fromJson(o: JSONObject) {
        val p = o.optJSONObject("places")
        places = p?.keys()?.asSequence()?.associateWith { p.getString(it) } ?: emptyMap()
        fun set(k: String) = o.optJSONArray(k)?.let { a -> (0 until a.length()).map { a.getString(it) }.toHashSet() } ?: emptySet()
        genres = set("genres"); sports = set("sports"); services = set("services"); quality = set("quality"); generic = set("generic")
    }

    /** Lowercase words without accents ("Películas Acción" → [peliculas, accion]); "+" kept off the end. */
    fun words(text: String): List<String> {
        val plain = Normalizer.normalize(text.lowercase(), Normalizer.Form.NFKD).filter { Character.getType(it) != Character.NON_SPACING_MARK.toInt() }
        return plain.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
    }

    /** Every 1–3 word phrase of a name, longest first: what the dictionary is looked up by. */
    fun phrases(text: String): List<String> {
        val w = words(text)
        val out = ArrayList<String>()
        for (n in 3 downTo 1) for (i in 0..w.size - n) out.add(w.subList(i, i + n).joinToString(" "))
        return out
    }

    fun place(text: String): String? = phrases(text).firstNotNullOfOrNull { places[it] }
    fun isGenre(text: String) = phrases(text).any { it in genres }
    fun isSports(text: String) = phrases(text).any { it in sports }
    fun isService(text: String) = phrases(text).any { it in services }
    fun isQuality(text: String) = phrases(text).any { it in quality }
}
