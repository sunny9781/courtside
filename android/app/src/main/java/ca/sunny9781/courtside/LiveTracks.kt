package ca.sunny9781.courtside

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.ts.TsExtractor

/**
 * 3.155 (Sunny): the audio languages and subtitles of the live channel in the main player, for the picker in full
 * screen. Offered only when there is something to choose: two audio tracks or more, or any subtitles.
 *
 * What you pick is remembered for other channels: the audio language, and subtitles on or off with their language. Until
 * something is picked, nothing here changes how a channel opens.
 *
 * North American closed captions travel inside the picture and channels rarely say whether they have any, so they are
 * only offered once real caption text has gone by ([CaptionWatch]).
 */
@OptIn(UnstableApi::class)
object LiveTracks {
    /** One line in the picker. */
    class Choice(val label: String, val selected: Boolean, val pick: () -> Unit)

    /** Empty unless there are two or more to choose from. */
    var audio by mutableStateOf<List<Choice>>(emptyList())
        private set
    /** "Off" first, then what the channel sends. Empty when it sends none. */
    var text by mutableStateOf<List<Choice>>(emptyList())
        private set
    val available: Boolean get() = audio.isNotEmpty() || text.isNotEmpty()

    private const val AUDIO_LANGUAGE = "liveAudioLanguage"
    private const val SUBTITLES = "liveSubtitles"
    private const val SUBTITLE_LANGUAGE = "liveSubtitleLanguage"
    private const val NEVER_CHOSEN = 0
    private const val ON = 1
    private const val OFF = 2

    private lateinit var prefs: android.content.SharedPreferences
    private val main = Handler(Looper.getMainLooper())
    /** The channel being watched; caption text found by an earlier one's stream is ignored. */
    @Volatile private var channel = Any()
    private var captionsSeen = false

