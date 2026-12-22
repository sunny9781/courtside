package ca.sunny9781.courtside

/** Category name helpers (3.6: ahead of the Apple apps' CategoryGrouping, which still has the older country reading). */
object Categories {
    /** Characters that end a category's prefix: "UK | Sports", "ARG: Deportes", "US ┃ NBA", "BIH » Sport". "|" wins over ":". */
    private val separators = listOf("|", "｜", "┃", "│", "▎", "▏", ":", "»", "➾", "➔", "→", "•", "★", "✪", "◉")
    private val trimChars: (Char) -> Boolean = { it.isWhitespace() || it.toString() in separators || it == '-' || it == '–' }

    fun split(raw: String): Pair<String?, String> {
        val name = raw.trim { it.isWhitespace() || it.toString() in separators }
        for (sep in separators) {
            val i = name.indexOf(sep)
            if (i >= 0) {
                val head = name.substring(0, i).trim()
                val tail = name.substring(i + sep.length).trim(trimChars)
                if (head.isNotEmpty() && head.length <= 24) return head to tail.ifEmpty { name }
            }
        }
        return null to name
    }

    private fun words(text: String) = text.lowercase().split(NonWord).filter { it.isNotEmpty() }

    fun isAllDay(name: String): Boolean {
        val lower = name.lowercase()
        return lower.contains("24/7") || lower.contains("24-7") || lower.contains("24x7") || "247" in words(name)
    }

    private val UHD_WORDS = setOf("4k", "uhd", "2160p", "2160")

    fun isUHD(name: String): Boolean {
        val w = words(name)
        return w.any { it in UHD_WORDS } || name.contains("ᵁᴴᴰ") || name.contains("⁴ᴷ")
    }

    /** Pay-per-view and event categories: Sports › PPV, never a country. */
    fun isPPV(name: String): Boolean {
        val lower = name.lowercase()
        return "ppv" in words(name) || lower.contains("pay per view") || lower.contains("pay-per-view")
    }

    // MARK: Countries

    /**
     * The country (or language) a category is for, worked out the same way for every provider: a prefix before a
     * separator ("BIH | Sport", "ARG: Deportes", "USA SPORTS | ESPN"), a code in brackets ("[US] ESPN"), a leading
     * code with no separator ("USA NBA", "ARG - TyC"), a flag (🇦🇷), or a name that starts with a country ("Brazil Globo").
     * Two- and three-letter ISO codes and the usual sports codes (GER, NED, SUI…) all work. [rest] is the name without it.
     */
    data class Country(val name: String, val own: Boolean, val rest: String)

    private class Entry(val name: String, val own: Boolean)

    /** Display name (* = English-speaking, kept under Country instead of Country › Foreign) = codes and names. */
    private const val TABLE = """
USA*=us,usa,united states
UK*=uk,gb,gbr,england,united kingdom,britain,great britain,scotland,wales
Canada*=ca,can,canada
Australia*=au,aus,australia
New Zealand*=nz,nzl,new zealand
Ireland*=ie,irl,ireland
Caribbean*=car,carib,caribbean
Arabic=ar,arb,arab,arabic,arabia
Latino=lat,latam,latino,latin,latina
Ex-Yu=exyu,ex-yu
Balkan=balkan
Africa=afr,africa,african
Brazil=br,bra,brazil,brasil,brazilian
Mexico=mx,mex,mexico,mexican
Argentina=arg,argentina
Spain=es,esp,spain,espana
Portugal=pt,prt,por,portugal
France=fr,fra,france
Germany=de,deu,ger,germany,deutschland
Italy=it,ita,italy,italia
Netherlands=nl,nld,ned,netherlands,holland
Belgium=be,bel,belgium
Luxembourg=lu,lux,luxembourg
Switzerland=ch,che,sui,switzerland,swiss
Austria=at,aut,austria
Poland=pl,pol,poland,polska
Czechia=cz,cze,czech,czechia
Slovakia=sk,svk,slovakia
Hungary=hu,hun,hungary
Romania=ro,rou,rom,romania
Bulgaria=bg,bgr,bul,bulgaria
Serbia=rs,srb,serbia
Croatia=hr,hrv,cro,croatia
Bosnia=ba,bih,bosnia
Montenegro=mne,montenegro
Macedonia=mk,mkd,macedonia
Slovenia=si,svn,slo,slovenia
Albania=al,alb,albania
Kosovo=xk,kos,kosovo
Greece=gr,grc,gre,greece,greek
Cyprus=cy,cyp,cyprus
Malta=mt,mlt,malta
Turkey=tr,tur,turkey,turkiye
Russia=ru,rus,russia
Ukraine=ua,ukr,ukraine
Belarus=by,blr,belarus
Lithuania=lt,ltu,lithuania
Latvia=lv,lva,latvia
Estonia=ee,est,estonia
Finland=fi,fin,finland
Sweden=se,swe,sweden
Norway=no,nor,norway
Denmark=dk,dnk,den,denmark
Iceland=is,isl,iceland
Nordic=nordic,scandinavia
Georgia=ge
Armenia=arm,armenia
Azerbaijan=az,aze,azerbaijan
Kazakhstan=kz,kaz,kazakhstan
Uzbekistan=uz,uzb,uzbekistan
Israel=il,isr,israel
Iran=ir,irn,iran,persian,farsi
Iraq=iq,irq,iraq
Syria=sy,syr,syria
Lebanon=lb,lbn,lebanon
Jordan=jo,jor
Saudi Arabia=sa,sau,ksa,saudi
UAE=ae,uae,emirates
Qatar=qa,qat,qatar
Kuwait=kw,kwt,kuwait
Bahrain=bh,bhr,bahrain
Oman=om,omn,oman
Yemen=ye,yem,yemen
Egypt=eg,egy,egypt
Morocco=ma,mar,morocco,maroc
Algeria=dz,dza,alg,algeria
Tunisia=tn,tun,tunisia
Libya=ly,lby,libya
Nigeria=ng,nga,nigeria
Ghana=gh,gha,ghana
Kenya=ke,ken,kenya
Ethiopia=et,eth,ethiopia
Somalia=so,som,somalia,somali
South Africa=za,zaf,rsa,south africa
India=in,ind,india,indian,hindi,punjabi,tamil,telugu
Pakistan=pk,pak,pakistan,urdu
Bangladesh=bd,bgd,bangladesh,bangla
Sri Lanka=lk,lka,sri lanka
Nepal=np,npl,nepal
Afghanistan=af,afg,afghanistan,afghan
Kurdish=ku,kurdish
Philippines=ph,phl,phi,philippines,filipino
Indonesia=id,idn,indonesia
Malaysia=my,mys,malaysia
Singapore=sg,sgp,singapore
Thailand=th,tha,thailand,thai
Vietnam=vn,vnm,vietnam
Cambodia=kh,khm,cambodia
China=cn,chn,china,chinese
Hong Kong=hk,hkg,hong kong
Taiwan=tw,twn,taiwan
Japan=jp,jpn,japan
Korea=kr,kor,korea
Puerto Rico=pr,pri,puerto rico
Dominican Republic=do,dom,dominican
Haiti=ht,hti,haiti
Cuba=cu,cub,cuba
Jamaica=jm,jam,jamaica
Trinidad=tt,tto,trinidad
Costa Rica=cr,cri,costa rica
Panama=pa,pan,panama
Nicaragua=ni,nic,nicaragua
Honduras=hn,hnd,honduras
El Salvador=sv,slv,el salvador
Guatemala=gt,gtm,guatemala
Colombia=co,col,colombia
Venezuela=ve,ven,venezuela
Ecuador=ec,ecu,ecuador
Peru=pe,per,peru
Bolivia=bo,bol,bolivia
Chile=cl,chile
Uruguay=uy,ury,uru,uruguay
Paraguay=py,pry,par,paraguay
Quebec=quebec
Russian=russian
Spanish=spanish
Portuguese=portuguese
French=french,francais
German=german
Italian=italian
"""

