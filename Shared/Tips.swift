import Foundation

/// Settings › Tips: the shortcuts and gestures that aren't obvious, written for each app's own buttons.
/// Keep these in step with the code when a shortcut changes (Android has the same lists in Tips.kt).
enum Tips {
    struct Tip: Hashable {
        /// What to do: "Hold Play/Pause".
        let how: String
        /// What it does.
        let what: String
    }

    struct Group: Identifiable, Hashable {
        let title: String
        let tips: [Tip]
        var id: String { title }
    }

    static var forThisApp: [Group] {
        switch Changelog.App.current {
        case .tv: return tv
        case .mac: return mac
        case .ios: return ios
        case .android: return []
        }
    }

    private static func tip(_ how: String, _ what: String) -> Tip { Tip(how: how, what: what) }

    static let tv: [Group] = [
        Group(title: "Player in the corner", tips: [
            tip("Hold Play/Pause", "The player in the corner goes full screen, from any screen."),
            tip("Press Play/Pause", "Stops the player in the corner and frees the connection. In full screen it pauses instead."),
            tip("Pick a stream while one plays", "With the corner player already open, a stream or channel you pick opens straight in full screen."),
        ]),
        Group(title: "Full screen", tips: [
            tip("Up / Down", "The previous or next stream for the same game (or the next channel in the list)."),
            tip("Click left or right", "Flips back to the stream you watched just before. Click again to flip back. A swipe only shows the info bar."),
            tip("Centre button", "Shows your recent streams. Left and right pick one, the centre button plays it. Left of them: Reconnect (for a stuck stream) and a bin that clears the list."),
            tip("Back", "Hides the recent streams first, then goes back to the corner player without reconnecting."),
        ]),
        Group(title: "Home", tips: [
            tip("Hold select on a sport", "Favourite it (it moves to the top) or Hide it (switched off: no scores, nothing matched)."),
            tip("Hold select on a league", "Hide that league from Home. Settings › Hidden brings it back."),
            tip("Hold select on a score card", "While something plays: Watch alongside, the two games side by side (needs a second free connection)."),
            tip("Right on a sport", "Moves into its leagues. Back from a league goes to its sport."),
        ]),
        Group(title: "Game screen", tips: [
            tip("Hold select on a stream", "Watch alongside the one that's playing (multiview)."),
            tip("Left on the categories", "Back to the games, the same as Back."),
        ]),
        Group(title: "EPG", tips: [
            tip("Right on a channel", "Moves the guide on half an hour. Hold it to keep going; Left moves it back."),
            tip("Back while scrubbed", "Jumps the guide straight back to now, on the same channel."),
            tip("Up on the first channel", "Jumps to the last one (and Down on the last goes back to the first)."),
            tip("Hold select on a channel", "Watch alongside, add to Favourites (listed first) or Hide."),
            tip("Hold select on a category", "Add to Favourites or Hide."),
            tip("Done on the filter keyboard", "Jumps to the first result."),
            tip("Back on the categories", "While something is typed in the filter, clears it first (or press the X beside it)."),
        ]),
        Group(title: "Multiview", tips: [
            tip("Select on a tile", "Gives it the sound (and makes it big, if Settings › Playback › Multiview says so)."),
            tip("Hold select on a tile", "Another stream of its game, replace it with any live game or channel, add another tile, or remove it."),
            tip("Add stream (under the tiles)", "Browse live games and channels; your pick joins as a new tile (up to 4)."),
            tip("Back", "Leaves multiview; the game with the sound keeps playing."),
        ]),
        Group(title: "Getting around", tips: [
            tip("Back", "Steps out one level at a time: the page, its menu on the left, the Home / EPG / Settings icons, Home, then out of the app."),
            tip("Settings › Account", "Select a saved account to switch to it (the other goes off). Hold select on one that's off to remove it."),
        ]),
    ]

