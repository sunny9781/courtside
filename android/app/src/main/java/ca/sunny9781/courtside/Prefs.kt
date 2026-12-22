package ca.sunny9781.courtside
import android.content.Context

/** Saved settings and the login (in the app's private storage). */
object Prefs {
    private fun prefs(context: Context) = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)

    fun loadCredentials(context: Context): Credentials? {
        val p = prefs(context)
        val server = p.getString("server", null) ?: return null
        return Credentials(server, p.getString("username", "") ?: "", p.getString("password", "") ?: "",
            p.getString("kind", null), p.getString("guide", null))
    }

    fun saveCredentials(context: Context, creds: Credentials?) {
        prefs(context).edit().apply {
            if (creds == null) {
                remove("server"); remove("username"); remove("password"); remove("kind"); remove("guide")
            } else {
                putString("server", creds.server); putString("username", creds.username); putString("password", creds.password)
                // 2.96: M3U playlist accounts (kind "m3u" and an optional guide address).
                if (creds.kind != null) putString("kind", creds.kind) else remove("kind")
                if (creds.guide != null) putString("guide", creds.guide) else remove("guide")
            }
        }.apply()
    }

    /**
     * Every saved login, the one switched on included (2.91). Only one is on at a time: that one is also kept in
     * "server"/"username"/"password" above. Installs from before 2.91 start with just their current login.
     */
    fun loadAccounts(context: Context): List<Credentials> {
        val raw = prefs(context).getString("accounts", null) ?: return listOfNotNull(loadCredentials(context))
        return runCatching {
            val array = org.json.JSONArray(raw)
            (0 until array.length()).map { i ->
                val o = array.getJSONObject(i)
                // "kind" and "guide" (2.96) are missing from accounts saved before M3U playlists.
                Credentials(o.optString("server"), o.optString("username"), o.optString("password"),
                    o.optString("kind").takeUnless { o.isNull("kind") || it.isEmpty() },
                    o.optString("guide").takeUnless { o.isNull("guide") || it.isEmpty() })
            }
        }.getOrElse { listOfNotNull(loadCredentials(context)) }
    }

    fun saveAccounts(context: Context, accounts: List<Credentials>) {
        val array = org.json.JSONArray()
        accounts.forEach {
            val o = org.json.JSONObject().put("server", it.server).put("username", it.username).put("password", it.password)
            it.kind?.let { k -> o.put("kind", k) }
            it.guide?.let { g -> o.put("guide", g) }
            array.put(o)
        }
        prefs(context).edit().putString("accounts", array.toString()).apply()
    }

    fun bufferMs(context: Context) = prefs(context).getInt("bufferMs", 2000)
    fun matchFrameRate(context: Context) = prefs(context).getBoolean("matchFrameRate", false)
    fun setMatchFrameRate(context: Context, on: Boolean) = prefs(context).edit().putBoolean("matchFrameRate", on).apply()
    fun showForeign(context: Context) = prefs(context).getBoolean("showForeign", false)
    fun setShowForeign(context: Context, on: Boolean) = prefs(context).edit().putBoolean("showForeign", on).apply()
}