    private val lookup: Map<String, Entry> = HashMap<String, Entry>().also { map ->
        for (line in TABLE.lines()) {
            val eq = line.indexOf('=')
            if (eq <= 0) continue
            val own = line[eq - 1] == '*'
            val entry = Entry(line.substring(0, if (own) eq - 1 else eq), own)
            for (token in line.substring(eq + 1).split(",")) map[token.trim()] = entry
        }
    }

    /** Country names (not codes), longest first, for "Brazil Globo" and "Costa Rica | …". */
    private val names: List<String> = lookup.keys.filter { it.length >= 4 && it != "arab" }.sortedByDescending { it.length }

    /** Three-letter codes that are also common words or team/time abbreviations: only taken before a separator. */
    private val bareExceptions = setOf("and", "are", "per", "col", "dom", "mar", "pan", "jam", "cub", "den", "par", "rom",
        "est", "arm", "ind", "ken", "can")

    private fun entry(token: String): Entry? = lookup[token.lowercase().trim { !it.isLetterOrDigit() && it != '-' }]

    /** A whole phrase: "BIH", "Costa Rica", "USA SPORTS" (first word), "SPORTS ARG" (last word). */
    private fun phrase(text: String): Entry? {
        val t = text.trim().trim { !it.isLetterOrDigit() }
        entry(t)?.let { return it }
        val lower = t.lowercase()
        names.firstOrNull { lower.startsWith("$it ") }?.let { return lookup[it] }
        val parts = t.split(' ').filter { it.isNotEmpty() }
        if (parts.size > 1) {
            for (w in listOf(parts.first(), parts.last())) {
                // A short code inside a longer prefix only counts in capitals ("US NBA", not "In Play").
                if (w.length <= 3 && w != w.uppercase()) continue
                entry(w)?.let { return it }
            }
        }
        return null
    }

    private fun flag(name: String): Pair<String, Int>? {
        val cps = name.codePoints().toArray()
        for (i in 0 until cps.size - 1) {
            val a = cps[i] - 0x1F1E6; val b = cps[i + 1] - 0x1F1E6
            if (a in 0..25 && b in 0..25) {
                val code = "${'a' + a}${'a' + b}"
                return code to name.offsetByCodePoints(0, i)
            }
        }
        return null
    }

    fun country(raw: String): Country? {
        val name = raw.trim()
        if (name.isEmpty()) return null
        // A flag anywhere: 🇦🇷 ARG | TyC → Argentina.
        flag(name)?.let { (code, at) ->
            // A flag is an ISO code: 🇦🇷 is Argentina, though "AR |" as text means Arabic.
            val e = lookup[when (code) { "gb" -> "uk"; "ar" -> "arg"; else -> code }] ?: return@let
            val without = (name.substring(0, at) + name.substring(name.offsetByCodePoints(at, 2))).trim(trimChars)
            val rest = country(without)?.takeIf { it.name == e.name }?.rest ?: without
            return Country(e.name, e.own, rest.ifEmpty { name })
        }
        val (prefix, rest) = split(name)
        if (prefix != null) {
            phrase(prefix)?.let { return Country(it.name, it.own, rest) }
            // "SPORTS | ARG": a plain prefix and just a country after it.
            entry(rest)?.let { return Country(it.name, it.own, prefix) }
            return null
        }
        // "[US] ESPN", "(ARG) TyC"
        if (name.first() == '[' || name.first() == '(') {
            val close = name.indexOfFirst { it == ']' || it == ')' }
            if (close > 1) entry(name.substring(1, close))?.let { e ->
                return Country(e.name, e.own, name.substring(close + 1).trim(trimChars).ifEmpty { name })
            }
        }
        // "USA NBA", "ARG - TyC": a leading code in capitals.
        val first = name.takeWhile { it.isLetter() }
        if (first.length in 2..3 && first == first.uppercase() && first.length < name.length) {
            val lower = first.lowercase()
            val e = lookup[lower]
            val ok = e != null && (first.length == 3 && lower !in bareExceptions || e.own && lower != "can")
            if (ok && !name[first.length].isLetterOrDigit()) {
                return Country(e!!.name, e.own, name.substring(first.length).trim(trimChars).ifEmpty { name })
            }
        }
        // "Brazil Globo", "Costa Rica"
        val lower = name.lowercase()
        names.firstOrNull { lower == it || lower.startsWith("$it ") }?.let {
            val e = lookup[it]!!
            return Country(e.name, e.own, name.substring(it.length).trim(trimChars).ifEmpty { name })
        }
        return null
    }

    /** The country or language of a foreign category ("BR |", "BIH |", "Brazil |", "Latino …"), not US/UK/Canada… */
    fun foreignCountry(name: String): String? = country(name)?.takeIf { !it.own }?.name
}

/** Ties games to channels: the channel name has both teams, the guide shows the game, or it's an official broadcaster. */
object Matcher {
    class Indexed(val channel: Channel) {
        val tokens: List<String> = tokens(channel.name)
        val tokenSet: Set<String> = tokens.toSet()
    }

    class Alias(val tokens: List<String>, val notFollowedBy: List<String> = emptyList())

    class GameKey(
        val game: Game, val away: List<List<String>>, val home: List<List<String>>,
        val awayLocation: List<String>, val homeLocation: List<String>, val leagueWords: Set<String>,
        val eventAliases: List<List<String>>, val conflicts: Set<String>, val triggers: Set<String>,
        val from: Long, val to: Long,
        /** 3.45: the moment a channel's guide is judged at: now for a live game, its start for a later one. */
        val checkAt: Long,
        /** 3.154: the game's expected window (start to start + its sport's usual length); a channel's guide is judged over
         *  all of it. One millisecond long for multi-day events: judged at checkAt. */
        val winStart: Long, val winEnd: Long
    )

    /** Lowercase words (letters and digits), in one pass. */
    fun tokens(text: String): List<String> {
        val out = ArrayList<String>(6)
        val word = StringBuilder()
        for (ch in text.lowercase()) {
            if (ch.isLetterOrDigit()) word.append(ch)
            else if (word.isNotEmpty()) { out.add(word.toString()); word.setLength(0) }
        }
        if (word.isNotEmpty()) out.add(word.toString())
        return out
    }

