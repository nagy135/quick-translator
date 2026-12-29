package io.github.nagy135.quicktranslator

import android.content.Context
import android.database.sqlite.SQLiteException
import androidx.room.*
import java.util.UUID
import java.util.concurrent.Executors
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

@Entity(tableName = "history")
data class HistoryEntry(
    val text: String,
    val mode: Mode,
    val prettify: Boolean,
    val result: String? = null,
    val created: Long = System.currentTimeMillis(),
    @PrimaryKey val id: String = UUID.randomUUID().toString()
) {
    fun matches(query: String) = text.contains(query, ignoreCase = true) ||
        result?.contains(query, ignoreCase = true) == true
}

@Dao
interface HistoryDao {
    @Query("SELECT * FROM history ORDER BY created DESC, rowid DESC")
    fun observe(): Flow<List<HistoryEntry>>

    @Insert fun insert(entry: HistoryEntry)

    @Query("UPDATE history SET result = :answer WHERE id = :id")
    fun complete(id: String, answer: String)

    @Delete fun delete(entry: HistoryEntry)

    @Query("DELETE FROM history")
    fun clear()
}

@Database(entities = [HistoryEntry::class], version = 1, exportSchema = false)
abstract class HistoryDatabase : RoomDatabase() {
    abstract fun history(): HistoryDao
}

// A dismissal can destroy the activity immediately. Serialize writes independently
// of its lifecycle, including updates and deletions of in-flight submissions.
class HistoryStore private constructor(private val dao: HistoryDao) {
    private val writer = Executors.newSingleThreadExecutor()
    val entries = dao.observe()
    val writeFailed = MutableStateFlow(false)

    fun write(operation: HistoryDao.() -> Unit) {
        writer.execute {
            try {
                dao.operation()
                writeFailed.value = false
            } catch (_: SQLiteException) {
                writeFailed.value = true
            }
        }
    }

    companion object {
        private var instance: HistoryStore? = null
        @Synchronized fun get(context: Context): HistoryStore {
            return instance ?: HistoryStore(Room.databaseBuilder(
                context.applicationContext, HistoryDatabase::class.java, "history.db"
            ).build().history()).also { instance = it }
        }
    }
}
