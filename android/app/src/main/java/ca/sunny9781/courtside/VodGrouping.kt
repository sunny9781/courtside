package ca.sunny9781.courtside

/**
 * 3.8 (Sunny): tidies a provider's film or show categories for the Movies / TV Shows left panel, from their names
 * alone, so it works the same for any provider:
 * - Favourites first (hold select / press and hold to add or remove one). Until you change them, the New releases
 *   categories ("New Releases", "Latest", "Recently Added"…) are the favourites.
 * - Folders of like categories: Genres, Countries & languages, Streaming services, 4K & 3D (a folder only when at
 *   least two categories fall in it; a lone one stays loose).
 * - Everything else after the folders, A–Z (numbers in order: "2" before "10").
 * A country or language that labels most of the categories ("EN | Action", "EN | Comedy"…) is the provider's main
 * one: those aren't put in Countries but sorted by the rest of their name (EN | Action → Genres).
 */
object VodGrouping {
    sealed class Row(val key: String) {
        class Folder(val kind: VodKind, val name: String, val cats: List<VodCategory>) : Row("folder:${kind.name}:$name")
        class Cat(val cat: VodCategory) : Row(cat.key)
    }

    class Result(val top: List<VodCategory>, val rows: List<Row>) {
        /** The folder a category sits in (to open it when that category is selected). */
        fun folderOf(catKey: String?): Row.Folder? =
            rows.firstOrNull { it is Row.Folder && it.cats.any { c -> c.key == catKey } } as Row.Folder?
    }

    const val GENRES = "Genres"
    const val COUNTRIES = "Countries & languages"
    const val SERVICES = "Streaming services"
    const val QUALITY = "4K & 3D"
    private val folderOrder = listOf(GENRES, COUNTRIES, SERVICES, QUALITY)