    fun has(hay: List<String>, needle: List<String>, notFollowedBy: List<String> = emptyList()): Boolean {
        if (needle.isEmpty() || hay.size < needle.size) return false
        for (i in 0..(hay.size - needle.size)) {
            if (hay[i] != needle[0]) continue
            if (hay.subList(i, i + needle.size) == needle) {
                val next = i + needle.size
                if (next < hay.size && hay[next] in notFollowedBy) continue
                return true
            }
        }
        return false
    }

    fun has(hay: List<String>, alias: Alias) = has(hay, alias.tokens, alias.notFollowedBy)

    fun linkKey(epg: String, start: Long) = "$epg|${start / 1000}"

    private val extras: Map<String, List<List<String>>> = mapOf(
        "76ers" to listOf(listOf("sixers")),
        "trail blazers" to listOf(listOf("blazers")),
        "timberwolves" to listOf(listOf("wolves")),
        "cavaliers" to listOf(listOf("cavs")),
        "mavericks" to listOf(listOf("mavs")),
        "maple leafs" to listOf(listOf("leafs")),
        "golden knights" to listOf(listOf("knights"), listOf("vegas")),
        "blue jackets" to listOf(listOf("jackets")),
        "manchester united" to listOf(listOf("man", "utd"), listOf("man", "united")),
        "manchester city" to listOf(listOf("man", "city")),
        "tottenham hotspur" to listOf(listOf("tottenham"), listOf("spurs")),
        "wolverhampton wanderers" to listOf(listOf("wolves")),
        "nottingham forest" to listOf(listOf("forest"), listOf("nottm", "forest")),
        "paris saint germain" to listOf(listOf("psg")),
        "inter miami cf" to listOf(listOf("inter", "miami")),
        "bayern munich" to listOf(listOf("bayern")),
        "real madrid" to listOf(listOf("madrid"))
    )

    private val proLeagueWords: Map<Sport, Set<String>> = mapOf(
        Sport.BASKETBALL to setOf("nba", "wnba", "ncaab"),
        Sport.FOOTBALL to setOf("nfl", "ncaaf", "cfl", "mnf", "tnf", "snf"),
        Sport.HOCKEY to setOf("nhl"),
        Sport.BASEBALL to setOf("mlb"),
        Sport.SOCCER to setOf("epl", "mls", "ucl"),
        Sport.FIGHTING to setOf("ufc", "mma", "boxing"),
        Sport.TENNIS to setOf("atp", "wta"),
        Sport.MOTORSPORT to setOf("f1", "nascar", "indycar", "motogp"),
        Sport.GOLF to setOf("pga", "lpga"),
        Sport.RUGBY to setOf("rugby"),
        Sport.AUSSIE_RULES to setOf("afl"),
        Sport.LACROSSE to setOf("nll", "pll", "lacrosse")
    )

    private val filler = setOf("the", "of", "presented", "by", "at", "in", "2025", "2026", "2027", "fia")

    fun eventAliases(game: Game): List<List<String>> {
        val t = tokens(game.eventTitle).filter { it !in filler }
        val out = mutableListOf<List<String>>()
        fun add(a: List<String>) { if (a.size >= 2 && a !in out) out += a }
        add(t)
        if (t.size > 2) add(t.drop(1))
        val u = t.indexOf("ufc")
        if (u >= 0 && u + 1 < t.size) {
            if (t[u + 1].all { it.isDigit() }) add(listOf("ufc", t[u + 1]))
            if (t[u + 1] == "fight") add(listOf("ufc", "fight", "night"))
        }
        val g = t.indexOf("grand")
        if (g > 0 && g + 1 < t.size && t[g + 1] == "prix") {
            add(t.subList(0, g) + "gp")
            add(t.subList(g - 1, g + 2))
        }
        return out
    }

    fun aliases(team: Team): List<List<String>> {
        val out = mutableListOf<List<String>>()
        for (name in listOf(team.nickname, team.shortName, team.name)) {
            val t = tokens(name)
            if (t.isNotEmpty() && t !in out) out += t
            out += extras[t.joinToString(" ")] ?: emptyList()
        }
        return out
    }

    fun key(game: Game, now: Long): GameKey {
        val away = aliases(game.away)
        val home = aliases(game.home)
        val awayLoc = tokens(game.away.location)
        val homeLoc = tokens(game.home.location)
        val conflicts = proLeagueWords.filterKeys { it != game.league.sport }.values.flatten().toSet()
        val events = if (game.isEvent) eventAliases(game) else emptyList()
        val triggers = HashSet<String>()
        for (a in away + home + events) a.firstOrNull()?.let(triggers::add)
        awayLoc.firstOrNull()?.let(triggers::add)
        homeLoc.firstOrNull()?.let(triggers::add)
        val from: Long
        val to: Long
        var winStart = maxOf(now, game.start ?: now)
        var winEnd = winStart + 1
        when {
            game.league.sport == Sport.TENNIS || game.league.sport == Sport.GOLF ||
                (game.league.sport == Sport.CRICKET && game.state == GameState.LIVE) -> {
                from = now - 3 * 3600_000L; to = now + 12 * 3600_000L
            }
            else -> {
                val start = game.start ?: now
                val length = when (game.league.sport) {
                    Sport.CRICKET -> 9 * 3600_000L
                    Sport.BASEBALL, Sport.FOOTBALL -> 4 * 3600_000L
                    Sport.FIGHTING -> 6 * 3600_000L
                    Sport.MOTORSPORT -> 3 * 3600_000L
                    else -> 12_600_000L   // 3.5 hours
                }
                from = start - 20 * 60_000L
                val end = start + length
                winStart = start
                winEnd = end
                // 3.69: a live game running past its expected length (overtime, rain delay) still matches current guide entries.
                to = if (game.state == GameState.LIVE) maxOf(end, now + 2 * 3600_000L) else end
            }
        }
        return GameKey(game, away, home, awayLoc, homeLoc, game.league.keywords, events, conflicts, triggers, from, to,
            maxOf(now, game.start ?: now), winStart, winEnd)
    }

    fun matches(hay: List<String>, set: Set<String>, key: GameKey): Boolean {
        if (set.any { it in key.conflicts }) return false
        if (key.eventAliases.any { has(hay, it) }) return true
        if (key.away.any { has(hay, it) } && key.home.any { has(hay, it) }) return true
        if (set.any { it in key.leagueWords } && key.awayLocation.isNotEmpty() && key.homeLocation.isNotEmpty() &&
            has(hay, key.awayLocation) && has(hay, key.homeLocation)) return true
        return false
    }

    /** 3.97: whether a guide programme's title is this game (both teams, or the event's name), for the game screen's mini guide. */
    fun isGame(title: String, key: GameKey): Boolean {
        val t = tokens(title)
        return matches(t, t.toHashSet(), key)
    }

