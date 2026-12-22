package ca.sunny9781.courtside

/**
 * 3.162 (Sunny): a small picture of every Premium feature, for Settings › Premium. Drawn in code (no image files, so
 * nothing to load on an older Fire Stick), with made-up teams and channels and no real logos.
 *
 * Every picture is 320 wide and 180 high in its own units; [Pen] scales that to whatever size it is shown at.
 */
object PremiumPictures {
    private const val NIGHT = 0xFF0E0D18
    private const val CARD = 0xFF1D1B33
    private const val RAISED = 0xFF332C52
    private const val LINE = 0xFF4A4270
    private const val WHITE = 0xFFF5F6FA
    private const val DARK = 0xFF07080D
    private const val MUTED = 0xFFA9AEC2
    private const val ORANGE = 0xFFFF8A3D
    private const val PINK = 0xFFFF3D77
    private const val GREEN = 0xFF4ADE80
    private const val AMBER = 0xFFFACC15
    private const val RED = 0xFFF87171

    /** What each picture shows, for screen readers. */
    fun describe(feature: Premium.Feature): String = "Example picture: ${feature.title}"

    fun draw(p: Pen, feature: Premium.Feature) {
        p.gradient(0f, 0f, 320f, 180f, 0f, 0xFF1C1836, NIGHT, down = true)
        when (feature) {
            Premium.Feature.GAME_FEEDS -> gameFeeds(p)
            Premium.Feature.SCORES -> scores(p)
            Premium.Feature.MULTIVIEW -> multiview(p)
            Premium.Feature.ACCOUNTS -> logins(p)
            Premium.Feature.FOLDERS -> folders(p)
            Premium.Feature.CLUTCH -> clutch(p)
            Premium.Feature.STATS -> stats(p)
            Premium.Feature.INDICATORS -> indicators(p)
            Premium.Feature.TRANSPARENT -> transparent(p)
            Premium.Feature.PIN -> pin(p)
            Premium.Feature.FAVOURITES -> favourites(p)
            Premium.Feature.HIDE -> hide(p)
            Premium.Feature.SPORTS -> sports(p)
            Premium.Feature.SD -> sd(p)
            Premium.Feature.PAUSE -> pause(p)
            Premium.Feature.RECENT -> recent(p)
        }
    }

    // ---- The features

    private fun gameFeeds(p: Pen) {
        p.box(16f, 12f, 288f, 38f, 9f, CARD)
        p.text("Owls at Narwhals", 28f, 37f, 16f, WHITE, bold = true)
        pill(p, 292f, 31f, "LIVE", RED, DARK)
        val feeds = listOf("Sports One" to "4K", "Arena TV" to "1080p", "City Sports" to "720p")
        feeds.forEachIndexed { i, (name, quality) ->
            val y = 58f + i * 38f
            row(p, y, picked = i == 0)
            p.play(34f, y + 16f, 6f, if (i == 0) DARK else MUTED)
            p.text(name, 50f, y + 21.5f, 15f, if (i == 0) DARK else WHITE, bold = true)
            p.text(quality, 292f, y + 21f, 14f, if (i == 0) DARK else MUTED, bold = true, right = true)
        }
    }

    private fun scores(p: Pen) {
        game(p, 14f, "3rd · 5:20", "Owls", "78", "Narwhals", "74")
        game(p, 98f, "2nd · 11:08", "Otters", "1", "Armadillos", "3")
    }

    private fun game(p: Pen, y: Float, time: String, away: String, awayScore: String, home: String, homeScore: String) {
        val awayLeads = awayScore.toInt() > homeScore.toInt()
        p.box(16f, y, 288f, 70f, 9f, CARD)
        p.text(away, 30f, y + 29f, 17f, WHITE, bold = true)
        p.text(home, 30f, y + 55f, 17f, WHITE, bold = true)
        p.text(awayScore, 192f, y + 29f, 19f, if (awayLeads) GREEN else RED, bold = true, right = true)
        p.text(homeScore, 192f, y + 55f, 19f, if (awayLeads) RED else GREEN, bold = true, right = true)
        p.circle(217f, y + 35f, 4f, RED)
        p.text(time, 228f, y + 40f, 14f, MUTED)
    }

