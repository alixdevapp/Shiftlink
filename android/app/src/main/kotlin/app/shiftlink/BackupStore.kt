package app.shiftlink

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Sauvegarde automatique : copie le fichier préparé par l'appli dans
 * Téléchargements/ShiftLink. Ce dossier n'est pas effacé quand on désinstalle
 * ShiftLink, la sauvegarde reste donc disponible pour une réinstallation.
 */
class BackupStore(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save") return result.notImplemented()
        Thread {
            val out = try {
                save(
                    call.argument<String>("path")!!,
                    call.argument<String>("name")!!,
                    call.argument<String>("uri"),
                )
            } catch (e: Exception) {
                null
            }
            android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(out) }
        }.start()
    }

    /** Renvoie l'adresse du fichier écrit (à réutiliser la fois suivante), ou null. */
    private fun save(path: String, name: String, previous: String?): String? {
        val src = File(path).canonicalFile
        if (src.parentFile != context.cacheDir.canonicalFile || !src.isFile) return null
        if (name.contains('/') || name.contains("..")) return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Android 8 et 9 : écriture directe, si la permission de stockage est accordée.
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "ShiftLink")
            dir.mkdirs()
            val dest = File(dir, name)
            val tmp = File(dir, "$name.tmp")
            src.copyTo(tmp, overwrite = true)
            if (!tmp.renameTo(dest)) {
                tmp.delete()
                return null
            }
            return Uri.fromFile(dest).toString()
        }
        val resolver = context.contentResolver
        // Le fichier déjà écrit par ShiftLink : on le remplace.
        if (previous != null) {
            try {
                val uri = Uri.parse(previous)
                if (uri.scheme == "content") {
                    resolver.openOutputStream(uri, "wt")?.use { o -> src.inputStream().use { it.copyTo(o) } }
                        ?.let { return previous }
                }
            } catch (_: Exception) {
                // Supprimé à la main, ou écrit par une installation précédente : on en crée un.
            }
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/ShiftLink")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return null
        try {
            resolver.openOutputStream(uri, "wt")!!.use { o -> src.inputStream().use { it.copyTo(o) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            return null
        }
        return uri.toString()
    }
}