    static let mac: [Group] = [
        Group(title: "Mini player", tips: [
            tip("Click the video", "Full screen."),
            tip("Drag the handle under it", "Makes the player bigger or smaller. Drag past the smallest size to fold it into a slim bar."),
            tip("Pop-out button", "Opens the player in its own window; double-click that window for full screen."),
        ]),
        Group(title: "Full screen", tips: [
            tip("↑ / ↓", "The previous or next stream for the same game."),
            tip("Click the video, or I", "Shows the details and your recent streams. ← / → pick one, Return plays it."),
            tip("Esc, or double-click", "Back to the mini player."),
        ]),
        Group(title: "Home", tips: [
            tip("Drag a sport", "Drop it on another sport in the list to reorder them."),
            tip("Right-click a sport", "Add to Favourites or Hide."),
            tip("Right-click a league chip", "Hide that league from Home. Settings › Hidden brings it back."),
            tip("Right-click a score card", "Watch alongside the stream that's playing (multiview)."),
        ]),
        Group(title: "Game screen", tips: [
            tip("Click a stream", "Plays it in the mini player; double-click for full screen."),
            tip("Right-click a stream", "Watch alongside the one that's playing."),
        ]),
        Group(title: "EPG", tips: [
            tip("Drag the programmes sideways", "Scrubs through the schedule. Two fingers sideways on the trackpad (or Shift + scroll wheel) does it too."),
            tip("← / →", "Moves the guide half an hour at a time. ↑ / ↓ pick a channel, Return plays it."),
            tip("Double-click", "A channel plays it full screen; a game in the guide opens its streams."),
            tip("Right-click a channel or category", "Watch alongside, add to Favourites or Hide."),
            tip("X in the filter box", "Clears what's typed."),
        ]),
        Group(title: "Multiview", tips: [
            tip("Click a tile", "Gives it the sound (and makes it big, if Settings › Playback › Multiview says so). 1 to 4 do the same."),
            tip("Right-click a tile", "Another stream of its game, replace it with any live game or channel, add another tile, or remove it."),
            tip("Add stream (top bar)", "A live game or any channel joins as a new tile (up to 4)."),
            tip("Esc", "Leaves multiview."),
        ]),
        Group(title: "Getting around", tips: [
            tip("⌘[", "Back."),
            tip("Settings › Account", "Switch a saved account on to use it (the other goes off); Remove deletes one that's off."),
        ]),
    ]

    static let ios: [Group] = [
        Group(title: "Player at the top", tips: [
            tip("Tap a stream again", "A stream or channel you tap plays at the top; tap it again for full screen."),
            tip("Turn the phone sideways", "On a game whose stream is playing: full screen."),
            tip("Tap the video", "Shows the quality and the buttons (fold it into a slim bar, full screen, stop)."),
            tip("Swipe up to leave the app", "The stream keeps playing in a small floating window (Picture in Picture)."),
        ]),
        Group(title: "Multiview", tips: [
            tip("Press and hold a stream, a live game or an EPG channel", "While something plays: Watch alongside, two streams one under the other."),
            tip("Tap a tile", "Gives it the sound."),
            tip("Press and hold a tile", "Another stream of that game, replace it with any live game or channel, add another tile, or remove it."),
            tip("Add (top bar)", "A live game or any channel joins as a new tile (up to 4)."),
            tip("Done", "Leaves multiview; the tile with the sound keeps playing at the top."),
        ]),
        Group(title: "Full screen", tips: [
            tip("Tap", "Shows the controls, the arrows for the previous or next stream, Reconnect and your recent streams (tap one to go back to it)."),
            tip("Swipe", "Back to the player at the top."),
        ]),
        Group(title: "Home", tips: [
            tip("Pull down", "Downloads the channels and guide again."),
            tip("Press and hold a league chip", "Hide that league from Home. Settings › Hidden brings it back."),
        ]),
        Group(title: "EPG", tips: [
            tip("Turn the phone sideways", "In a category: the timeline guide. Drag sideways to scrub through the schedule; Now brings it back."),
            tip("Swipe from the left edge", "Goes back."),
        ]),
        Group(title: "Settings", tips: [
            tip("Settings › Account", "Switch a saved account on to use it (the other goes off). Swipe left on one that's off to remove it."),
        ]),
    ]
}