    private fun multiview(p: Pen) {
        val w = 146f
        val h = 80f
        for (i in 0 until 4) {
            val x = 11f + (i % 2) * (w + 6f)
            val y = 7f + (i / 2) * (h + 6f)
            when (i) { 0 -> court(p, x, y, w, h); 1 -> pitch(p, x, y, w, h); 2 -> rink(p, x, y, w, h); else -> tennis(p, x, y, w, h) }
        }
        // The tile with the sound.
        p.outline(11f, 7f, w, h, 7f, 3f, ORANGE)
        p.box(18f, 14f, 26f, 20f, 6f, 0xD907080D)
        p.shape(ORANGE, 23f, 21f, 27f, 21f, 32f, 17f, 32f, 31f, 27f, 27f, 23f, 27f)
        p.arc(31f, 24f, 6f, -50f, 100f, 1.6f, ORANGE)
    }

    private fun logins(p: Pen) {
        val names = listOf("Home", "Cottage", "Travel")
        names.forEachIndexed { i, name ->
            val y = 12f + i * 54f
            p.box(16f, y, 288f, 47f, 9f, CARD)
            if (i == 0) p.outline(16f, y, 288f, 47f, 9f, 2f, ORANGE)
            p.circle(41f, y + 18f, 6f, if (i == 0) ORANGE else MUTED)
            p.box(30f, y + 26f, 22f, 11f, 5.5f, if (i == 0) ORANGE else MUTED)
            p.text(name, 66f, y + 30f, 17f, WHITE, bold = true)
            if (i == 0) switch(p, 254f, y + 13f, true)
            else p.text("Switch", 290f, y + 29f, 14f, ORANGE, bold = true, right = true)
        }
    }

    private fun folders(p: Pen) {
        folder(p, 10f, 16f, "Canada", "214", open = false)
        folder(p, 43f, 16f, "India", "160", open = true)
        folder(p, 76f, 44f, "Punjabi", "42", open = false, picked = true)
        folder(p, 109f, 44f, "Hindi", "118", open = false)
        folder(p, 142f, 16f, "Italy", "87", open = false)
    }

    private fun folder(p: Pen, y: Float, x: Float, name: String, count: String, open: Boolean, picked: Boolean = false) {
        p.box(x, y, 304f - x, 29f, 8f, if (picked) WHITE else CARD)
        val ink = if (picked) DARK else WHITE
        val icon = if (picked) DARK else ORANGE
        p.box(x + 12f, y + 8f, 9f, 5f, 2f, icon)
        p.box(x + 12f, y + 10f, 20f, 12f, 2.5f, icon)
        p.text(name, x + 42f, y + 20f, 15f, ink, bold = true)
        p.text(count, 276f, y + 19.5f, 13f, if (picked) DARK else MUTED, right = true)
        if (open) p.shape(MUTED, 284f, y + 12f, 294f, y + 12f, 289f, y + 18f)
        else p.shape(if (picked) DARK else MUTED, 286f, y + 9.5f, 292f, y + 14.5f, 286f, y + 19.5f)
    }

    private fun clutch(p: Pen) {
        court(p, 0f, 0f, 320f, 180f)
        p.box(66f, 10f, 244f, 58f, 10f, 0xF7241F3A)
        p.outline(66f, 10f, 244f, 58f, 10f, 2f, ORANGE, PINK)
        p.flame(85f, 39f, 13f, ORANGE)
        p.text("CLUTCH ALERT", 102f, 26f, 10.5f, ORANGE, bold = true)
        p.text("OWLS 101 – 100 OTTERS", 102f, 43f, 12.5f, WHITE, bold = true)
        p.text("4th · 0:42", 102f, 59f, 12f, MUTED)
        pill(p, 302f, 55f, "Watch", ORANGE, DARK)
    }