    private val nonWord = Regex("[^\\p{L}\\p{N}+]+")
    private fun words(text: String) = text.lowercase().split(nonWord).filter { it.isNotEmpty() }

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
        "film noir", "martial arts")

    private val serviceWords = setOf("netflix", "disney", "hbo", "max", "hulu", "apple", "prime", "amazon", "paramount",
        "peacock", "starz", "showtime", "crave", "britbox", "acorn", "shudder", "crunchyroll", "mubi", "discovery",
        "mgm", "amc", "fx", "nat", "youtube", "tubi", "pluto", "osn", "shahid", "zee5", "hotstar", "viaplay", "canal",
        "movistar", "globoplay", "skyshowtime", "now", "stan", "binge", "videoland", "ziggo", "rtl", "sky")

    private fun isGenre(text: String): Boolean {
        val lower = text.lowercase()
        return words(text).any { it in genreWords } || genrePhrases.any { lower.contains(it) }
    }

    private fun isService(text: String): Boolean {
        val w = words(text)
        // "Max" or "Now" alone are too common as words: only as the whole name or with "+"/"tv".
        return w.any { it in serviceWords && it !in setOf("max", "now", "sky", "nat", "apple", "prime", "canal", "fx", "rtl", "amc") } ||
            w.firstOrNull() in setOf("max", "now", "sky", "apple", "prime", "canal", "fx", "rtl", "amc") && w.size <= 3 ||
            text.lowercase().contains("nat geo") || text.lowercase().contains("apple tv") || text.lowercase().contains("prime video")
    }

    /** Languages as film categories name them, anywhere in the name ("Movies - Kannada", "Tamil Dubbed"). */
    private val languages: Map<String, String> = """
        Kannada=kannada;Malayalam=malayalam;Marathi=marathi;Bengali=bengali,bangla;Gujarati=gujarati;Urdu=urdu;
        Odia=odia,oriya;Punjabi=punjabi;Tamil=tamil;Telugu=telugu;Hindi=hindi;Bhojpuri=bhojpuri;Nepali=nepali;
        Sinhala=sinhala,sinhalese;Pashto=pashto;Persian=persian,farsi;Kurdish=kurdish;Arabic=arabic,arab;
        Turkish=turkish,turkce;Armenian=armenian;Hebrew=hebrew;Greek=greek;Albanian=albanian,shqip;
        Russian=russian;Ukrainian=ukrainian;Polish=polish;Czech=czech;Hungarian=hungarian;Romanian=romanian;
        Bulgarian=bulgarian;Serbian=serbian;Croatian=croatian;Bosnian=bosnian;Slovenian=slovenian;Macedonian=macedonian;
        German=german,deutsch;French=french,francais,français;Italian=italian,italiano;Spanish=spanish,espanol,español,castellano;
        Latino=latino,latina,latam;Portuguese=portuguese,portugues,português;Brazilian=brazilian;Dutch=dutch,nederlands;
        Swedish=swedish;Norwegian=norwegian;Danish=danish;Finnish=finnish;Icelandic=icelandic;
        Korean=korean,kdrama;Japanese=japanese;Chinese=chinese,mandarin;Cantonese=cantonese;Thai=thai;
        Vietnamese=vietnamese;Filipino=filipino,tagalog,pinoy;Indonesian=indonesian;Malay=malay;
        Somali=somali;Amharic=amharic;Swahili=swahili;Afrikaans=afrikaans;African=african;Caribbean=caribbean;
        English=english
    """.trimIndent().replace("\n", "").split(';').filter { it.contains('=') }.flatMap { e ->
        val (name, tokens) = e.split('=', limit = 2)
        tokens.split(',').map { it.trim() to name.trim() }
    }.toMap()

    /**
     * 3.8.1: the country or language a category is for, wherever it is in the name: a prefix ("ARG | Acción",
     * "[FR] Films"), a language word ("Movies - Kannada"), or a country after a dash ("Movies - Brazil").
     */
    fun place(name: String): Pair<String, String>? {
        val country = Categories.country(name)
        // A language word wins over a country ("Punjabi Movies" is Punjabi, not India).
        words(name).firstNotNullOfOrNull { languages[it] }?.let { lang -> return lang to (country?.rest ?: name) }
        country?.let { return it.name to it.rest }
        for (part in name.split(" - ", " – ", " — ", "(", ")", "[", "]").map { it.trim() }.filter { it.length >= 4 }.reversed()) {
            Categories.country(part)?.let { return it.name to name }
        }
        return null
    }

    private fun isQuality(text: String): Boolean {
        val w = words(text)
        return Categories.isUHD(text) || "3d" in w || "hdr" in w || "dolby" in w
    }

    fun build(kind: VodKind, cats: List<VodCategory>, favourites: Set<String>): Result {
        val countries = cats.associate { it.key to place(it.name) }
        // The provider's main language or country: on more than half the categories.
        val main = countries.values.filterNotNull().groupingBy { it.first }.eachCount()
            .maxByOrNull { it.value }?.takeIf { it.value * 2 > cats.size }?.key

        val top = ArrayList<VodCategory>()
        val buckets = LinkedHashMap<String, MutableList<VodCategory>>()
        val loose = ArrayList<VodCategory>()
        for (cat in cats) {
            if (cat.key in favourites) { top.add(cat); continue }
            val country = countries[cat.key]
            val rest = if (country != null) country.second else Categories.split(cat.name).second
            val folder = when {
                country != null && country.first != main -> COUNTRIES
                isQuality(cat.name) -> QUALITY
                isService(rest) -> SERVICES
                isGenre(rest) -> GENRES
                else -> null
            }
            if (folder == null) loose.add(cat) else buckets.getOrPut(folder) { mutableListOf() }.add(cat)
        }
        val byName = Comparator<VodCategory> { a, b -> NaturalOrder.compare(a.name.lowercase(), b.name.lowercase()) }
        val folders = ArrayList<Row>()
        for (name in folderOrder) {
            val members = buckets[name] ?: continue
            if (members.size < 2) { loose.addAll(members); continue }
            // Countries: by country, then the rest of the name ("ARG | Acción" next to "ARG | Comedia").
            val order = if (name == COUNTRIES) compareBy<VodCategory> { countries[it.key]?.first?.lowercase() ?: "" }.then(byName) else byName
            folders.add(Row.Folder(kind, name, members.sortedWith(order)))
        }
        // Favourites: New releases first, then A–Z.
        return Result(top.sortedWith(compareBy<VodCategory> { !isNewReleases(it.name) }.then(byName)), folders + loose.sortedWith(byName).map { Row.Cat(it) })
    }
}