    fun broadcasterAliases(name: String): List<Alias> {
        val t = tokens(name).toMutableList()
        if (name.endsWith("+")) t += "plus"
        when (t.joinToString(" ")) {
            "espn" -> return listOf(Alias(listOf("espn"), listOf("2", "3", "u", "news", "deportes", "plus")))
            "espn2" -> return listOf(Alias(listOf("espn2")), Alias(listOf("espn", "2")))
            "espn plus" -> return listOf(Alias(listOf("espn", "plus")), Alias(listOf("espn+")))
            "abc" -> return listOf(Alias(listOf("abc"), listOf("news")))
            "nbc" -> return listOf(Alias(listOf("nbc"), listOf("sports", "news", "golf")))
            "cbs" -> return listOf(Alias(listOf("cbs"), listOf("news", "sports", "sn")))
            "cbssn", "cbs sports network" -> return listOf(Alias(listOf("cbs", "sports", "network")), Alias(listOf("cbssn")), Alias(listOf("cbs", "sn")))
            "fox" -> return listOf(Alias(listOf("fox"), listOf("news", "business", "sports", "life", "soccer", "deportes")))
            "fs1" -> return listOf(Alias(listOf("fs1")), Alias(listOf("fox", "sports", "1")))
            "fs2" -> return listOf(Alias(listOf("fs2")), Alias(listOf("fox", "sports", "2")))
            "nba tv" -> return listOf(Alias(listOf("nba", "tv")), Alias(listOf("nbatv")))
            "nfl net", "nfl network" -> return listOf(Alias(listOf("nfl", "network")), Alias(listOf("nfln")))
            "nhl net", "nhl network" -> return listOf(Alias(listOf("nhl", "network")))
            "mlb net", "mlb network" -> return listOf(Alias(listOf("mlb", "network")))
            "usa net", "usa network" -> return listOf(Alias(listOf("usa", "network")))
            "prime video", "amazon prime video", "amazon prime" -> return listOf(Alias(listOf("prime", "video")), Alias(listOf("amazon", "prime")))
            "sn", "sportsnet" -> return listOf(Alias(listOf("sportsnet")), Alias(listOf("sn")), Alias(listOf("sn1")), Alias(listOf("sn360")))
            "tsn" -> return listOf("tsn", "tsn1", "tsn2", "tsn3", "tsn4", "tsn5").map { Alias(listOf(it)) }
            "tnt" -> return listOf(Alias(listOf("tnt")))
            "sportsnet one" -> return listOf(Alias(listOf("sportsnet", "one")), Alias(listOf("sportsnet", "1")), Alias(listOf("sn1")), Alias(listOf("sn", "one")))
            "sportsnet 360" -> return listOf(Alias(listOf("sportsnet", "360")), Alias(listOf("sn360")), Alias(listOf("sn", "360")))
            "sportsnet east", "sportsnet ontario", "sportsnet pacific", "sportsnet west" -> return listOf(Alias(t), Alias(listOf("sn", t[1])))
            "sportsnet plus" -> return listOf(Alias(listOf("sportsnet", "plus")))
            "tva sports" -> return listOf(Alias(listOf("tva", "sports"), listOf("2")), Alias(listOf("tvas")))
            "tva sports 2" -> return listOf(Alias(listOf("tva", "sports", "2")), Alias(listOf("tvas2")))
            "rds" -> return listOf(Alias(listOf("rds"), listOf("2", "info")))
            "cbc" -> return listOf(Alias(listOf("cbc"), listOf("news")))
            "ctv" -> return listOf(Alias(listOf("ctv"), listOf("news", "2", "drama", "comedy", "sci", "life", "nature", "speed", "wild")))
            "sky sports" -> return listOf(Alias(listOf("sky", "sports"), listOf("news", "golf", "f1", "cricket", "racing", "tennis", "arena", "mix")))
        }
        if (t.size == 1 && t[0].length > 1 && t[0].last().isDigit() && t[0].dropLast(1).all { it.isLetter() }) {
            return listOf(Alias(t), Alias(listOf(t[0].dropLast(1), t[0].last().toString())))
        }
        if (t.firstOrNull() == "nbcs" && t.size >= 2) {
            val cities = mapOf("bos" to listOf("boston"), "phi" to listOf("philadelphia"), "ca" to listOf("california"), "ba" to listOf("bay", "area"))
            val rest = t.drop(1)
            val city = cities[rest.joinToString(" ")] ?: rest
            return listOf(Alias(listOf("nbc", "sports") + city), Alias(listOf("nbcs") + city), Alias(t))
        }
        if (t.size >= 3 && t[0] == "fanduel" && t[1] == "sn") {
            val rest = t.drop(2)
            return listOf(Alias(listOf("fanduel", "sports") + rest), Alias(listOf("fanduel", "sn") + rest),
                Alias(listOf("fdsn") + rest), Alias(listOf("bally", "sports") + rest))
        }
        return if (t.isEmpty()) emptyList() else listOf(Alias(t))
    }

    private val countryPrefixes = mapOf(
        "uk" to "UK", "gb" to "UK", "england" to "UK", "ca" to "Canada", "can" to "Canada", "canada" to "Canada",
        "us" to "USA", "usa" to "USA", "es" to "Spain", "spain" to "Spain", "it" to "Italy", "italy" to "Italy",
        "de" to "Germany", "germany" to "Germany", "fr" to "France", "france" to "France",
        "car" to "Caribbean", "au" to "Australia", "aus" to "Australia", "australia" to "Australia", "nz" to "New Zealand",
        "ie" to "Ireland", "ireland" to "Ireland", "mx" to "Mexico", "mexico" to "Mexico"
    )

    private val standaloneCodes = mapOf(
        "uk" to "UK", "gb" to "UK", "us" to "USA", "usa" to "USA", "ca" to "Canada", "can" to "Canada", "au" to "Australia",
        "nz" to "New Zealand", "ie" to "Ireland", "de" to "Germany", "fr" to "France", "es" to "Spain", "it" to "Italy",
        "mx" to "Mexico", "br" to "Brazil", "car" to "Caribbean", "pt" to "Portugal", "nl" to "Netherlands"
    )

    private val serviceCountries = mapOf(
        "kayo" to "Australia", "foxtel" to "Australia", "stan" to "Australia", "optus" to "Australia",
        "fubo" to "Canada", "crave" to "Canada"
    )

