package com.refuge.next.data

/**
 * Short-lived undo history for one exact Erkul draft. Callers serialize access under draftLock. No
 * configuration is duplicated on disk.
 */
internal class LoadoutHistory(private val depth: Int = 20, private val slots: Int = 12) {
    data class Key(
        val owner: String?,
        val branch: String,
        val version: String,
        val ship: String,
        val slot: Int,
    )

    data class Status(val undo: Boolean, val redo: Boolean)

    private class Chain(var current: String) {
        val previous = ArrayDeque<String>()
        val next = ArrayDeque<String>()
    }

    private val states = LinkedHashMap<Key, Chain>(slots, .75f, true)

    private fun chain(key: Key, current: String): Chain {
        val state = states[key]
        if (state != null && state.current == current) return state
        // An external draft write or a build switch invalidates the cursors.
        val next = Chain(current)
        states[key] = next
        if (states.size > slots) states.remove(states.keys.first())
        return next
    }

    fun view(key: Key, current: String): Status {
        val state = chain(key, current)
        return Status(state.previous.isNotEmpty(), state.next.isNotEmpty())
    }

    fun target(key: Key, current: String, forward: Boolean): String? {
        val state = chain(key, current)
        return (if (forward) state.next else state.previous).lastOrNull()
    }

    /** Commit only after the new configuration resolved and the repository accepted it. */
    fun record(key: Key, before: String, after: String, operation: String) {
        if (before == after) return
        val state = chain(key, before)
        when (operation) {
            "undo" -> {
                check(state.previous.lastOrNull() == after)
                state.previous.removeLast()
                state.next.addLast(before)
            }
            "redo" -> {
                check(state.next.lastOrNull() == after)
                state.next.removeLast()
                state.previous.addLast(before)
            }
            else -> {
                state.previous.addLast(before)
                if (state.previous.size > depth) state.previous.removeFirst()
                state.next.clear()
            }
        }
        state.current = after
    }
}