    fun init(context: Context) {
        prefs = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)
    }

    /** Another channel: forget the last one's tracks and go by what's remembered. Call before opening it. */
    fun newChannel(player: ExoPlayer) {
        channel = Any()
        captionsSeen = false
        clear()
        val audioLanguage = prefs.getString(AUDIO_LANGUAGE, null)?.ifEmpty { null }
        val subtitles = prefs.getInt(SUBTITLES, NEVER_CHOSEN)
        val subtitleLanguage = prefs.getString(SUBTITLE_LANGUAGE, null)?.ifEmpty { null }
        val wanted = player.trackSelectionParameters.buildUpon()
            .clearOverrides()
            .setPreferredAudioLanguage(audioLanguage)
            .setPreferredTextLanguage(if (subtitles == ON) subtitleLanguage else null)
            // Captions inside the picture usually don't say their language.
            .setSelectUndeterminedTextLanguage(subtitles == ON)
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, subtitles == OFF)
            .build()
        if (wanted != player.trackSelectionParameters) player.trackSelectionParameters = wanted
    }

    /** Nothing playing. */
    fun clear() {
        if (audio.isNotEmpty()) audio = emptyList()
        if (text.isNotEmpty()) text = emptyList()
    }

    /** What the stream offers now (called when its tracks change, and when captions turn up). */
    fun refresh(player: ExoPlayer) {
        val sounds = ArrayList<Choice>()
        val subtitles = ArrayList<Choice>()
        var subtitleOn = false
        val used = HashSet<String>()
        fun unique(label: String): String {
            var name = label
            var n = 2
            while (!used.add(name)) name = "$label ${n++}"
            return name
        }
        val hls = player.currentMediaItem?.localConfiguration?.uri?.let { isHls(it) } == true
        for (group in player.currentTracks.groups) for (i in 0 until group.length) {
            if (!group.isTrackSupported(i)) continue
            val f = group.getTrackFormat(i)
            val override = TrackSelectionOverride(group.mediaTrackGroup, i)
            when (group.type) {
                C.TRACK_TYPE_AUDIO -> sounds.add(Choice(unique(audioLabel(f, sounds.size + 1)), group.isTrackSelected(i)) {
                    knownLanguage(f)?.let { prefs.edit().putString(AUDIO_LANGUAGE, it).apply() }
                    player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                        .setOverrideForType(override).build()
                })
                C.TRACK_TYPE_TEXT -> {
                    // HLS captions can't be watched for text, so there only the ones the channel announces count.
                    if (isCaptions(f) && !(if (hls) knownLanguage(f) != null || f.label != null else captionsSeen)) continue
                    val on = group.isTrackSelected(i)
                    subtitleOn = subtitleOn || on
                    subtitles.add(Choice(unique(textLabel(f, subtitles.size + 1)), on) {
                        prefs.edit().putInt(SUBTITLES, ON).putString(SUBTITLE_LANGUAGE, knownLanguage(f) ?: "").apply()
                        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                            .setOverrideForType(override).build()
                    })
                }
            }
        }
        audio = if (sounds.size > 1) sounds else emptyList()
        text = if (subtitles.isEmpty()) emptyList() else listOf(Choice("Off", !subtitleOn) {
            prefs.edit().putInt(SUBTITLES, OFF).apply()
            player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                .clearOverridesOfType(C.TRACK_TYPE_TEXT).setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
        }) + subtitles
        Dbg.log("tracks audio=[${audio.joinToString { it.label + if (it.selected) "*" else "" }}]" +
            " text=[${text.joinToString { it.label + if (it.selected) "*" else "" }}]")
    }

    private fun isHls(uri: Uri) = uri.path?.endsWith(".m3u8") == true

    private fun isCaptions(f: Format) = f.sampleMimeType in CAPTIONS || f.codecs in CAPTIONS

    private val CAPTIONS = setOf(MimeTypes.APPLICATION_CEA608, MimeTypes.APPLICATION_CEA708, MimeTypes.APPLICATION_MP4CEA608)

    private fun knownLanguage(f: Format): String? = f.language?.takeIf { it.isNotEmpty() && it != "und" }

    private fun languageName(f: Format): String? = knownLanguage(f)?.let { code ->
        java.util.Locale.forLanguageTag(code).displayLanguage.ifEmpty { code }.replaceFirstChar { it.uppercase() }
    }

    private fun audioLabel(f: Format, number: Int): String {
        val language = languageName(f)
        val described = f.roleFlags and (C.ROLE_FLAG_DESCRIBES_VIDEO or C.ROLE_FLAG_ENHANCED_DIALOG_INTELLIGIBILITY) != 0
        return listOfNotNull(language ?: f.label ?: "Track $number", f.label?.takeIf { language != null && it != language },
            if (described) "Audio description" else null, Playback.soundLabel(f).ifEmpty { null }).distinct().joinToString(" · ")
    }

    private fun textLabel(f: Format, number: Int): String {
        val language = languageName(f)
        return when {
            isCaptions(f) -> if (language != null) "$language captions" else "Closed captions"
            else -> listOfNotNull(language ?: f.label ?: "Subtitles $number", f.label?.takeIf { language != null && it != language },
                if (f.roleFlags and C.ROLE_FLAG_DESCRIBES_MUSIC_AND_SOUND != 0) "Hard of hearing" else null).joinToString(" · ")
        }
    }

    /**
     * The TS reader for the main player, with an ear out for caption text. Every channel is read as if it might carry
     * captions ([UNDECLARED]); nothing is drawn unless they're turned on.
     */
    fun watching(inner: ExtractorsFactory, player: () -> ExoPlayer): ExtractorsFactory {
        val mine = channel
        val found = {
            main.post {
                if (mine === channel && !captionsSeen) { captionsSeen = true; refresh(player()) }
            }
            Unit
        }
        return object : ExtractorsFactory {
            override fun createExtractors() = wrap(inner.createExtractors())
            override fun createExtractors(uri: Uri, responseHeaders: Map<String, List<String>>) =
                wrap(inner.createExtractors(uri, responseHeaders))
            private fun wrap(all: Array<Extractor>): Array<Extractor> =
                Array(all.size) { i -> all[i].let { if (it.underlyingImplementation is TsExtractor) WatchedExtractor(it, found) else it } }
        }
    }

    /** The caption track assumed on channels that don't announce one. */
    val UNDECLARED: List<Format> = listOf(Format.Builder().setSampleMimeType(MimeTypes.APPLICATION_CEA608).setAccessibilityChannel(1).build())
}

