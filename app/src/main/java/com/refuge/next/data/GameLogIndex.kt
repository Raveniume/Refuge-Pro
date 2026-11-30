package com.refuge.next.data

import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.io.InputStream
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

data class GameLogEvent(val time: String, val type: String, val level: String, val text: String)
data class GameLogPage(val events: List<GameLogEvent>, val total: Int)

private val timestamp = Regex("""<(\d{4}-\d\d-\d\dT[^>]+Z)>""")
private val severity = Regex("""\[(Notice|Warning|Error|Info|Debug)]""")
private val eventName = Regex("""<([^>]+)>""")

internal fun parseGameLogEvent(line: String): GameLogEvent? {
    val instant = timestamp.find(line) ?: return null
    val type = eventName.find(line, instant.range.last + 1)?.groupValues?.get(1) ?: return null
    return GameLogEvent(instant.groupValues[1], type, severity.find(line)?.groupValues?.get(1).orEmpty(), line)
}

/** A disposable, local index keeps large desktop logs and search off the UI heap. */
class GameLogIndex private constructor(private val db: SQLiteDatabase, private val file: File) : AutoCloseable {
    fun types(): List<String> = db.rawQuery("SELECT DISTINCT type FROM events ORDER BY type", null).use { cursor ->
        buildList { while (cursor.moveToNext()) add(cursor.getString(0)) }
    }

    @Synchronized fun page(query: String, type: String?, level: String?, since: String?, offset: Int, size: Int = 40): GameLogPage {
        val clauses = mutableListOf<String>()
        val args = mutableListOf<String>()
        if (query.isNotBlank()) { clauses += "instr(lower(raw), lower(?)) > 0"; args += query }
        if (type != null) { clauses += "type = ?"; args += type }
        if (level != null) { clauses += "level = ?"; args += level }
        if (since != null) { clauses += "stamp >= ?"; args += since }
        val where = if (clauses.isEmpty()) "" else " WHERE " + clauses.joinToString(" AND ")
        val count = db.rawQuery("SELECT COUNT(*) FROM events$where", args.toTypedArray()).use { it.moveToFirst(); it.getInt(0) }
        val rows = db.rawQuery("SELECT stamp,type,level,raw FROM events$where ORDER BY stamp DESC,rowid DESC LIMIT ? OFFSET ?",
            (args + size.toString() + offset.toString()).toTypedArray()).use { cursor ->
            buildList { while (cursor.moveToNext()) add(GameLogEvent(cursor.getString(0), cursor.getString(1), cursor.getString(2), cursor.getString(3))) }
        }
        return GameLogPage(rows, count)
    }

    @Synchronized override fun close() {
        db.close()
        SQLiteDatabase.deleteDatabase(file)
    }

    companion object {
        suspend fun read(cache: File, input: InputStream): GameLogIndex {
            val file = File.createTempFile("refuge-log-", ".db", cache)
            val db = SQLiteDatabase.openOrCreateDatabase(file, null)
            val index = GameLogIndex(db, file)
            try {
                db.execSQL("CREATE TABLE events(stamp TEXT NOT NULL,type TEXT NOT NULL,level TEXT NOT NULL,raw TEXT NOT NULL)")
                db.beginTransaction()
                try {
                    val job = currentCoroutineContext()
                    db.compileStatement("INSERT INTO events VALUES(?,?,?,?)").use { insert ->
                        input.bufferedReader().forEachLine { line ->
                            job.ensureActive()
                            parseGameLogEvent(line)?.let { event ->
                                insert.bindString(1, event.time); insert.bindString(2, event.type)
                                insert.bindString(3, event.level); insert.bindString(4, event.text)
                                insert.executeInsert()
                            }
                        }
                    }
                    db.execSQL("CREATE INDEX event_time ON events(stamp DESC)")
                    db.setTransactionSuccessful()
                } finally { db.endTransaction() }
                return index
            } catch (failure: Throwable) {
                index.close()
                throw failure
            }
        }
    }
}
