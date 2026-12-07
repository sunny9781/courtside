package ca.sunny9781.courtside

/**
 * 3.8 (Sunny): tidies a provider's film or show categories for the Movies / TV Shows left panel, from their names
 * alone, so it works the same for any provider:
 * - Favourites first (hold select / press and hold to add or remove one). Until you change them, the New releases
 *   categories ("New Releases", "Latest", "Recently Added"…) are the favourites.
 * - Folders of like categories: Genres, Countries (› each country › its categories: India › "Movies - Punjabi",
 *   "Hindi Movies"…; 3.10), Streaming services, 4K & 3D (a folder only when at least two categories fall in it; a
 *   lone one stays loose, a country with one category sits straight in Countries).
 * - Everything else after the folders, A–Z (numbers in order: "2" before "10").
 * A country or language that labels most of the categories ("EN | Action", "EN | Comedy"…) is the provider's main
 * one: those aren't put in Countries but sorted by the rest of their name (EN | Action → Genres).
 */
object VodGrouping {
    sealed class Row(val key: String) {
        /** A folder: its rows (sub-folders or categories) and every category under it. */
        class Folder(key: String, val name: String, val rows: List<Row>) : Row(key) {
            val cats: List<VodCategory> = rows.flatMap { if (it is Folder) it.cats else listOf((it as Cat).cat) }
        }
        class Cat(val cat: VodCategory) : Row(cat.key)
    }

    class Result(val top: List<VodCategory>, val rows: List<Row>) {
        /** The folders a category sits in, outermost first (to open them when that category is selected). */
        fun foldersOf(catKey: String?): List<Row.Folder> {
            fun walk(rows: List<Row>): List<Row.Folder>? {
                for (r in rows) if (r is Row.Folder && r.cats.any { it.key == catKey }) return listOf(r) + (walk(r.rows) ?: emptyList())
                return null
            }
            return walk(rows) ?: emptyList()
        }
    }

    const val GENRES = "Genres"
    const val SPORTS = "Sports"
    const val COUNTRIES = "Countries"
    const val SERVICES = "Streaming services"
    const val QUALITY = "4K & 3D"
    private val folderOrder = listOf(GENRES, COUNTRIES, SPORTS, SERVICES, QUALITY)

    private val nonWord = Regex("[^\\p{L}\\p{N}+]+")
    private fun words(text: String) = text.lowercase().split(nonWord).map { it.trimEnd('+') }.filter { it.isNotEmpty() }

    private val newPhrases = listOf("new release", "new releases", "latest", "recently added", "just added", "new arrivals",
        "new movies", "new films", "new series", "new shows", "new episodes", "nouveautés", "nouveautes", "estrenos",
        "lançamentos", "lancamentos", "neuerscheinungen", "novità", "yeni")

    fun isNewReleases(name: String): Boolean {
        val lower = name.lowercase()
        if (newPhrases.any { lower.contains(it) }) return true
        val w = words(Categories.split(name).second)
        return w.firstOrNull() == "new" || w == listOf("new")
    }

    private val genreWords = setOf(
        "action", "adventure", "animation", "animated", "anime", "cartoon", "cartoons", "comedy", "comedies", "crime",
        "documentary", "documentaries", "docs", "drama", "dramas", "family", "fantasy", "history", "historical",
        "horror", "kids", "children", "musical", "music", "mystery", "romance", "romantic", "sci", "scifi", "science",
        "thriller", "thrillers", "war", "western", "westerns", "biography", "biopic", "sport", "sports", "christmas",
        "holiday", "superhero", "superheroes", "teen", "reality", "talk", "stand", "standup", "suspense", "classic",
        "classics", "martial", "bollywood", "nollywood", "telenovela", "telenovelas", "novelas", "soap", "soaps",
        "dubbed", "accion", "acción", "comedia", "terror", "infantil", "familia", "aventura", "suspenso", "animacion",
        "animación", "documental", "documentales", "romantica", "romántica", "guerra", "comédie", "drame", "horreur",
        "familial", "jeunesse", "dessin", "dessins", "komödie", "krimi", "kinder", "aksiyon", "komedi", "korku", "dram",
    )
    private val genrePhrases = listOf("sci-fi", "sci fi", "science fiction", "stand-up", "stand up", "true crime",
        "film noir", "martial arts", "kung fu", "kung-fu", "kungfu")