    private val networkHomes: List<Pair<List<String>, String>> = listOf(
        listOf("espn") to "USA", listOf("espn2") to "USA", listOf("espnu") to "USA", listOf("abc") to "USA", listOf("nbc") to "USA",
        listOf("cbs") to "USA", listOf("fox") to "USA", listOf("fs1") to "USA", listOf("fs2") to "USA", listOf("tnt") to "USA",
        listOf("trutv") to "USA", listOf("tbs") to "USA", listOf("nhl", "network") to "USA", listOf("nba", "tv") to "USA",
        listOf("nfl", "network") to "USA", listOf("mlb", "network") to "USA", listOf("peacock") to "USA", listOf("paramount") to "USA",
        listOf("usa", "network") to "USA", listOf("cbssn") to "USA", listOf("acc", "network") to "USA", listOf("sec", "network") to "USA",
        listOf("big", "ten") to "USA", listOf("msg") to "USA", listOf("nesn") to "USA",
        listOf("tsn") to "Canada", listOf("tsn1") to "Canada", listOf("tsn2") to "Canada", listOf("tsn3") to "Canada",
        listOf("tsn4") to "Canada", listOf("tsn5") to "Canada", listOf("sportsnet") to "Canada", listOf("rds") to "Canada",
        listOf("tva", "sports") to "Canada", listOf("cbc") to "Canada", listOf("ctv") to "Canada",
        listOf("sky", "sports") to "UK", listOf("tnt", "sports") to "UK", listOf("bbc") to "UK", listOf("itv") to "UK",
        listOf("premier", "sports") to "UK"
    )

    fun country(channel: Channel): String? {
        val texts = listOf(channel.name, channel.categoryName)
        for (text in texts) {
            Categories.split(text).first?.lowercase()?.let { p -> countryPrefixes[p]?.let { return it } }
            Categories.foreignCountry(text)?.let { return it }
            if (text.startsWith("(")) {
                val close = text.indexOf(')')
                if (close > 0) {
                    val code = text.substring(1, close).trim().lowercase()
                    (countryPrefixes[code] ?: standaloneCodes[code])?.let { return it }
                }
            }
        }
        for (text in texts) {
            for (w in text.split(NonWord)) {
                if (w.length in 2..3 && w == w.uppercase() && w.all { it.isLetter() }) standaloneCodes[w.lowercase()]?.let { return it }
            }
        }
        for (text in texts) {
            val t = tokens(text).toSet()
            serviceCountries.entries.firstOrNull { it.key in t }?.let { return it.value }
        }
        val nameTokens = tokens(channel.name)
        return networkHomes.firstOrNull { has(nameTokens, it.first) }?.second
    }

    /** A network's 4K feed as a broadcaster name ("TSN 4K", "Sportsnet 4K"), from BroadcastSources (2.66). */
    private fun is4KBroadcaster(name: String) = name.lowercase().endsWith(" 4k")

    private fun aboutOtherSport(c: Indexed, key: GameKey): Boolean {
        val other = otherSportWords(key)
        return c.tokenSet.any { it in other } || tokens(c.channel.categoryName).any { it in other }
    }

    /** Channels looping shows or films ("Apple TV+ Series 10") carry a broadcaster's name but not its sport (2.52). */
    private val showWords = setOf("series", "movie", "movies", "film", "films", "cinema", "kids", "boxset", "vod")
    private fun isShowChannel(c: Indexed): Boolean = c.tokenSet.any { it in showWords } ||
        c.channel.name.contains("24/7") || c.channel.name.lowercase().contains("24x7")

    private fun isOtherEvent(c: Indexed): Boolean = c.channel.name.contains("@") || "vs" in c.tokenSet || "v" in c.tokenSet

    private fun neverLive(channel: Channel): Boolean {
        val cat = channel.categoryName.lowercase()
        return cat.contains("radio") || Categories.isAllDay(channel.categoryName) || channel.name.lowercase().startsWith("radio")
    }

    private fun isCallSign(name: String) =
        name.length == 4 && (name.startsWith("K") || name.startsWith("W")) && name.all { it.isUpperCase() && it.isLetter() }

    /** The plain sport names a guide title uses ("NFL Football", "NHL Hockey"). */
    private val sportNames: Map<Sport, Set<String>> = mapOf(
        Sport.BASKETBALL to setOf("basketball"), Sport.FOOTBALL to setOf("football"), Sport.HOCKEY to setOf("hockey"),
        Sport.BASEBALL to setOf("baseball"), Sport.SOCCER to setOf("soccer", "football"))

    /** 3.45: words that put a guide programme in another sport ("NFL Football" during an NBA game). */
    private fun otherSportWords(key: GameKey): Set<String> {
        val sport = key.game.league.sport
        val own = sportNames[sport] ?: emptySet()
        val words = key.conflicts + sportNames.filterKeys { it != sport }.values.flatten()
        return words - own - key.leagueWords
    }

    /** 3.45: what the channel's guide shows at the game's time (now for a live game) is another sport ("NFL
     *  Football" on Sky Sports while the Heat play), so a network match doesn't count for the channel. */
    private fun guideShowsOtherSport(channel: Channel, key: GameKey, guide: Map<String, List<Programme>>): Boolean {
        val other = otherSportWords(key)
        return guideMostlyDifferent(channel, key, guide) { p -> p.words.any { it in other } }
    }

    /** 3.154: the channel's guide, over the game's whole expected window, spends more than half of it on programmes
     *  `isDifferent` calls another game or sport. A short entry before the game (Knicks 6:30-8:00 ahead of an NFL game
     *  that fills 8:00-11:30) loses to the long one; a game running into overtime keeps a channel whose next game starts
     *  late in the window. No guide, or news and filler, never counts as different. */
    private fun guideMostlyDifferent(channel: Channel, key: GameKey, guide: Map<String, List<Programme>>,
                                     isDifferent: (Programme) -> Boolean): Boolean {
        val progs = (guide[channel.epgId] ?: emptyList()).overlapping(key.winStart, key.winEnd)
        if (progs.isEmpty()) return false
        val length = key.winEnd - key.winStart
        if (length <= 1) return progs.all(isDifferent)
        var different = 0L
        for (p in progs) if (isDifferent(p)) different += maxOf(0L, minOf(p.end, key.winEnd) - maxOf(p.start, key.winStart))
        return different > length / 2
    }

    /** 3.105: a 4K channel confirmed for a game is dropped when its guide, at the game's time (now for a live game),
     *  shows another sport or a different game ("Heat at Pacers" for Raptors v Celtics). Silence, generic titles and
     *  anything naming either team keep it. */
    private fun guideShowsDifferentGame(channel: Channel, key: GameKey, guide: Map<String, List<Programme>>): Boolean {
        val other = otherSportWords(key)
        fun namesTeam(lower: String): Boolean {
            val hay = " " + lower.map { if (it.isLetterOrDigit()) it else ' ' }.joinToString("") + " "
            return listOf(key.game.home, key.game.away).any { t ->
                listOf(t.name, t.nickname, t.shortName, t.location).any { raw ->
                    val w = raw.lowercase().filter { it.isLetterOrDigit() || it == ' ' }
                    w.length >= 3 && hay.contains(" $w ")
                }
            }
        }
        return guideMostlyDifferent(channel, key, guide) { p ->
            val lower = p.title.lowercase()
            if (namesTeam(lower)) false else p.words.any { it in other } || looksLikeMatchup(lower)
        }
    }

