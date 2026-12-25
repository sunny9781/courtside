package ca.sunny9781.courtside

/**
 * Settings › Tips: the shortcuts and gestures that aren't obvious, written for each device's own buttons.
 * Keep these in step with the code when a shortcut changes (the Apple apps have theirs in Shared/Tips.swift).
 */
object Tips {
    data class Tip(val how: String, val what: String)
    data class Group(val title: String, val tips: List<Tip>)

    private fun tip(how: String, what: String) = Tip(how, what)

    /** Android TV / Google TV / Fire TV, for the buttons this remote has ([RemoteKeys]). */
    fun tv(keys: RemoteKeys.Keys): List<Group> = listOf(
        Group("Corner mini player", listOf(
            tip("Hold Back", "The corner mini player goes full screen, from any screen. Clicking the video does too."),
            if (keys.playPause) tip("Press Play/Pause", "Stops the corner mini player and frees the connection. In full screen it pauses instead.")
            else tip("Hold select on the video", "Stops the corner mini player and frees the connection."),
            tip("Pick a stream", "Picking a channel or stream always opens it full screen. Back out and it carries on in the corner mini player (or the transparent player)."),
        )),
        Group("Full screen", listOf(
            tip("Up / Down", Tr.tr("The previous or next stream for the same game (or the next channel in the list).") +
                if (keys.channel) Tr.tr(" Channel up/down too.") else ""),
            tip("Left or Right", "Flips back to the stream you watched just before. Press again to flip back."),
            tip(if (keys.playPause) "Play/Pause" else "Centre button, then the pause icon", "Pauses live TV, and carries on from there for up to 5 minutes. While paused or behind live, Left and Right move 10 seconds and the centre button plays. To catch up, press Right to the end, or the centre button and the Back to live icon. Settings › Playback says how it uses this device's storage."),
            tip("Centre button", "Shows your recent streams. Left and right pick one, the centre button plays it. Left of them: audio language and subtitles (when the channel has a choice), pause, Reconnect (for a stuck stream) and a bin that clears the list."),
            tip("Centre button during a Clutch Alert", "While the Clutch Alert banner shows (another game close near the end, in a league you chose in Settings › Sports), the centre button switches to that game, and Back opens that game's screen (its streams) instead."),
            tip("Hold the centre button on a recent stream", "Watches it alongside the one playing (multiview). Streams you had in multiview are in the recent list too."),
            tip("Back", "Hides the recent streams first, then opens the transparent full-screen player so you can browse over the live video."),
            tip("Hold Back", "Shrinks straight to the corner mini player instead (or opens the transparent player if the corner mini player is your default in Settings › Playback)."),
        )),
        Group("Sports", listOf(
            tip("Hold select on a sport", "Favourite it (it moves to the top) or Hide it (switched off: no scores, nothing matched)."),
            tip("Select a league heading", "Folds that league's score cards away (and shows them again); it's remembered. Hold select on it to Minimise or Hide the league. Settings › Sports brings a hidden league back."),
            tip("Hold select on a score card", "While something plays: Watch alongside, the two games side by side (needs a second free connection)."),
        )),
        Group("Game screen", listOf(
            tip("Hold select on a stream", "Watch alongside the one that's playing (multiview)."),
        )),
        Group("Live TV", listOf(
            tip("Right on a channel", "Moves the guide on half an hour. Hold it to keep going; Left moves it back."),
            tip("Back while scrubbed", "Jumps the guide straight back to now, on the same channel."),
            tip("Up on the first channel", "Jumps to the last one (and Down on the last goes back to the first)."),
            tip("Hold select on a channel", "Watch alongside, add to Favourites (listed first) or Hide."),
            tip("Hold select on a category", "Add to Favourites or Hide."),
            tip("Enter on the filter keyboard", "Jumps to the first result."),
            tip("Back on the categories", "While something is typed in the filter, clears it first (or press the X beside it)."),
        )),
        Group("Multiview", listOf(
            tip("Select on a tile", "Gives it the sound (and makes it big, if Settings › Playback › Multiview says so)."),
            tip("Hold select on a tile", "Another stream of its game, replace it with any live game or channel, add another tile, or remove it."),
            tip("Add stream (bottom of the screen)", "Browse recently watched streams, live games and channels; your pick joins as a new tile (up to 4)."),
            tip("Back", "Leaves multiview; the game with the sound keeps playing."),
        )),
        Group("Movies & Shows", listOf(
            tip("Hold select on a category", "Add to Favourites (they stay at the top; New releases starts as one) or Hide. On a folder: hide all of it."),
            tip("Left / Right while a film plays", Tr.tr("Back or forward 10 seconds; hold for 30. ") +
                Tr.tr(if (keys.playPause) "Select or Play/Pause pauses." else "Select pauses.")),
            tip("Up or Down while a film plays", "Shows the controls: picture and sound (resolution, HDR, 5.1…), audio language, subtitles and the next episode."),
            tip("Back while a film plays", "Hides the controls first, then closes the film. It carries on from there next time (Continue watching)."),
        )),
        Group("Getting around", listOf(
            tip("Back", "Steps out one level at a time: the page, its menu on the left, the side menu, Sports, then out of the app."),
            tip("Settings › Account", "Each saved account has its own panel: Switch to this account turns it on (the other goes off); Remove deletes one that's off."),
        )),
    )

