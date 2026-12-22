package ca.sunny9781.courtside

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * TipoffTV Premium (3.110, Sunny 2026-12-17): the paywall, built but SWITCHED OFF.
 *
 * Free: the guide (Live TV), today's games without their scores or game clock (3.163), one login, channel playback, movies and series.
 * Premium: tapping a game to open its feeds, multiview, several logins, the automatic country and language folders,
 * and Clutch Alert; added the same day: playback stats, the green/amber/red feed indicators, the transparent player,
 * the parental PIN, favourites and recently watched. 3.156 (Sunny 2026-12-22): also live scores,
 * hiding channels and categories, and Hide SD streams. Prices: $1 a month, $6 a year, $12 for life (set in Play Console; the app shows Play's prices).
 *
 * One switch, [LOCKS_ON], decides whether any of this is enforced. While it is false (as shipped) every feature works
 * for everyone, nothing shows a lock and the Premium panel never opens. Locks only ever apply to the Google Play build
 * (TipoffTV, `BuildConfig.PLAY`); Courtside (sideload) and the Apple apps are never locked.
 *
 * The demo login (`demo`/`demo`/`demo`, invented channels only) counts as Premium so Play's reviewers can reach every
 * screen. There is no other way round the locks: no hidden code, gesture or friend mode. Friends and testers get
 * Premium through Play itself (license testers buy for free; promo codes for the lifetime product).
 */
object Premium {
    /** THE master switch. false = no locks anywhere (3.110 shipped this way; on since the launch release). Flip to true to enforce. */
    const val LOCKS_ON = true

    /**
     * Use Play's free-trial offer on monthly and yearly when Play Console has one (the trial's length lives there,
     * on an offer; nothing about it is in the code). false = always the plain base plan, even if a trial exists.
     */
    const val USE_TRIAL = true

    // Play Console product ids. One subscription with two base plans, and one one-time product.
    const val SUBSCRIPTION = "premium"
    const val PLAN_MONTHLY = "monthly"
    const val PLAN_YEARLY = "yearly"
    const val LIFETIME = "premium_lifetime"

    /** The paid features, each with the short reason shown beside its lock and at the top of the panel. */
    enum class Feature(val title: String, val why: String) {
        GAME_FEEDS("Game feeds", "Tap a game to see every channel showing it, matched for you. Free: find it in Live TV."),
        SCORES("Live scores and game clock", "The score and the time left on every game, updated each minute. Free: the games, their start times and which are live."),
        MULTIVIEW("Multiview", "Watch up to four streams at once."),
        ACCOUNTS("Several logins", "Save more than one login and switch between them. Free: one login."),
        FOLDERS("Country and language folders", "Channels, movies and series sorted into folders for you (Country › India › Punjabi). Free: your provider's own categories, A to Z."),
        CLUTCH("Clutch Alert", "A banner while you watch when another game is close near the end, with a way to switch."),
        STATS("Stats for nerds", "Bitrate, buffer, stalls and dropped frames on screen, and every feed of a game compared side by side, to judge each feed's quality."),
        INDICATORS("Feed indicators", "Green, amber and red marks showing how well each feed has played for you."),
        TRANSPARENT("Transparent player", "Keep the game playing full size behind the menus while you browse. Free: the corner mini player."),
        PIN("Parental PIN", "Lock any channel or category with a four-digit PIN."),
        FAVOURITES("Favourites", "Keep your favourite channels and categories at the top of Live TV."),
        HIDE("Hide channels and categories", "Clear out the channels, categories and folders you never watch. Anything already hidden stays hidden, and you can always show it again."),
        SPORTS("Favourite and hide sports", "Keep your sports at the top and switch off the sports and leagues you don't follow. Anything already hidden stays hidden, and you can always show it again."),
        SD("Hide SD streams", "Leaves the low-quality copies of a channel off game screens."),
        PAUSE("Pause and rewind live TV", "Pause a live channel and carry on from there, or go back up to 5 minutes."),
        RECENT("Recently watched", "Jump back to the channels you just watched.");

        /** [why] without its "Free: …" part, for someone who has Premium. */
        val about: String get() = why.substringBefore(" Free:")
    }

    /** A plan as the panel shows it. `price` and `trial` come from Play; null price = Play hasn't answered (yet). */
    data class Plan(val key: String, val name: String, val price: String?, val per: String, val trial: String?)

    /** The prices Sunny chose, shown (greyed, not buyable) only when Play can't be reached. Play's own prices win. */
    val fallbackPlans = listOf(
        Plan(PLAN_MONTHLY, "Monthly", "$1.00", "month", null),
        Plan(PLAN_YEARLY, "Yearly", "$6.00", "year", null),
        Plan(LIFETIME, "Lifetime", "$12.00", "one time", null),
    )

    /** Owns Premium on Google Play (a live subscription or the lifetime purchase). Set by `Billing`. */
    var owned by mutableStateOf(false)

    /** 3.152: what Google Play said last time, read as the app opens (before anything asks what's locked). */
    fun loadSaved(context: android.content.Context) {
        if (enforcing && !owned) owned = context.getSharedPreferences("courtside", android.content.Context.MODE_PRIVATE).getBoolean("premiumOwned", false)
    }

    /** The Premium panel: open, and the feature that opened it (null = opened from Settings). */
    var panelOpen by mutableStateOf(false)
        private set
    var panelFeature by mutableStateOf<Premium.Feature?>(null)
        private set

    /** Locks are enforced: the master switch is on and this is TipoffTV (or a debug build asked to show the locks). */
    val enforcing: Boolean get() = LOCKS_ON && (BuildConfig.PLAY || (BuildConfig.DEBUG && debugFree))

    /** Debug builds only (the `free` start option): the demo login shows the locks, to look at them in screenshots. */
    var debugFree by mutableStateOf(false)

    /** This person may use Premium features (always, while the locks are off). */
    val active: Boolean get() = !enforcing || owned || (Demo.active && !(BuildConfig.DEBUG && debugFree))

    /** The feature shows a lock and won't work. */
    @Suppress("UNUSED_PARAMETER")
    fun locked(feature: Feature): Boolean = !active

    /** Call before using a paid feature: true = it is locked and the panel has opened instead (stop there). */
    fun gate(feature: Feature): Boolean {
        if (!locked(feature)) return false
        open(feature)
        return true
    }

    fun open(feature: Feature? = null) {
        panelFeature = feature
        panelOpen = true
    }

    fun close() {
        panelOpen = false
        panelFeature = null
    }
}