@OptIn(UnstableApi::class)
private class WatchedExtractor(private val inner: Extractor, private val onCaptions: () -> Unit) : Extractor {
    override fun sniff(input: ExtractorInput) = inner.sniff(input).also { Dbg.log("ts sniff $it") }
    override fun getSniffFailureDetails() = inner.sniffFailureDetails
    override fun read(input: ExtractorInput, seekPosition: PositionHolder) = inner.read(input, seekPosition)
    override fun seek(position: Long, timeUs: Long) = inner.seek(position, timeUs)
    override fun release() = inner.release()
    override fun getUnderlyingImplementation(): Extractor = inner.underlyingImplementation
    override fun init(output: ExtractorOutput) = inner.init(object : ExtractorOutput {
        override fun track(id: Int, type: Int): TrackOutput {
            val track = output.track(id, type)
            Dbg.log("ts track $id type $type")
            return if (type == C.TRACK_TYPE_TEXT) WatchedTrack(track, CaptionWatch(onCaptions)) else if (BuildConfig.DEBUG) object : TrackOutput by track {
                private var n = 0
                override fun format(format: Format) { Dbg.log("ts format $id ${format.sampleMimeType}"); track.format(format) }
                override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
                    if (n++ % 25 == 0) Dbg.log("ts sample $id #$n at ${timeUs / 1000} size $size flags $flags")
                    track.sampleMetadata(timeUs, flags, size, offset, cryptoData)
                }
            } else track
        }
        override fun endTracks() { Dbg.log("ts all tracks known"); output.endTracks() }
        override fun seekMap(seekMap: SeekMap) = output.seekMap(seekMap)
    })
}

/** Passes a subtitle track straight through, showing its caption bytes to [CaptionWatch]. */
@OptIn(UnstableApi::class)
private class WatchedTrack(private val inner: TrackOutput, private val watch: CaptionWatch) : TrackOutput {
    private var captions = false
    override fun format(format: Format) {
        captions = format.sampleMimeType == MimeTypes.APPLICATION_CEA608 || format.sampleMimeType == MimeTypes.APPLICATION_CEA708
        inner.format(format)
    }
    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int) =
        inner.sampleData(input, length, allowEndOfInput, sampleDataPart)
    override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
        if (captions) watch.saw(data.data, data.position, length)
        inner.sampleData(data, length, sampleDataPart)
    }
    override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) =
        inner.sampleMetadata(timeUs, flags, size, offset, cryptoData)
}

/**
 * Notices real caption text. Caption data comes as groups of three bytes (a kind, then two characters with a parity
 * bit); channels without captions send none, or only blanks. A few stray groups don't count.
 */
class CaptionWatch(private val onFound: () -> Unit) {
    private var letters = 0
    private var found = false

    fun saw(bytes: ByteArray, start: Int, length: Int) {
        if (found) return
        var i = start
        while (i + 2 < start + length) {
            val kind = bytes[i].toInt()
            // Valid, and the first field of the analogue captions (the ones the player draws).
            if (kind and 0x07 == 0x04 && (bytes[i + 1].toInt() and 0x7F) >= 0x20) letters++
            i += 3
        }
        if (letters >= ENOUGH) { found = true; onFound() }
    }

    private companion object { const val ENOUGH = 12 }
}

/** The picker's lines: a heading, or a choice. */
class TrackLine(val heading: String?, val choice: LiveTracks.Choice?)

fun trackLines(): List<TrackLine> = buildList {
    if (LiveTracks.audio.isNotEmpty()) {
        add(TrackLine("AUDIO", null))
        LiveTracks.audio.forEach { add(TrackLine(null, it)) }
    }
    if (LiveTracks.text.isNotEmpty()) {
        add(TrackLine("SUBTITLES", null))
        LiveTracks.text.forEach { add(TrackLine(null, it)) }
    }
}

/** The audio and subtitles picker over full screen. TVs: [picked] is the line the remote is on. Phones: tap a line. */
@Composable
fun TrackPicker(lines: List<TrackLine>, picked: Int?, modifier: Modifier = Modifier, onTap: ((LiveTracks.Choice) -> Unit)? = null) {
    val list = rememberLazyListState()
    LaunchedEffect(picked) { picked?.let { list.animateScrollToItem(maxOf(0, it - 3)) } }
    LazyColumn(modifier.width(280.dp).clip(RoundedCornerShape(14.dp)).background(Theme.card.copy(alpha = 0.96f)).heightIn(max = 380.dp)
        .padding(10.dp), state = list, userScrollEnabled = onTap != null, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        itemsIndexed(lines) { i, line ->
            val choice = line.choice
            if (choice == null) Label(line.heading ?: "", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted,
                modifier = Modifier.padding(start = 10.dp, top = if (i == 0) 4.dp else 10.dp, bottom = 4.dp))
            else {
                val on = i == picked
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
                    .background(if (on) Color.White.copy(alpha = 0.12f) else Color.Transparent)
                    .border(2.dp, if (on) Theme.accent else Color.Transparent, RoundedCornerShape(10.dp))
                    .then(if (onTap != null) Modifier.clickable { onTap(choice) } else Modifier)
                    .padding(horizontal = 10.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Label(choice.label, size = 15.sp, color = Theme.text, modifier = Modifier.weight(1f))
                    if (choice.selected) Icon(Icons.Filled.Check, "Selected", tint = Theme.accent, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}