    /** Android phones and tablets (tablets don't go full screen by turning sideways). */
    fun phone(tablet: Boolean): List<Group> = listOf(
        Group("Player at the top", listOfNotNull(
            tip("Tap a stream again", "A stream or channel you tap always opens full screen. Go back and it carries on in the player at the top."),
            tip("Double-tap the video", "Full screen."),
            if (tablet) null else tip("Turn the phone sideways", "On a game whose stream is playing: full screen. Turn it back upright to leave."),
            tip("Tap the video", "Shows the quality and the buttons."),
            tip("Leave the app", "The stream keeps playing in a small floating window (picture in picture). Closing the window or locking the phone stops it."),
        )),
        Group("Full screen", listOf(
            tip("Tap", "Shows the controls, the previous / next stream buttons, audio language and subtitles (when the channel has a choice), Reconnect and your recent streams (tap one to go back to it)."),
            tip("Pause", "Tap the video, then the pause button in the middle: the channel carries on from there for up to 5 minutes. Beside it: back and forward 10 seconds, and Go to live. Settings › Playback says how it uses this device's storage."),
            tip("Swipe up or down", "Back to the player at the top."),
        )),
        Group("Sports", listOf(
            tip("Pull down", "Downloads the channels and guide again. Tapping \"Updated\" at the top does too."),
            tip("Press and hold a league chip", "Hide that league from Sports. Settings › Sports brings it back."),
        )),
        Group("Live TV", listOfNotNull(
            if (tablet) null else tip("Turn the phone sideways", "In a category: the timeline guide."),
            tip("Drag the timeline sideways", "Scrubs through the schedule; Now brings it back."),
        )),
        Group("Movies & Shows", listOf(
            tip("Press and hold a category", "Add to Favourites (they stay at the top; New releases starts as one) or Hide. On a folder: hide all of it."),
            tip("Tap a film while it plays", "Shows the controls: drag the bar to move through it, audio language and subtitles on the right."),
            tip("Continue watching", "Films and episodes carry on from where you stopped, from the top of the Movies or TV Shows tab."),
        )),
        Group("Chromecast", listOf(
            tip("Volume buttons", "While casting, they change the TV's volume."),
        )),
        Group("Settings", listOf(
            tip("Settings › Account", "Each saved account has its own panel: Switch to this account turns it on (the other goes off); Remove deletes one that's off."),
        )),
    )
}
