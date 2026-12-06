package com.maxrave.simpmusic

import com.maxrave.common.DB_NAME
import com.maxrave.common.SETTINGS_FILENAME
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream
import androidx.datastore.preferences.core.PreferencesSerializer
import okio.FileSystem
import okio.Path.Companion.toPath
import okio.buffer

/** Restores are staged, validated, then applied before Koin opens any database or preferences. */
object DesktopBackup {
    private val preferencesName = "$SETTINGS_FILENAME.preferences_pb"
    private const val radioName = "radio-recent-v2.json"
    private val accepted get() = setOf(preferencesName, DB_NAME, radioName)
    private fun root() = File(System.getProperty("user.home"), ".rishify")
    private fun destination(root: File, name: String) = if (name == DB_NAME) File(root, "db/$DB_NAME") else File(root, name)

    fun writeArchive(output: File, database: File, home: File = root()) {
        val preferences = File(home, preferencesName)
        require(preferences.isFile && database.isFile) { "Preferences or database file is missing; no backup was created." }
        // Refuse to truncate an existing backup or application file selected by mistake.
        require(!output.exists()) { "Choose a new backup filename; existing files are preserved." }
        ZipOutputStream(output.outputStream().buffered()).use { zip ->
            for ((name, file) in listOf(preferencesName to preferences, DB_NAME to database, radioName to File(home, radioName))) {
                if (!file.isFile) continue
                zip.putNextEntry(ZipEntry(name))
                file.inputStream().use { it.copyTo(zip) }
                zip.closeEntry()
            }
        }
    }

    suspend fun stageRestore(archive: File, home: File = root()) {
        val id = UUID.randomUUID().toString()
        val stage = File(home, "restores/$id").apply { mkdirs() }
        ZipFile(archive).use { zip ->
            val entries = zip.entries().asSequence().filter { it.name in accepted }.toList()
            require(entries.map { it.name }.toSet().size == entries.size) { "Duplicate backup entries" }
            require(entries.any { it.name == DB_NAME } && entries.any { it.name == preferencesName }) { "Backup must include database and preferences" }
            for (entry in entries) {
                require(!entry.isDirectory && entry.size in 1..2_147_483_648L) { "Invalid backup entry size" }
                val target = File(stage, entry.name)
                zip.getInputStream(entry).use { input -> target.outputStream().use { input.copyTo(it) } }
                if (entry.name == DB_NAME) {
                    val header = target.inputStream().use { it.readNBytes(16) }.toString(Charsets.UTF_8)
                    require(header == "SQLite format 3\u0000") { "Invalid SQLite database" }
                }
                if (entry.name == preferencesName) {
                    FileSystem.SYSTEM.source(target.absolutePath.toPath()).buffer().use { PreferencesSerializer.readFrom(it) }
                }
            }
        }
        val marker = File(home, "restore-pending-v2.txt")
        require(!marker.exists()) { "A restore is already pending. Reopen RishiFy to complete it first." }
        marker.writeText(id)
    }

    fun applyPendingRestore(home: File = root()) {
        val marker = File(home, "restore-pending-v2.txt")
        if (!marker.isFile) return
        val id = marker.readText().trim()
        require(id.matches(Regex("[a-f0-9-]{36}"))) { "Invalid restore identifier" }
        val stage = File(home, "restores/$id")
        require(File(stage, DB_NAME).isFile && File(stage, preferencesName).isFile) { "Incomplete staged restore" }
        val rollback = File(home, "restores/rollback-$id").apply { mkdirs() }
        val originals = accepted.map { destination(home, it) } + listOf(File(home, "db/$DB_NAME-wal"), File(home, "db/$DB_NAME-shm"))
        // Copy every original before replacing anything. WAL/SHM are preserved beside the old DB.
        originals.filter { it.isFile }.forEach { source ->
            val backup = File(rollback, source.name)
            if (!backup.exists()) source.copyTo(backup)
        }
        try {
            for (name in accepted) {
                val source = File(stage, name)
                if (!source.isFile) continue
                val target = destination(home, name)
                target.parentFile.mkdirs()
                val temporary = File(target.parentFile, target.name + ".restoring-$id")
                source.copyTo(temporary, overwrite = true)
                Files.move(temporary.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
            // A WAL from the old database must never be replayed into the restored database.
            for (suffix in listOf("-wal", "-shm")) {
                val old = File(home, "db/$DB_NAME$suffix")
                if (old.exists()) Files.move(old.toPath(), File(rollback, old.name + ".preserved").toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
            Files.move(marker.toPath(), File(stage, "applied.txt").toPath())
        } catch (error: Exception) {
            originals.forEach { target -> File(rollback, target.name).takeIf { it.isFile }?.copyTo(target, overwrite=true) }
            throw error
        }
    }
}
