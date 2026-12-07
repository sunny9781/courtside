package ca.sunny9781.courtside

import android.content.Context

/**
 * Which kind of device this is: a TV (Android TV, Google TV, Fire TV) gets the remote-driven TV app, anything else
 * (a phone or tablet) gets the touch app, laid out like the iPhone app. One APK for both.
 */
object Device {
    private var known: Boolean? = null

    fun isTv(context: Context): Boolean = known ?: run {
        val ui = context.getSystemService(Context.UI_MODE_SERVICE) as? android.app.UiModeManager
        val pm = context.packageManager
        val tv = ui?.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION ||
            pm.hasSystemFeature(android.content.pm.PackageManager.FEATURE_LEANBACK) ||
            pm.hasSystemFeature("amazon.hardware.fire_tv") ||
            !pm.hasSystemFeature(android.content.pm.PackageManager.FEATURE_TOUCHSCREEN)
        known = tv
        tv
    }

    /** Set once in MainActivity before anything is drawn. */
    var tv = true
        private set

    fun detect(context: Context) { tv = isTv(context) }
}

/**
 * Which buttons this TV's remote has, so Settings › Tips only talks about buttons that are there (Sunny 3.37: the
 * Chromecast remote has no Play/Pause). Google's own boxes (Chromecast with Google TV, Google TV Streamer) ship a
 * remote without Play/Pause or channel keys; other boxes usually have Play/Pause. A press of a key proves it's there,
 * so a different remote paired later still gets its tips.
 */
object RemoteKeys {
    data class Keys(val playPause: Boolean, val channel: Boolean)

    private const val PREFS = "remote"
    private var playPauseSeen: Boolean? = null
    private var channelSeen: Boolean? = null

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Google-made TV boxes, whose remotes have no Play/Pause button. */
    private val googleBox: Boolean
        get() = android.os.Build.MANUFACTURER.equals("Google", ignoreCase = true)

    fun of(context: Context): Keys {
        val p = prefs(context)
        return Keys(
            playPause = p.getBoolean("playPause", false) || !googleBox,
            channel = p.getBoolean("channel", false),
        )
    }

    /** Every key press on a TV passes through here (MainActivity.dispatchKeyEvent); it only writes once per key. */
    fun saw(context: Context, keyCode: Int) {
        when (keyCode) {
            android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, android.view.KeyEvent.KEYCODE_MEDIA_PLAY,
            android.view.KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                if (playPauseSeen == true) return
                playPauseSeen = true
                prefs(context).edit().putBoolean("playPause", true).apply()
            }
            android.view.KeyEvent.KEYCODE_CHANNEL_UP, android.view.KeyEvent.KEYCODE_CHANNEL_DOWN -> {
                if (channelSeen == true) return
                channelSeen = true
                prefs(context).edit().putBoolean("channel", true).apply()
            }
        }
    }
}