    /** "Usually on" guesses and unconfirmed 4K feeds; 3.45: a programme about another sport doesn't count, and the
     *  channel is skipped when that's what it shows at the game's time. */
    private fun guideAllows(channel: Channel, key: GameKey, guide: Map<String, List<Programme>>): Boolean {
        if (guideShowsOtherSport(channel, key, guide)) return false
        val progs = (guide[channel.epgId] ?: emptyList()).overlapping(key.from, key.to)
        if (progs.isEmpty()) return true
        val sporty = setOf("live", "football", "soccer", "hockey", "basketball", "baseball", "match", "game",
            "nfl", "nhl", "nba", "mlb", "mls", "premier", "liga", "serie", "bundesliga", "ligue")
        val other = otherSportWords(key)
        val words = sporty + key.leagueWords + key.triggers - other
        return progs.any { p -> p.words.any { it in words } && p.words.none { it in other } }
    }

    /** 3.48/3.91: the Raptors' Canadian networks (TSN, Sportsnet) for HOME games only (away games aren't produced in 4K unless confirmed). */
    private fun isRaptorsNetwork(game: Game, network: String): Boolean {
        if (game.league.id != "nba" || !game.home.name.lowercase().contains("raptors")) return false
        val n = network.lowercase()
        return n.startsWith("tsn") || n.startsWith("sportsnet")
    }

    private val states = setOf(
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY",
        "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH",
        "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"
    )
    private val networks = setOf("abc", "nbc", "cbs", "fox", "cw", "pbs", "mynetwork", "telemundo", "univision", "ctv", "global", "citytv")

    private fun isLocal(channel: Channel): Boolean {
        if (channel.categoryName.lowercase().contains("local")) return true
        val words = channel.name.split(NonWord).filter { it.isNotEmpty() }
        if (words.any { isCallSign(it) }) return true
        val first = words.firstOrNull()
        if (first != null && first.length == 2 && first in states) return words.drop(1).any { it.lowercase() in networks }
        return false
    }

    private val Q_4K = setOf("4k", "uhd", "2160p", "2160", "ᵁᴴᴰ", "ᵘʰᵈ", "⁴ᴷ", "⁴ᵏ")
    private val Q_1080 = setOf("fhd", "1080p", "1080", "ᶠᴴᴰ", "ᶠʰᵈ")
    private val Q_HD = setOf("hd", "720p", "720")
    private val Q_SD = setOf("sd", "480p")

    fun quality(set: Set<String>): Pair<String, Int> = when {
        set.any { it in Q_4K } -> "4K" to 4
        set.any { it in Q_1080 } -> "1080p" to 3
        set.any { it in Q_HD } -> "HD" to 2
        set.any { it in Q_SD } -> "SD" to 1
        else -> "" to 2
    }

    private fun rankOf(label: String) = when (label) { "4K" -> 4; "1080p" -> 3; "720p" -> 2; else -> 1 }

    /** Every game's streams at once, best match first. */
    /** 3.131: lookups that depend only on the channel list, built once per list (not on every match run). */
    class Tables(
        /** The channels that can show a live game (`neverLive` ones left out). */
        val live: List<Indexed>,
        val byWord: Map<String, List<Indexed>>,
        val byCallSign: Map<String, Set<Int>>,
        val byId: Map<Int, Indexed>,
        val byEpg: Map<String, List<Int>>,
    )

    fun tables(channels: List<Indexed>): Tables {
        val live = channels.filter { !neverLive(it.channel) }
        val byWord = HashMap<String, MutableList<Indexed>>()
        val byCallSign = HashMap<String, MutableSet<Int>>()
        val byEpg = HashMap<String, MutableList<Int>>()
        for (c in live) {
            for (w in c.tokenSet) byWord.getOrPut(w) { ArrayList(2) }.add(c)
            for (w in c.channel.name.split(NonWord)) if (isCallSign(w)) byCallSign.getOrPut(w) { HashSet() }.add(c.channel.id)
            if (c.channel.epgId.isNotEmpty()) byEpg.getOrPut(c.channel.epgId) { mutableListOf() }.add(c.channel.id)
        }
        return Tables(live, byWord, byCallSign, live.associateBy { it.channel.id }, byEpg)
    }