    private val serviceWords = setOf("netflix", "disney", "hbo", "max", "hulu", "apple", "prime", "amazon", "paramount",
        "peacock", "starz", "showtime", "crave", "britbox", "acorn", "shudder", "crunchyroll", "mubi", "discovery",
        "mgm", "amc", "fx", "nat", "youtube", "tubi", "pluto", "osn", "shahid", "zee5", "hotstar", "viaplay", "canal",
        "movistar", "globoplay", "skyshowtime", "now", "stan", "binge", "videoland", "ziggo", "rtl", "sky")

    private fun isGenre(text: String): Boolean {
        val lower = text.lowercase()
        return SortingDictionary.isGenre(text) || words(text).any { it in genreWords } || genrePhrases.any { lower.contains(it) }
    }

    private fun isService(text: String): Boolean {
        if (SortingDictionary.isService(text)) return true
        val w = words(text)
        // "Max" or "Now" alone are too common as words: only as the whole name or with "+"/"tv".
        return w.any { it in serviceWords && it !in setOf("max", "now", "sky", "nat", "apple", "prime", "canal", "fx", "rtl", "amc") } ||
            w.firstOrNull() in setOf("max", "now", "sky", "apple", "prime", "canal", "fx", "rtl", "amc") && w.size <= 3 ||
            text.lowercase().contains("nat geo") || text.lowercase().contains("apple tv") || text.lowercase().contains("prime video")
    }

    /**
     * Language words as film and show categories use them, anywhere in the name ("Movies - Kannada", "Tamil Dubbed"),
     * and the country folder each goes in (India › Punjabi, Hindi…). Languages with no one country keep their own name.
     */
    private val languages: Map<String, String> = """
        India=kannada,malayalam,marathi,gujarati,odia,oriya,punjabi,tamil,telugu,hindi,bhojpuri,bollywood,tollywood,kollywood,desi;
        Bangladesh=bengali,bangla;Pakistan=urdu,pakistani;Nepal=nepali;Sri Lanka=sinhala,sinhalese;Afghanistan=pashto,dari,afghan;
        Iran=persian,farsi,iranian;Kurdish=kurdish;Arabic=arabic,arab,khaleeji;Turkey=turkish,turkce,türkçe,dizi,diziler;
        Armenia=armenian;Israel=hebrew,israeli;Greece=greek;Albania=albanian,shqip;Russia=russian;Ukraine=ukrainian;
        Poland=polish,polski;Czechia=czech;Hungary=hungarian;Romania=romanian;Bulgaria=bulgarian;Serbia=serbian;
        Croatia=croatian;Bosnia=bosnian;Slovenia=slovenian;Macedonia=macedonian;Balkan=balkan,yugoslav,exyu;
        Germany=german,deutsch,deutsche;France=french,francais,français;Italy=italian,italiano,italiani;
        Spain=spanish,espanol,español,castellano;Latino=latino,latina,latam;Mexico=mexican;
        Portugal=portuguese,portugues,português;Brazil=brazilian,brasileiro,brasil;Netherlands=dutch,nederlands;
        Sweden=swedish,svenska;Norway=norwegian,norsk;Denmark=danish,dansk;Finland=finnish,suomi;Iceland=icelandic;
        Nordic=nordic,scandinavian;Korea=korean;Japan=japanese;China=chinese,mandarin;
        Hong Kong=cantonese;Taiwan=taiwanese;Thailand=thai;Vietnam=vietnamese;Philippines=filipino,tagalog,pinoy;
        Indonesia=indonesian;Malaysia=malay;Somalia=somali;Ethiopia=amharic;Kenya=swahili;South Africa=afrikaans;
        Africa=african,nollywood,nigerian,ghanaian;Caribbean=caribbean;English=english
    """.trimIndent().replace("\n", "").split(';').filter { it.contains('=') }.flatMap { e ->
        val (name, tokens) = e.split('=', limit = 2)
        tokens.split(',').map { it.trim() to name.trim() }
    }.toMap()