    private fun stats(p: Pen) {
        pitch(p, 0f, 0f, 320f, 180f)
        p.box(150f, 10f, 160f, 160f, 9f, 0xE60E0D18)
        p.text("Stats for nerds", 162f, 30f, 13.5f, ORANGE, bold = true)
        val lines = listOf("Speed" to "8.2 Mbps", "Picture" to "1080p 60", "Buffer" to "4.1 s", "Stalls" to "0", "Dropped" to "2")
        lines.forEachIndexed { i, (name, value) ->
            val y = 50f + i * 18f
            p.text(name, 162f, y, 12.5f, MUTED)
            p.text(value, 300f, y, 12.5f, WHITE, bold = true, right = true)
        }
        // How the speed went over the last while.
        val bars = intArrayOf(13, 17, 15, 20, 18, 22, 19, 9, 16, 21, 19, 23, 20)
        bars.forEachIndexed { i, high -> p.box(162f + i * 10.7f, 162f - high, 8f, high.toFloat(), 1.5f, if (high < 12) AMBER else GREEN) }
    }

    private fun indicators(p: Pen) {
        val feeds = listOf(Triple("Sports One", "Plays smoothly", GREEN), Triple("Arena TV", "Stalls sometimes", AMBER), Triple("City Sports", "Stalls a lot", RED))
        feeds.forEachIndexed { i, (name, how, colour) ->
            val y = 11f + i * 54f
            p.box(30f, y, 274f, 49f, 9f, CARD)
            p.box(16f, y + 2f, 7f, 45f, 3.5f, colour)
            p.text(name, 44f, y + 21f, 16f, WHITE, bold = true)
            p.text(how, 44f, y + 39f, 13f, colour)
        }
    }

    private fun transparent(p: Pen) {
        court(p, 0f, 0f, 320f, 180f)
        p.box(0f, 0f, 320f, 180f, 0f, 0x4D07080D)
        val list = listOf("Basketball", "Football", "Hockey", "Tennis")
        list.forEachIndexed { i, name ->
            val y = 14f + i * 39f
            p.box(12f, y, 104f, 33f, 8f, if (i == 0) WHITE else 0x8C161527)
            p.text(name, 24f, y + 21.5f, 14f, if (i == 0) DARK else WHITE, bold = true)
        }
        for (i in 0 until 4) {
            val x = 126f + (i % 2) * 94f
            val y = 14f + (i / 2) * 78f
            p.box(x, y, 88f, 72f, 8f, 0x8C161527)
            p.outline(x, y, 88f, 72f, 8f, 1f, 0x3DFFFFFF)
            val teams = listOf("Owls" to "Otters", "Moles" to "Newts", "Herons" to "Yaks", "Geckos" to "Llamas")[i]
            p.text(teams.first, x + 12f, y + 31f, 14f, WHITE, bold = true)
            p.text(teams.second, x + 12f, y + 53f, 14f, WHITE, bold = true)
        }
    }

    private fun pin(p: Pen) {
        val rows = listOf("Cartoons", "Late Movies", "Music Hits")
        rows.forEachIndexed { i, name ->
            val y = 12f + i * 54f
            p.box(14f, y, 148f, 47f, 9f, CARD)
            p.text(name, 28f, y + 29f, 14.5f, if (i == 1) MUTED else WHITE, bold = true)
            if (i == 1) p.lock(144f, y + 24f, 8f, ORANGE)
        }
        p.box(174f, 12f, 132f, 155f, 10f, RAISED)
        p.text("Enter PIN", 240f, 34f, 14.5f, WHITE, bold = true, centre = true)
        for (i in 0 until 4) {
            val x = 207f + i * 22f
            if (i < 2) p.circle(x, 52f, 6f, ORANGE) else p.ring(x, 52f, 5f, 2f, MUTED)
        }
        for (i in 0 until 9) {
            val x = 186f + (i % 3) * 38f
            val y = 68f + (i / 3) * 32f
            p.box(x, y, 32f, 27f, 6f, if (i == 4) WHITE else NIGHT)
            p.text("${i + 1}", x + 16f, y + 19f, 15f, if (i == 4) DARK else WHITE, bold = true, centre = true)
        }
    }

