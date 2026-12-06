package com.maxrave.simpmusic

import androidx.datastore.preferences.core.*
import com.maxrave.common.DB_NAME
import com.maxrave.common.SETTINGS_FILENAME
import kotlinx.coroutines.runBlocking
import okio.Buffer
import java.nio.file.Files
import java.util.zip.ZipFile
import kotlin.test.*

class DesktopBackupTest {
    private suspend fun fixture(): java.io.File {
        val root=Files.createTempDirectory("rishify-backup-test").toFile()
        root.resolve("db").mkdirs()
        root.resolve("db/$DB_NAME").writeBytes("SQLite format 3\u0000snapshot".toByteArray())
        val buffer=Buffer()
        PreferencesSerializer.writeTo(preferencesOf(stringPreferencesKey("sentinel") to "preserved"), buffer)
        root.resolve("$SETTINGS_FILENAME.preferences_pb").writeBytes(buffer.readByteArray())
        root.resolve("radio-recent-v2.json").writeText("[]")
        return root
    }
    @Test fun backupUsesRishifyPreferencesAndIncludesRadioHistory() = runBlocking<Unit> {
        val root=fixture()
        val archive=root.resolve("backup.zip")
        DesktopBackup.writeArchive(archive,root.resolve("db/$DB_NAME"),root)
        ZipFile(archive).use { zip ->
            assertNotNull(zip.getEntry("$SETTINGS_FILENAME.preferences_pb"))
            assertNotNull(zip.getEntry(DB_NAME))
            assertNotNull(zip.getEntry("radio-recent-v2.json"))
        }
    }
    @Test fun stagedRestoreDoesNotTouchLiveDataAndPreservesRollback() = runBlocking {
        val root=fixture()
        val archive=root.resolve("backup.zip")
        DesktopBackup.writeArchive(archive,root.resolve("db/$DB_NAME"),root)
        root.resolve("db/$DB_NAME").writeText("old live database sentinel")
        root.resolve("db/$DB_NAME-wal").writeText("old wal sentinel")
        DesktopBackup.stageRestore(archive,root)
        assertEquals("old live database sentinel",root.resolve("db/$DB_NAME").readText())
        val id=root.resolve("restore-pending-v2.txt").readText()
        DesktopBackup.applyPendingRestore(root)
        assertTrue(root.resolve("db/$DB_NAME").readText().startsWith("SQLite format 3"))
        assertEquals("old live database sentinel",root.resolve("restores/rollback-$id/$DB_NAME").readText())
        assertEquals("old wal sentinel",root.resolve("restores/rollback-$id/$DB_NAME-wal").readText())
        assertFalse(root.resolve("restore-pending-v2.txt").exists())
        assertTrue(root.resolve("restores/$id/applied.txt").exists())
    }
    @Test fun existingBackupCannotBeTruncated() = runBlocking {
        val root=fixture()
        val archive=root.resolve("existing.zip").apply { writeText("keep this") }
        assertFailsWith<IllegalArgumentException> { DesktopBackup.writeArchive(archive,root.resolve("db/$DB_NAME"),root) }
        assertEquals("keep this",archive.readText())
    }
    @Test fun invalidArchiveNeverReplacesLiveFiles() = runBlocking {
        val root=fixture()
        val invalid=root.resolve("bad.zip").apply { writeText("invalid") }
        val before=root.resolve("db/$DB_NAME").readBytes()
        assertFails { DesktopBackup.stageRestore(invalid,root) }
        assertContentEquals(before,root.resolve("db/$DB_NAME").readBytes())
        assertFalse(root.resolve("restore-pending-v2.txt").exists())
    }
}