    /** Short capitals that look like country codes but aren't, in "XX - …". */
    private val notCodes = setOf("TV", "HD", "SD", "FHD", "UHD", "VOD", "NEW", "TOP", "ALL", "KID", "DOC", "PPV", "BOX",
        "MIX", "OLD", "HOT", "BEST", "VIP", "AZ", "XXX", "MP4", "MKV")
    private val codeDash = Regex("""^\[?([A-Z]{2,3})\]?\s*[-–—]\s*(.+)$""")
    private val dashCode = Regex("""^(.+?)\s*[-–—(\[]\s*([A-Z]{2,3})[)\]]?\s*$""")

    /** A two- or three-letter code as a country ("TR" → Turkey), checked the way EPG categories are. */
    private fun code(c: String): Categories.Country? =
        if (c in notCodes) null else Categories.country("$c | x")?.takeIf { it.rest == "x" }

    /**
     * The country (or language) a category is for, wherever it is in the name, and the name without it: a language
     * word ("Movies - Kannada" → India), a prefix ("ARG | Acción", "[FR] Films"), a code before or after a dash
     * ("TR - Diziler", "Series - KR"), or a country after a dash ("Movies - Brazil").
     */
    fun place(name: String): Pair<String, String>? {
        val country = Categories.country(name)
        // 3.22: the sorting dictionary first (countries, languages, demonyms, film industries in many spellings).
        SortingDictionary.place(name)?.let { return canonical(it) to (country?.rest ?: name) }
        val w = words(name)
        // A language word wins over the general reading ("Punjabi Movies" is India, "Latino" stays Latino).
        w.firstNotNullOfOrNull { languages[it] }?.let { c -> return canonical(c) to (country?.rest ?: name) }
        country?.let { return it.name to it.rest }
        codeDash.find(name.trim())?.let { m -> code(m.groupValues[1])?.let { return it.name to m.groupValues[2].trim() } }
        dashCode.find(name.trim())?.let { m -> code(m.groupValues[2])?.let { return it.name to m.groupValues[1].trim() } }
        // 3.13: any country or language the phone itself knows by name, anywhere in the name ("Movies India",
        // "Jordan Series", "South Korea Drama"): longest phrases first.
        for (n in 3 downTo 1) for (i in 0..w.size - n) {
            world[w.subList(i, i + n).joinToString(" ")]?.let { return it to name }
        }
        return null
    }

    /** One spelling per country, the EPG's where it has one ("United States" → USA). */
    private fun canonical(n: String): String =
        Categories.country(n)?.name ?: n.substringAfterLast(' ').takeIf { it != n }?.let { Categories.country(it)?.name } ?: n

    /**
     * 3.13: every country and language name Android knows (in English, from its own locale data, so nothing listed
     * here by hand), lowercase → folder. A language goes under the country that's its home ("spanish" → Spain,
     * "turkish" → Turkey) when the locale data says so, else under its own name ("Arabic").
     */
    private val world: Map<String, String> by lazy {
        val m = HashMap<String, String>()
        val en = java.util.Locale.ENGLISH
        fun clean(n: String) = n.substringBefore(" (").substringBefore(" SAR").trim()
        for (cc in java.util.Locale.getISOCountries()) {
            val n = clean(java.util.Locale("", cc).getDisplayCountry(en))
            if (n.length >= 4 && !n.equals(cc, true)) m[words(n).joinToString(" ")] = canonical(n)
        }
        val countriesOf = java.util.Locale.getAvailableLocales().filter { it.country.length == 2 }
            .groupBy({ it.language }, { it.country }).mapValues { it.value.distinct() }
        for (lc in java.util.Locale.getISOLanguages()) {
            val ln = clean(java.util.Locale(lc).getDisplayLanguage(en))
            if (ln.length < 4 || ln.equals(lc, true)) continue
            val key = words(ln).joinToString(" ")
            if (key in m || key in notPlaces) continue
            val cs = countriesOf[lc].orEmpty()
            val home = when {
                lc.uppercase() in cs -> java.util.Locale("", lc.uppercase()).getDisplayCountry(en)
                cs.size == 1 -> java.util.Locale("", cs[0]).getDisplayCountry(en)
                else -> ln
            }
            m[key] = canonical(clean(home))
        }
        notPlaces.forEach { m.remove(it) }
        m
    }

