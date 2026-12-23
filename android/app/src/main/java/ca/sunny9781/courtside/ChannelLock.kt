package ca.sunny9781.courtside

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * 3.157 (Sunny 2026-12-22): the parental PIN locks channels. Settings › Hide & Lock › Parental PIN switches it on (Premium in
 * TipoffTV); holding a channel or a category (Live TV, Movies, TV Shows) then offers "Lock with PIN" / "Unlock". A locked
 * one stays listed and asks for the PIN to open, until the app is left; up/down passes over it and multiview won't take it.
 *
 * Keys: "ch:12" a channel, "cat:5" a live category, "MOVIE:7" / "SERIES:7" a film or show category (`VodCategory.key`).
 * What you chose for a channel wins over its category; with no choice made, 18+ names start out locked (`Adult`).
 * Same rules on the Apple apps: Shared/ChannelLock.swift.
 */
class ChannelLock(private val settings: Settings) {
    val on: Boolean get() = settings.pinLock

    /** The PIN was entered since the app came to the front. */
    private var opened = false
    /** What to do once the PIN is right (`PinQuestion` shows while this is set). */
    var asking by mutableStateOf<(() -> Unit)?>(null)
        private set

    // The saved text is read again only when it changed: up/down asks about whole line-ups.
    private var lockedText: String? = null
    private var lockedMap: Map<String, String> = emptyMap()
    /** Locked by hand: key → name. */
    val chosen: Map<String, String> get() {
        val text = settings.pinLocked
        if (text != lockedText) {
            lockedText = text
            lockedMap = text.split("\n").filter { it.isNotEmpty() }.associate { it.substringBefore('\t') to it.substringAfter('\t') }
        }
        return lockedMap
    }
    private var unlockedText: String? = null
    private var unlockedSet: Set<String> = emptySet()
    private val unlocked: Set<String> get() {
        val text = settings.pinUnlocked
        if (text != unlockedText) { unlockedText = text; unlockedSet = text.split("\n").filter { it.isNotEmpty() }.toSet() }
        return unlockedSet
    }

    private fun choice(key: String): Boolean? = when (key) { in chosen -> true; in unlocked -> false; else -> null }

    fun locked(ch: Channel): Boolean = on && (choice(key(ch)) ?: choice("cat:${ch.categoryId}") ?: Adult.matches(ch))
    fun locked(cat: ChannelCategory): Boolean = on && (choice(key(cat)) ?: Adult.matches(cat.name))
    fun locked(cat: VodCategory): Boolean = on && (choice(cat.key) ?: Adult.matches(cat.name))
    /** `category`: its category, when the list has loaded. */
    fun locked(item: VodItem, category: VodCategory?): Boolean = on &&
        (choice("${item.kind.name}:${item.categoryId}") ?: (Adult.matches(item.name) || category != null && Adult.matches(category.name)))

    /** Locked, and the PIN hasn't been entered yet. */
    fun blocks(ch: Channel): Boolean = !opened && locked(ch)

    fun key(ch: Channel) = "ch:${ch.id}"
    fun key(cat: ChannelCategory) = "cat:${cat.id}"

    /** `also`: keys whose own choice is forgotten (a locked category takes its unlocked channels with it). */
    fun lock(items: Map<String, String>, also: Set<String> = emptySet()) {
        val names = items.mapValues { it.value.replace('\n', ' ').replace('\t', ' ') }
        settings.pinLocked = (chosen + names).entries.joinToString("\n") { "${it.key}\t${it.value}" }
        settings.pinUnlocked = (unlocked - items.keys - also).joinToString("\n")
        opened = false   // locked from this moment, even when the PIN was entered just before
    }
    fun unlock(keys: Set<String>) {
        settings.pinLocked = (chosen - keys).entries.joinToString("\n") { "${it.key}\t${it.value}" }
        settings.pinUnlocked = (unlocked + keys).joinToString("\n")
    }

    /** Runs `then` now, or once the PIN is right. */
    fun withPin(then: () -> Unit) { if (opened || !on) then() else asking = then }
    /** Before opening something: true = the PIN is being asked for, and `then` opens it once it's right. */
    fun asks(locked: Boolean, then: () -> Unit): Boolean {
        if (!locked || opened) return false
        asking = then
        return true
    }
    fun right() {
        val then = asking
        opened = true
        asking = null
        then?.invoke()
    }
    fun cancel() { asking = null }
    /** The app was left, or the PIN was just switched on: ask again next time. */
    fun close() { opened = false }
}