    private fun favourites(p: Pen) {
        val list = listOf("Sports One", "News Now", "Arena TV", "Kids Club")
        list.forEachIndexed { i, name ->
            val y = 10f + i * 41f
            row(p, y + 2f, picked = false, high = 35f)
            p.heart(37f, y + 20f, 9f, if (i < 2) PINK else LINE)
            p.text(name, 58f, y + 25f, 15.5f, if (i < 2) WHITE else MUTED, bold = true)
            if (i < 2) p.text("Favourite", 292f, y + 24.5f, 13f, PINK, right = true)
        }
    }

    private fun hide(p: Pen) {
        val list = listOf("Sports One", "Shopping", "News Now", "Weather")
        list.forEachIndexed { i, name ->
            val y = 12f + i * 41f
            val gone = i % 2 == 1
            row(p, y, picked = false, high = 35f, faint = gone)
            p.text(name, 32f, y + 23f, 15.5f, if (gone) 0xFF6D7086 else WHITE, bold = true)
            if (gone) {
                p.text("Hidden", 262f, y + 22.5f, 13f, MUTED, right = true)
                p.eyeOff(280f, y + 17.5f, 11f, MUTED)
            }
        }
    }

    private fun sports(p: Pen) {
        val list = listOf("Basketball", "Hockey", "Golf", "Tennis")
        list.forEachIndexed { i, name ->
            val y = 12f + i * 41f
            val on = i < 2 || i == 3
            row(p, y, picked = false, high = 35f, faint = !on)
            p.heart(37f, y + 18f, 9f, if (i == 0) PINK else LINE)
            p.text(name, 58f, y + 23f, 15.5f, if (on) WHITE else 0xFF6D7086, bold = true)
            switch(p, 256f, y + 7f, on)
        }
    }

    private fun sd(p: Pen) {
        val list = listOf(Triple("Sports One", "4K", true), Triple("Arena TV", "HD", true), Triple("Sports One", "SD", false), Triple("Arena TV", "SD", false))
        list.forEachIndexed { i, (name, quality, on) ->
            val y = 12f + i * 41f
            row(p, y, picked = false, high = 35f, faint = !on)
            p.text(name, 32f, y + 23f, 15.5f, if (on) WHITE else 0xFF6D7086, bold = true)
            pill(p, 292f, y + 17.5f, quality, if (on) GREEN else LINE, if (on) DARK else MUTED)
            if (!on) p.line(26f, y + 17.5f, 136f, y + 17.5f, 2f, RED)
        }
    }

    private fun pause(p: Pen) {
        rink(p, 0f, 0f, 320f, 180f)
        p.box(0f, 0f, 320f, 180f, 0f, 0x4007080D)
        p.circle(160f, 74f, 30f, 0xD907080D)
        p.box(148f, 60f, 8f, 28f, 2f, WHITE)
        p.box(164f, 60f, 8f, 28f, 2f, WHITE)
        p.box(12f, 128f, 296f, 42f, 9f, 0xE60E0D18)
        p.text("Paused", 24f, 147f, 13.5f, WHITE, bold = true)
        p.text("2:10 behind live", 296f, 147f, 13.5f, MUTED, right = true)
        p.box(24f, 156f, 272f, 5f, 2.5f, LINE)
        p.box(24f, 156f, 170f, 5f, 2.5f, ORANGE)
        p.circle(194f, 158.5f, 6f, WHITE)
    }

