package com.maxrave.simpmusic

import androidx.datastore.preferences.core.*
import androidx.room.Room
import androidx.room.useReaderConnection
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import com.maxrave.common.DB_NAME
import com.maxrave.common.SETTINGS_FILENAME
import com.maxrave.data.db.Converters
import com.maxrave.data.db.MusicDatabase
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import okio.Buffer
import java.io.File
import java.nio.file.Files
import kotlin.test.*

/** Uses exported historical schemas and real SQLite/Room, never an installed profile. */
class DesktopLibraryUpgradeTest {
    private fun fixture(version: Int): File {
        val root = Files.createTempDirectory("rishify-library-upgrade-").toFile()
        val repository = generateSequence(File(System.getProperty("user.dir"))) { it.parentFile }
            .first { File(it, "core/data/schemas/com.maxrave.data.db.MusicDatabase/$version.json").isFile }
        val schema = Json.parseToJsonElement(File(repository,
            "core/data/schemas/com.maxrave.data.db.MusicDatabase/$version.json").readText())
            .jsonObject.getValue("database").jsonObject
        val database = File(root, "db/$DB_NAME").apply { parentFile.mkdirs() }
        BundledSQLiteDriver().open(database.absolutePath).use { connection ->
            fun execute(sql: String) = connection.prepare(sql).use { it.step(); Unit }
            for (entity in schema.getValue("entities").jsonArray) {
                val table = entity.jsonObject
                val name = table.getValue("tableName").jsonPrimitive.content
                execute(table.getValue("createSql").jsonPrimitive.content.replace("\${TABLE_NAME}", name))
                for (index in table["indices"]?.jsonArray.orEmpty()) {
                    execute(index.jsonObject.getValue("createSql").jsonPrimitive.content.replace("\${TABLE_NAME}", name))
                }
            }
            schema.getValue("setupQueries").jsonArray.forEach { execute(it.jsonPrimitive.content) }
            execute("PRAGMA user_version = $version")
            execute("INSERT INTO song(videoId,duration,durationSeconds,isAvailable,isExplicit,likeStatus,title,videoType,liked,totalPlayTime,downloadState,inLibrary) VALUES('test-song','3:20',200,1,0,'LIKE','Disposable library song','MUSIC_VIDEO_TYPE_ATV',1,123456,3,1700000000000)")
            execute("INSERT INTO local_playlist(id,title,inLibrary,downloadState,tracks) VALUES(7,'Disposable playlist',1700000000000,3,'[\"test-song\"]')")
            execute("INSERT INTO pair_song_local_playlist(id,playlistId,songId,position,inPlaylist) VALUES(1,7,'test-song',0,1700000000000)")
            execute("INSERT INTO search_history(query) VALUES('disposable search')")
            execute("INSERT INTO `queue`(queueId,listTrack) VALUES(1,'[\"test-song\"]')")
            execute("INSERT INTO GoogleAccountEntity(email,name,thumbnailUrl,isUsed) VALUES('test@example.invalid','Disposable account','',1)")
        }
        val buffer = Buffer()
        runBlocking {
            PreferencesSerializer.writeTo(preferencesOf(
                stringPreferencesKey("future_unknown_setting") to "preserved",
                stringPreferencesKey("equalizer_bands") to "1,2,3,4,5,4,3,2,1,0",
            ), buffer)
        }
        File(root, "$SETTINGS_FILENAME.preferences_pb").writeBytes(buffer.readByteArray())
        File(root, "radio-recent-v2.json").writeText("[]")
        return root
    }

    private suspend fun assertLibrary(root: File) {
        val database = Room.databaseBuilder<MusicDatabase>(name = File(root, "db/$DB_NAME").absolutePath)
            .addTypeConverter(Converters()).setDriver(BundledSQLiteDriver())
            .setQueryCoroutineContext(Dispatchers.IO).build()
        try {
            database.useReaderConnection { connection ->
                suspend fun number(sql: String) = connection.usePrepared(sql) { statement ->
                    assertTrue(statement.step()); statement.getLong(0)
                }
                assertEquals(26L, number("PRAGMA user_version"))
                assertEquals(1L, number("SELECT count(*) FROM song WHERE videoId='test-song' AND liked=1 AND totalPlayTime=123456 AND downloadState=3"))
                assertEquals(1L, number("SELECT count(*) FROM local_playlist WHERE id=7 AND title='Disposable playlist' AND tracks='[\"test-song\"]'"))
                assertEquals(1L, number("SELECT count(*) FROM pair_song_local_playlist WHERE playlistId=7 AND songId='test-song' AND position=0"))
                assertEquals(1L, number("SELECT count(*) FROM search_history WHERE query='disposable search'"))
                assertEquals(1L, number("SELECT count(*) FROM `queue` WHERE listTrack='[\"test-song\"]'"))
                assertEquals(0L, number("SELECT authUser FROM GoogleAccountEntity WHERE email='test@example.invalid'"))
            }
        } finally { database.close() }
        val preferences = PreferencesSerializer.readFrom(Buffer().write(File(root, "$SETTINGS_FILENAME.preferences_pb").readBytes()))
        assertEquals("preserved", preferences[stringPreferencesKey("future_unknown_setting")])
        assertEquals("1,2,3,4,5,4,3,2,1,0", preferences[stringPreferencesKey("equalizer_bands")])
    }

    @Test fun windowsBaseline26LibraryAndPreferencesReopenIntact() = runBlocking {
        assertLibrary(fixture(26))
    }

    @Test fun older25LibraryMigratesWithoutLosingSongsPlaylistsOrAccount() = runBlocking {
        assertLibrary(fixture(25))
    }

    @Test fun realLibraryBackupRestoresAndReopensWithOriginalRollbackIntact() = runBlocking {
        val root = fixture(26)
        val database = File(root, "db/$DB_NAME")
        val expectedDatabase = database.readBytes()
        val expectedPreferences = File(root, "$SETTINGS_FILENAME.preferences_pb").readBytes()
        val archive = File(root, "library-backup.zip")
        DesktopBackup.writeArchive(archive, database, root)
        val original = "Disposable pre-restore database".toByteArray()
        database.writeBytes(original)
        File(root, "db/$DB_NAME-wal").writeText("disposable WAL")
        File(root, "db/$DB_NAME-shm").writeText("disposable SHM")
        DesktopBackup.stageRestore(archive, root)
        assertContentEquals(original, database.readBytes())
        val id = File(root, "restore-pending-v2.txt").readText()
        DesktopBackup.applyPendingRestore(root)
        assertContentEquals(expectedDatabase, database.readBytes())
        assertContentEquals(expectedPreferences, File(root, "$SETTINGS_FILENAME.preferences_pb").readBytes())
        assertContentEquals(original, File(root, "restores/rollback-$id/$DB_NAME").readBytes())
        assertEquals("disposable WAL", File(root, "restores/rollback-$id/$DB_NAME-wal").readText())
        assertEquals("disposable SHM", File(root, "restores/rollback-$id/$DB_NAME-shm").readText())
        assertFalse(File(root, "restore-pending-v2.txt").exists())
        assertFalse(File(root, "db/$DB_NAME-wal").exists())
        assertFalse(File(root, "db/$DB_NAME-shm").exists())
        assertLibrary(root)
    }
}