    /** Country or language names that are mostly something else in a category name. */
    private val notPlaces = setOf("georgia", "jersey", "chad", "guinea", "niger", "sign",
        "english", "interlingua", "interlingue", "volapük", "esperanto", "latin", "romansh", "sango", "manx")

    private fun isQuality(text: String): Boolean {
        val w = words(text)
        return SortingDictionary.isQuality(text) || Categories.isUHD(text) || "3d" in w || "hdr" in w || "dolby" in w
    }

    private val byName = Comparator<VodCategory> { a, b -> NaturalOrder.compare(a.label.lowercase(), b.label.lowercase()) }

    /** Group Categories off: favourites, then every category A–Z. */
    fun flat(cats: List<VodCategory>, favourites: Set<String>): Result {
        val (top, rest) = cats.partition { it.key in favourites }
        return Result(top.sortedWith(compareBy<VodCategory> { !isNewReleases(it.name) }.then(byName)), rest.sortedWith(byName).map { Row.Cat(it) })
    }

    /** Where "Move to folder" can put a category: a folder name, "Countries/<country>", or "" (no folder). */
    val moveTargets = listOf(GENRES, SPORTS, SERVICES, QUALITY)

    fun isSportsName(name: String) = CategoryGrouping.isSports(name) || SortingDictionary.isSports(name)

    fun build(kind: VodKind, cats: List<VodCategory>, favourites: Set<String>, moved: Map<String, String> = emptyMap()): Result {
        val places = HashMap<String, Pair<String, String>?>()
        for (c in cats) places[c.key] = place(c.name)
        // The provider's main language or country: on more than half the categories. Those stay out of Countries.
        // (Only an English-speaking one: a provider that's mostly Spanish still gets a Spain folder.)
        val main = places.values.filterNotNull().groupingBy { it.first }.eachCount()
            .maxByOrNull { it.value }?.takeIf { it.value * 2 > cats.size }?.key
            ?.takeIf { it in setOf("USA", "UK", "Canada", "Australia", "Ireland", "New Zealand", "English") }

        val top = ArrayList<VodCategory>()
        val buckets = LinkedHashMap<String, MutableList<VodCategory>>()
        val loose = ArrayList<VodCategory>()
        val unfoldered = ArrayList<VodCategory>()   // moved to "no folder": never put in a folder by name either
        val forced = HashSet<String>()              // folders holding a moved category stay even with just one
        for (cat in cats) {
            if (cat.key in favourites) { top.add(cat); continue }
            // 3.22: Move to folder (your choice, kept per provider) beats every rule.
            val to = moved[cat.key]
            if (to != null) {
                when {
                    to.isEmpty() -> unfoldered.add(cat)
                    to.startsWith("$COUNTRIES/") -> {
                        places[cat.key] = to.substringAfter('/') to cat.name
                        buckets.getOrPut(COUNTRIES) { mutableListOf() }.add(cat); forced.add(COUNTRIES)
                    }
                    else -> { buckets.getOrPut(to) { mutableListOf() }.add(cat); forced.add(to) }
                }
                continue
            }
            val place = places[cat.key]
            val rest = place?.second ?: Categories.split(cat.name).second
            val folder = when {
                // Sports first (the EPG's own reading and the dictionary: WWE, UFC, boxing, NBA, cricket…), so
                // "Indian Cricket" is Sports and "Bollywood Action" is India.
                isSportsName(cat.name) -> SPORTS
                place != null && place.first != main -> COUNTRIES
                isQuality(cat.name) -> QUALITY
                isService(rest) -> SERVICES
                isGenre(rest) -> GENRES
                else -> null
            }
            if (folder == null) loose.add(cat) else buckets.getOrPut(folder) { mutableListOf() }.add(cat)
        }
        val prefix = "folder:${kind.name}:"
        val folders = ArrayList<Row>()
        for (name in folderOrder) {
            val members = buckets[name] ?: continue
            if (members.size < 2 && name !in forced) { loose.addAll(members); continue }
            val rows: List<Row> = if (name == COUNTRIES) {
                // Countries › each country › its categories; a country with just one category sits here directly.
                members.groupBy { places[it.key]!!.first }.entries
                    .sortedWith { a, b -> NaturalOrder.compare(a.key.lowercase(), b.key.lowercase()) }
                    .map { (country, list) ->
                        if (list.size == 1) Row.Cat(list[0])
                        else Row.Folder("$prefix$name/$country", country, list.sortedWith(byName).map { Row.Cat(it) })
                    }
            } else members.sortedWith(byName).map { Row.Cat(it) }
            folders.add(Row.Folder(prefix + name, name, alphabetical(rows)))
        }
        // 3.14: what's left gets folders from the names themselves (nothing listed by hand): categories that differ
        // only by a number ("Server 1", "Server 2" → Server), then ones that start with the same word (3+).
        val auto = ArrayList<Row.Folder>()
        var rest: List<VodCategory> = loose
        for (pass in 0..1) {
            val groups = rest.groupBy { if (pass == 0) numberStem(it.label) else firstWord(it.label) }
            val keep = ArrayList<VodCategory>()
            for ((stem, list) in groups) {
                val min = if (pass == 0) 2 else 3
                if (stem == null || list.size < min) { keep.addAll(list); continue }
                val title = displayStem(list.first().label, pass == 0)
                auto.add(Row.Folder("${prefix}auto/$stem", title, list.sortedWith(byName).map { Row.Cat(it) }))
            }
            rest = keep
        }
        val autoSorted = auto.sortedWith { a, b -> NaturalOrder.compare(a.name.lowercase(), b.name.lowercase()) }
        // Favourites: New releases first, then A–Z.
        // 3.19 (Sunny): folders and categories together, A–Z by the name you see.
        return Result(top.sortedWith(compareBy<VodCategory> { !isNewReleases(it.name) }.then(byName)),
            alphabetical(folders + autoSorted + (rest + unfoldered).map { Row.Cat(it) }))
    }

