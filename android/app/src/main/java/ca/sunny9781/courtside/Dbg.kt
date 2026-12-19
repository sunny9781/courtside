package ca.sunny9781.courtside

/**
 * 3.140: debug builds only. Writes where focus goes (tag TVTEST in logcat), so the Android TV emulator check
 * (android/tv-focus-test.sh, .github/workflows/tv-focus.yml) can tell which row has focus after each remote press.
 * Release builds log nothing.
 */
object Dbg {
    fun log(msg: String) { if (BuildConfig.DEBUG) android.util.Log.d("TVTEST", msg) }
}