    fun matchAll(
        games: List<Game>, channels: List<Indexed>, guide: Map<String, List<Programme>>,
        measured: Map<Int, String>, recent: Set<Int>, now: Long,
        extras: Map<String, List<Broadcast>> = emptyMap(), prepared: Tables? = null
    ): Map<String, List<StreamMatch>> {
        val keys = games.map { key(it, now) }
        val triggers = keys.flatMap { it.triggers }.toSet()
        // 3.131: the channel lookups only change with the channel list, so the caller builds them once (`prepared`).
        val t = prepared ?: tables(channels)
        val live = t.live
        val windowFrom = keys.minOfOrNull { it.from } ?: return emptyMap()
        val windowTo = keys.maxOf { it.to }

        // 1. Guide titles (only the programmes inside some game's time window; titles are split once and kept)
        val guideHits = HashMap<String, MutableSet<String>>()
        for ((epg, progs) in guide) {
            for (p in progs.overlapping(windowFrom, windowTo)) {
                val hay = p.words
                if (hay.none { it in triggers }) continue
                val set = hay.toSet()
                keys.firstOrNull { p.start < it.to && p.end > it.from && matches(hay, set, it) }?.let {
                    guideHits.getOrPut(it.game.id) { HashSet() }.add(epg)
                }
            }
        }
        // 2. Channel names
        val nameHits = HashMap<String, MutableSet<Int>>()
        for (c in live) {
            if (c.tokenSet.none { it in triggers }) continue
            for (k in keys) if (matches(c.tokens, c.tokenSet, k)) nameHits.getOrPut(k.game.id) { HashSet() }.add(c.channel.id)
        }
        // 3. Broadcasters (ESPN's list plus the official schedules and rights table), worked out once per network name
        // Word -> channels, so each network only looks at channels that have its first word.
        val byWord = t.byWord
        val byCallSign = t.byCallSign
        val broadcasterHits = HashMap<String, Set<Int>>()
        for (name in (games.flatMap { it.broadcasters } + extras.values.flatMap { l -> l.map { it.name } }).toSet()) {
            broadcasterHits[name] = if (is4KBroadcaster(name)) {
                // A network's 4K feed ("TSN 4K", "Sportsnet 4K", 2.64): that network's channels that are 4K.
                val hits = HashSet<Int>()
                for (a in broadcasterAliases(name.dropLast(2).trim())) {
                    val first = a.tokens.firstOrNull() ?: continue
                    for (c in byWord[first] ?: continue) {
                        if (has(c.tokens, a) && !isShowChannel(c) &&
                            (quality(c.tokenSet).second == 4 || Categories.isUHD(c.channel.categoryName))) hits.add(c.channel.id)
                    }
                }
                hits
            } else if (isCallSign(name)) {
                byCallSign[name] ?: emptySet()
            } else {
                val hits = HashSet<Int>()
                for (a in broadcasterAliases(name)) {
                    val first = a.tokens.firstOrNull() ?: continue
                    for (c in byWord[first] ?: continue) {
                        if (c.channel.id !in hits && has(c.tokens, a) && !isShowChannel(c)) hits.add(c.channel.id)
                    }
                }
                hits
            }
        }
        val countryCache = HashMap<Int, String?>()
        fun countryOf(c: Channel) = countryCache.getOrPut(c.id) { country(c) }
        val byId = t.byId
        val byEpg = t.byEpg

        // 3.121: 4K channels with no guide of their own borrow their HD version's guide ("4K: Sportsnet ONE" reads
        // "Sportsnet ONE"; "4K: Sportsnet", with no plain national channel, reads the regional Sportsnet feeds).
        fun is4KChannel(c: Indexed) = quality(c.tokenSet).second == 4 || Categories.isUHD(c.channel.categoryName)
        fun hasGuide(c: Channel) = c.epgId.isNotEmpty() && !guide[c.epgId].isNullOrEmpty()
        val twinsOf4K = HashMap<Int, List<Int>>()
        val guideless4K = live.filter { is4KChannel(it) && !hasGuide(it.channel) }
        if (guideless4K.isNotEmpty()) {
            val hdByKey = HashMap<String, MutableList<Int>>()
            for (c in live) if (!is4KChannel(c) && hasGuide(c.channel)) {
                hdByKey.getOrPut(FourKTwin.key(c.channel.name)) { mutableListOf() }.add(c.channel.id)
            }
            for (c in guideless4K) {
                val k = FourKTwin.key(c.channel.name)
                if (k.isEmpty()) continue
                val found = hdByKey[k] ?: FourKTwin.regionalKeys(c.channel.name).flatMap { hdByKey[it] ?: emptyList() }
                if (found.isNotEmpty()) twinsOf4K[c.channel.id] = found
            }
        }

        val byKey = keys.associateBy { it.game.id }
        val claimedChannel = HashMap<Int, MutableList<GameKey>>()
        for ((gid, cids) in nameHits) {
            val gk = byKey[gid] ?: continue
            for (cid in cids) claimedChannel.getOrPut(cid) { mutableListOf() }.add(gk)
        }
        val claimedEpg = HashMap<String, MutableList<GameKey>>()
        for ((gid, epgs) in guideHits) {
            val gk = byKey[gid] ?: continue
            for (epg in epgs) claimedEpg.getOrPut(epg) { mutableListOf() }.add(gk)
        }
        fun claimedByOtherGame(cid: Int, epgId: String, k: GameKey): Boolean {
            fun overlaps(other: GameKey) = other.game.id != k.game.id && other.from < k.to && k.from < other.to
            if (claimedChannel[cid]?.any(::overlaps) == true) return true
            if (epgId.isNotEmpty() && claimedEpg[epgId]?.any(::overlaps) == true) return true
            return false
        }

        val result = HashMap<String, List<StreamMatch>>()
        for (k in keys) {
            val id = k.game.id
            val named = nameHits[id] ?: emptySet<Int>()
            // 3.153: a guide hit from an earlier slot doesn't count once the channel's guide, at the game's time
            // (now for a live game), moves on to another sport or a different game. Channels named for the teams stay.
            val inGuide = (guideHits[id] ?: emptySet<String>()).flatMap { byEpg[it] ?: emptyList() }.filter { cid ->
                cid in named || byId[cid]?.let { guideShowsDifferentGame(it.channel, k, guide) } != true
            }.toSet()
            val broadcast = HashMap<Int, String>()
            val likely = HashMap<Int, String>()
            // Channels confirmed as the 4K feed carrying this game (TSN's 4K schedule or Sportsnet's rule).
            val fourKFeed = HashSet<Int>()
            val all = k.game.broadcasters.map { Broadcast(it, null, true) } + (extras[id] ?: emptyList())
            // 4K feeds first, so "TSN 4K" labels its channel before plain "TSN" does.
            val sources = all.filter { is4KBroadcaster(it.name) } + all.filterNot { is4KBroadcaster(it.name) }
            for (b in sources) {
                val label = b.country?.let { "${b.name} ($it)" } ?: b.name
                for (cid in broadcasterHits[b.name] ?: emptySet()) {
                    if (cid in broadcast) continue
                    val ic = byId[cid] ?: continue
                    if (cid !in named && cid !in inGuide && (aboutOtherSport(ic, k) || isOtherEvent(ic) ||
                            claimedByOtherGame(cid, ic.channel.epgId, k) ||
                            (!is4KBroadcaster(b.name) && guideShowsOtherSport(ic.channel, k, guide)))) continue
                    // A network named for a country only matches channels for that country (or with no country).
                    val actual = countryOf(ic.channel)
                    if (b.country != null && actual != null && actual != b.country) continue
                    if (b.confirmed) {
                        broadcast[cid] = label
                        likely.remove(cid)
                        if (is4KBroadcaster(b.name)) fourKFeed += cid
                    } else if (cid !in likely && guideAllows(ic.channel, k, guide)) {
                        likely[cid] = label
                    }
                }
            }
            // 3.105: networks whose 4K feed is confirmed for this game ("tsn" / "sportsnet"); the Raptors rule below
            // only promotes a network's 4K channel when it is one of them (or none is confirmed).
            val confirmed4K = all.filter { is4KBroadcaster(it.name) }
                .map { if (it.name.lowercase().startsWith("tsn")) "tsn" else "sportsnet" }.toSet()
            // 3.121: guide-less 4K channels whose HD version's guide shows this game, with that HD channel's name.
            val twinShows = HashMap<Int, String>()
            for ((fourK, hd) in twinsOf4K) {
                if (fourK in named || fourK in inGuide) continue
                val hit = hd.firstOrNull { it in named || it in inGuide } ?: continue
                byId[hit]?.let { twinShows[fourK] = it.channel.name }
            }
            val twinFamilies = twinShows.keys.mapNotNull { byId[it]?.let { c -> FourKTwin.family(c.channel.name) } }.toSet()
            val list = mutableListOf<StreamMatch>()
            for (cid in named + inGuide + broadcast.keys + likely.keys + twinShows.keys) {
                val c = byId[cid] ?: continue
                val reasons = mutableListOf<String>()
                var score = 0
                if (cid in named) { reasons += "Channel name has the teams"; score += 3 }
                if (cid in inGuide) { reasons += "In the guide"; score += 3 }
                val b = broadcast[cid]
                if (b != null) { reasons += "Broadcaster: $b"; score += 2 }
                else likely[cid]?.let { reasons += "Usually on: $it"; score += 1 }
                var q = quality(c.tokenSet)
                if (q.second < 4 && Categories.isUHD(c.channel.categoryName)) q = "4K" to 4
                measured[cid]?.let { q = it to rankOf(it) }
                // 4K channels mostly carry only chosen events, so the network alone isn't enough.
                val twinHd = twinShows[cid]
                if (twinHd != null) {
                    // 3.121: its HD version's guide has this game, so this 4K channel is the one carrying it.
                    reasons.clear()
                    reasons += "4K version of $twinHd, whose guide shows this game"
                    score = 2
                    fourKFeed += cid
                } else if (q.second == 4 && cid !in named && cid !in inGuide) {
                    // 3.121: its HD versions' guides all show another game or sport right now ("4K: Sportsnet" while
                    // every regional Sportsnet has NHL hockey), or another 4K channel of the same network is the
                    // one whose HD guide has this game ("4K: Sportsnet ONE"): leave it out.
                    val judged = twinsOf4K[cid]?.mapNotNull { byId[it]?.channel } ?: emptyList()
                    if (judged.isNotEmpty() && judged.all { guideShowsDifferentGame(it, k, guide) }) continue
                    if (FourKTwin.family(c.channel.name) in twinFamilies) continue
                    val homeFeed = cid in fourKFeed
                    if (!homeFeed && !guideAllows(c.channel, k, guide)) continue
                    if (homeFeed && guideShowsDifferentGame(c.channel, k, guide)) continue
                    val network = broadcast[cid] ?: likely[cid] ?: ""
                    reasons.clear()
                    if (homeFeed) {
                        // 2.66: the network's 4K schedule (or rule) has this game, so its 4K channel counts even when
                        // its guide doesn't name the game (TSN 4K for the Raptors).
                        reasons += "$network: this game is in 4K"
                        score = 2
                    } else if (isRaptorsNetwork(k.game, network) &&
                        (confirmed4K.isEmpty() || (if (network.lowercase().startsWith("tsn")) "tsn" else "sportsnet") in confirmed4K)) {
                        // 3.48 (Sunny): TSN or Sportsnet showing a Raptors game: their 4K channels go up top under 4K.
                        reasons += "4K version of $network, which is showing this Raptors game"
                        score = 2
                        fourKFeed += cid
                    } else {
                        reasons += "4K version of $network, not confirmed for this game"
                        score = 1
                    }
                }
                // A stream whose name or guide names the game is never put away with the local stations.
                val confirmed = cid in named || cid in inGuide
                list += StreamMatch(c.channel, reasons.joinToString(" · "), score, q.first, q.second, cid in recent,
                    !confirmed && cid !in fourKFeed && isLocal(c.channel), score == 1, countryOf(c.channel))
            }
            result[id] = list.sortedWith(Comparator { a, b ->
                when {
                    a.hidden != b.hidden -> if (!a.hidden) -1 else 1
                    a.is4K != b.is4K -> if (a.is4K) -1 else 1
                    a.score != b.score -> b.score - a.score
                    a.recent != b.recent -> if (a.recent) -1 else 1
                    a.qualityRank != b.qualityRank -> b.qualityRank - a.qualityRank
                    else -> a.channel.name.compareTo(b.channel.name)
                }
            })
        }
        return result
    }

