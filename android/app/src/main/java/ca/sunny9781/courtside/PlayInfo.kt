package ca.sunny9781.courtside

import android.content.Context
import android.content.Intent
import android.net.Uri

/** TipoffTV (Google Play): where its privacy policy lives and how to reach support (shown in Settings). */
object PlayInfo {
    const val PRIVACY = "sunnysideappsca.github.io/tipofftv/privacy.html"
    const val SUPPORT = "sunnysideappsca@gmail.com"

    fun open(context: Context, uri: String) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(uri)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
}