    private fun recent(p: Pen) {
        p.text("Recently watched", 16f, 32f, 16f, WHITE, bold = true)
        val list = listOf("Sports One" to "Just now", "Arena TV" to "20 min ago", "News Now" to "1 hour ago")
        list.forEachIndexed { i, (name, ago) ->
            val x = 14f + i * 99f
            val picked = i == 0
            p.box(x, 48f, 94f, 116f, 9f, if (picked) WHITE else CARD)
            when (i) { 0 -> court(p, x + 6f, 54f, 82f, 56f); 1 -> pitch(p, x + 6f, 54f, 82f, 56f); else -> news(p, x + 6f, 54f, 82f, 56f) }
            p.text(name, x + 47f, 132f, 13f, if (picked) DARK else WHITE, bold = true, centre = true)
            p.text(ago, x + 47f, 150f, 12f, if (picked) 0xFF4B4E60 else MUTED, centre = true)
        }
    }

    // ---- The pieces they share

    private fun row(p: Pen, y: Float, picked: Boolean, high: Float = 32f, faint: Boolean = false) =
        p.box(16f, y, 288f, high, 8f, if (picked) WHITE else if (faint) 0xFF14131F else CARD)

    /** A small coloured label; `right` is its right edge, `middle` its middle. */
    private fun pill(p: Pen, right: Float, middle: Float, text: String, fill: Long, ink: Long) {
        val w = p.width(text, 12f) + 16f
        p.box(right - w, middle - 9.5f, w, 19f, 9.5f, fill)
        p.text(text, right - w / 2, middle + 4.5f, 12f, ink, bold = true, centre = true)
    }

    private fun switch(p: Pen, x: Float, y: Float, on: Boolean) {
        if (on) p.gradient(x, y, 36f, 20f, 10f, ORANGE, PINK, down = false) else p.box(x, y, 36f, 20f, 10f, RAISED)
        p.circle(if (on) x + 26f else x + 10f, y + 10f, 7.5f, if (on) 0xFFFFFFFF else MUTED)
    }

    /** A basketball court seen from the stands. */
    private fun court(p: Pen, x: Float, y: Float, w: Float, h: Float) = p.inside(x, y, w, h, if (w < 300f) 7f else 0f) {
        p.gradient(x, y, w, h, 0f, 0xFF263B66, 0xFF141E36, down = true)
        p.shape(0xFF8A5C38, x + w * 0.20f, y + h * 0.42f, x + w * 0.80f, y + h * 0.42f, x + w * 1.02f, y + h * 1.02f, x - w * 0.02f, y + h * 1.02f)
        val t = w / 190f
        p.line(x + w * 0.5f, y + h * 0.42f, x + w * 0.5f, y + h, t, 0x80FFFFFF)
        p.oval(x + w * 0.40f, y + h * 0.60f, w * 0.20f, h * 0.20f, t, 0x80FFFFFF)
        p.line(x + w * 0.20f, y + h * 0.42f, x + w * 0.80f, y + h * 0.42f, t, 0x80FFFFFF)
        players(p, x, y, w, h, 0xFFFFD166, 0xFF7CC4FF)
        p.circle(x + w * 0.56f, y + h * 0.54f, h * 0.026f, 0xFFFF9A4A)
    }

    /** A soccer pitch. */
    private fun pitch(p: Pen, x: Float, y: Float, w: Float, h: Float) = p.inside(x, y, w, h, if (w < 300f) 7f else 0f) {
        p.box(x, y, w, h, 0f, 0xFF1F6B3A)
        for (i in 0 until 4) p.box(x + w * i / 4f, y, w / 8f, h, 0f, 0xFF25783F)
        val t = w / 190f
        p.line(x + w * 0.5f, y, x + w * 0.5f, y + h, t, 0x99FFFFFF)
        p.oval(x + w * 0.38f, y + h * 0.28f, w * 0.24f, h * 0.44f, t, 0x99FFFFFF)
        p.outline(x - 8f, y + h * 0.25f, w * 0.14f + 8f, h * 0.5f, 0f, t, 0x99FFFFFF)
        p.outline(x + w * 0.86f, y + h * 0.25f, w * 0.14f + 8f, h * 0.5f, 0f, t, 0x99FFFFFF)
        players(p, x, y, w, h, 0xFFF87171, 0xFFF5F6FA)
        p.circle(x + w * 0.47f, y + h * 0.60f, h * 0.022f, 0xFFFFFFFF)
    }

