package com.maxrave.simpmusic

import okhttp3.OkHttpClient
import java.io.File
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** Opt-in timings are diagnostic only; no telemetry or remote service. */
object DesktopStartup {
    private val origin = System.nanoTime()
    val artworkClient by lazy { OkHttpClient() }
    fun mark(stage: String) {
        if (java.lang.Boolean.getBoolean("rishify.startupTrace")) {
            System.err.println("RISHIFY_STARTUP $stage ${(System.nanoTime() - origin) / 1_000_000}")
        }
    }

    fun useNativeChrome(): Boolean {
        if (System.getProperty("compose.window.no-transparent") == "true") return true
        val os = System.getProperty("os.name", "")
        if (!os.contains("Windows", true)) return os.contains("Linux", true)
        val cached = File(System.getProperty("user.home"), ".rishify/window-chrome-v2.txt")
        val previous = runCatching { cached.readText().trim().toBooleanStrictOrNull() }.getOrNull() ?: true
        thread(name = "RishiFy-Hardware-Probe", isDaemon = true) {
            runCatching {
                val process = ProcessBuilder("powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model | Format-List | Out-String).Trim()")
                    .redirectErrorStream(true).start()
                if (!process.waitFor(3, TimeUnit.SECONDS)) { process.destroyForcibly(); return@runCatching }
                val info = process.inputStream.bufferedReader().readText()
                if (process.exitValue() != 0 || info.isBlank()) return@runCatching
                val isVM = listOf("Parallels", "VirtualBox", "VMware", "QEMU", "KVM", "Xen", "Hyper-V").any { info.contains(it, true) }
                cached.parentFile.mkdirs()
                cached.writeText(isVM.toString())
            }
        }
        return previous
    }
}