    private fun label(r: Row) = when (r) { is Row.Folder -> r.name; is Row.Cat -> r.cat.label }

    private fun alphabetical(rows: List<Row>): List<Row> =
        rows.sortedWith { a, b -> NaturalOrder.compare(label(a).lowercase(), label(b).lowercase()) }

    private val digits = Regex("""\d+""")
    private val edges = Regex("""^[\s\p{P}\p{S}]+|[\s\p{P}\p{S}]+$""")

    /** "Server 1", "SERVER-02", "Server #3" → "server"; null when the name has no number or nothing but numbers. */
    private fun numberStem(name: String): String? {
        if (!name.any(Char::isDigit)) return null
        // 3.25: the words before the first number, so "Server 1 NEW" joins "Server 1", "Server 2".
        val before = words(name.substring(0, digits.find(name)!!.range.first)).joinToString(" ")
        if (before.isNotEmpty()) return before
        val stem = words(name.replace(digits, " ")).joinToString(" ")
        return stem.ifEmpty { null }
    }

    /** Words too general to make a folder of their own. */
    private val generic = setOf("the", "a", "an", "new", "best", "top", "all", "movies", "movie", "films", "film", "series",
        "tv", "shows", "show", "vod", "hd", "fhd", "uhd", "sd", "my", "our", "most", "latest", "classic", "old")

    private fun firstWord(name: String): String? =
        words(name).firstOrNull()?.takeIf { it.length >= 3 && it !in generic && it !in SortingDictionary.generic && it.none(Char::isDigit) }

    /** The folder's name as the provider writes it: "Server", "Marvel". */
    private fun displayStem(name: String, numbers: Boolean): String =
        if (numbers) (name.substring(0, digits.find(name)!!.range.first).replace(edges, "").ifEmpty { name.replace(digits, " ") })
            .replace(edges, "").replace(Regex("\\s+"), " ").trim().ifEmpty { name }
        else name.trim().split(Regex("[^\\p{L}\\p{N}+]+")).first { it.isNotEmpty() }
}