    /** An ice hockey rink. */
    private fun rink(p: Pen, x: Float, y: Float, w: Float, h: Float) = p.inside(x, y, w, h, if (w < 300f) 7f else 0f) {
        p.box(x, y, w, h, 0f, 0xFFB9CCDD)
        val t = w / 110f
        p.line(x + w * 0.5f, y, x + w * 0.5f, y + h, t, 0xFFC4485A)
        p.line(x + w * 0.32f, y, x + w * 0.32f, y + h, t, 0xFF3F67B5)
        p.line(x + w * 0.68f, y, x + w * 0.68f, y + h, t, 0xFF3F67B5)
        p.oval(x + w * 0.42f, y + h * 0.36f, w * 0.16f, h * 0.28f, t * 0.7f, 0xFF3F67B5)
        players(p, x, y, w, h, 0xFF1E3A6E, 0xFFB83246)
        p.circle(x + w * 0.55f, y + h * 0.62f, h * 0.02f, DARK)
    }

    private fun tennis(p: Pen, x: Float, y: Float, w: Float, h: Float) = p.inside(x, y, w, h, 7f) {
        p.box(x, y, w, h, 0f, 0xFF2F6F5E)
        p.box(x + w * 0.16f, y + h * 0.16f, w * 0.68f, h * 0.68f, 0f, 0xFF3465A4)
        p.outline(x + w * 0.16f, y + h * 0.16f, w * 0.68f, h * 0.68f, 0f, 1f, 0xCCFFFFFF)
        p.line(x + w * 0.5f, y + h * 0.1f, x + w * 0.5f, y + h * 0.9f, 1.6f, 0xFFFFFFFF)
        p.line(x + w * 0.32f, y + h * 0.5f, x + w * 0.68f, y + h * 0.5f, 1f, 0xCCFFFFFF)
        player(p, x + w * 0.12f, y + h * 0.40f, h, 0xFFF5F6FA)
        player(p, x + w * 0.88f, y + h * 0.60f, h, 0xFFFFD166)
        p.circle(x + w * 0.60f, y + h * 0.36f, h * 0.03f, 0xFFE4FF54)
    }

    /** A news desk. */
    private fun news(p: Pen, x: Float, y: Float, w: Float, h: Float) = p.inside(x, y, w, h, 7f) {
        p.gradient(x, y, w, h, 0f, 0xFF3A2A6B, 0xFF201A3D, down = true)
        p.circle(x + w * 0.5f, y + h * 0.36f, h * 0.13f, 0xFFE8BFA0)
        p.box(x + w * 0.35f, y + h * 0.52f, w * 0.30f, h * 0.4f, h * 0.12f, 0xFF4F7BD9)
        p.box(x, y + h * 0.76f, w, h * 0.24f, 0f, RED)
        p.box(x + w * 0.08f, y + h * 0.84f, w * 0.6f, h * 0.07f, 1f, WHITE)
    }

    private fun players(p: Pen, x: Float, y: Float, w: Float, h: Float, one: Long, two: Long) {
        player(p, x + w * 0.27f, y + h * 0.60f, h, one)
        player(p, x + w * 0.44f, y + h * 0.78f, h, one)
        player(p, x + w * 0.60f, y + h * 0.60f, h, one)
        player(p, x + w * 0.36f, y + h * 0.52f, h, two)
        player(p, x + w * 0.66f, y + h * 0.80f, h, two)
        player(p, x + w * 0.76f, y + h * 0.56f, h, two)
    }

    /** One player: a shirt and a head. */
    private fun player(p: Pen, x: Float, y: Float, h: Float, shirt: Long) {
        p.box(x - h * 0.028f, y - h * 0.045f, h * 0.056f, h * 0.10f, h * 0.022f, shirt)
        p.circle(x, y - h * 0.072f, h * 0.026f, 0xFFE8BFA0)
    }
}