    /** "Packers at Bears", "Celtics vs. Raptors", "Rangers @ Bruins": a guide title that names two sides (used by the 4K check). */
    fun looksLikeMatchup(lower: String): Boolean =
        listOf(" vs ", " vs. ", " v ", " at ", " @ ", " versus ").any { lower.contains(it) }

    private fun rank(label: String) = when (label) { "4K" -> 4; "1080p" -> 3; "720p", "HD" -> 2; else -> 1 }

    /**
     * Sports with no schedule feed (pickleball): events built from what the guide says is on now or in the next six
     * hours (anything on a channel named for the sport, or titled with its words anywhere), with the channels showing
     * them as the streams. The sport's own channels follow as entries of their own, after the events.
     */
    fun guideEvents(league: League, channels: List<Indexed>, guide: Map<String, List<Programme>>,
                    measured: Map<Int, String>, now: Long): Pair<List<Game>, Map<String, List<StreamMatch>>> {
        data class Found(val title: String, val start: Long, val end: Long, val channels: MutableList<Indexed>)
        val words = league.keywords + league.name.lowercase()
        val sportName = league.name.lowercase()
        val own = channels.filter { it.channel.name.lowercase().contains(sportName) }
        val ownIds = own.map { it.channel.id }.toSet()
        val found = LinkedHashMap<String, Found>()
        // Only what's on now or later today (not 3 a.m. tomorrow), at most six hours ahead.
        val midnight = java.util.Calendar.getInstance().apply {
            timeInMillis = now; set(java.util.Calendar.HOUR_OF_DAY, 0); set(java.util.Calendar.MINUTE, 0)
            set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0); add(java.util.Calendar.DAY_OF_MONTH, 1)
        }.timeInMillis
        val until = minOf(now + 6 * 3600_000L, midnight)
        // The sport's own channels get one card each (below); their schedules aren't split into cards.
        for (c in channels) {
            if (c.channel.epgId.isEmpty() || c.channel.id in ownIds) continue
            // Shows on sports channels only (2.74): a kids' or Netflix channel with "boxing" in an episode title isn't one.
            if (!CategoryGrouping.isSports(c.channel.categoryName) && !CategoryGrouping.isSports(c.channel.name)) continue
            for (p in (guide[c.channel.epgId] ?: continue).overlapping(now, until)) {
                val lower = p.title.lowercase()
                if (p.words.none { it in words } && !lower.contains(sportName)) continue
                val key = lower.filter { it.isLetterOrDigit() } + "-" + (p.start / 900_000L)
                found.getOrPut(key) { Found(p.title, p.start, p.end, mutableListOf()) }.channels.add(c)
            }
        }
        fun streamFor(c: Indexed, reason: String): StreamMatch {
            val q = measured[c.channel.id]?.let { it to rank(it) } ?: quality(c.tokenSet)
            return StreamMatch(c.channel, reason, 3, q.first, q.second, false, false, false, country(c.channel))
        }
        val games = mutableListOf<Game>()
        val matches = HashMap<String, List<StreamMatch>>()
        for ((key, f) in found) {
            val live = f.start <= now
            val id = "guide-${league.id}-$key"
            games.add(Game(id, league, f.start, if (live) GameState.LIVE else GameState.UPCOMING,
                if (live) "Live" else clockTime(f.start), Team.none, Team.none, emptyList(), isEvent = true,
                eventTitle = f.title,
                eventDetail = if (f.channels.size == 1) "On ${f.channels[0].channel.name}" else "On ${f.channels.size} channels"))
            matches[id] = f.channels.map { streamFor(it, "In the guide") }.sortedByDescending { it.qualityRank }
        }
        games.sortBy { it.start ?: Long.MAX_VALUE }
        for (c in own.sortedBy { it.channel.name }) {
            val id = "guide-${league.id}-ch-${c.channel.id}"
            val current = guide[c.channel.epgId]?.on(now)
            games.add(Game(id, league, null, GameState.UPCOMING, "Channel", Team.none, Team.none, emptyList(),
                isEvent = true, eventTitle = c.channel.name, eventDetail = current?.let { "Now: ${it.title}" } ?: "",
                isChannel = true))
            matches[id] = listOf(streamFor(c, "${league.name} channel"))
        }
        return games to matches
    }
}
