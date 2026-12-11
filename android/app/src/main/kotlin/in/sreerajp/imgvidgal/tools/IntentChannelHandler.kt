package `in`.sreerajp.imgvidgal.tools

import android.app.Activity
import android.app.WallpaperManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import `in`.sreerajp.imgvidgal.media.IncomingUriRules
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hands a scanned code to another app, and refuses to hand over anything else.
 *
 * This is the only place in the app that builds an outgoing intent from text
 * the user did not type. A code came off a poster, a screenshot, or a stranger,
 * so it is untrusted input in the fullest sense: an unchecked `intent:` or
 * `content:` URI here would let a printed square reach into other apps or at
 * this app's own private files.
 *
 * So the rule is a permitted list, never a forbidden one. Six schemes are
 * allowed and everything else is refused. Dart checks first, in
 * `ScanActionResolver`; this checks again, because the Dart side is one bug
 * away from being bypassed and a second gate costs almost nothing.
 *
 * Nothing here reaches the internet. An `http` URL is handed to the browser,
 * which is the user's own app making its own connection; this app opens no
 * socket, and hard rule 2 is untouched.
 */
class IntentChannelHandler(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME).also {
        it.setMethodCallHandler(this)
    }
    private var initialIntentConsumed = false

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openUri" -> openUri(call, result)
            "openWifiSettings" -> openWifiSettings(result)
            "suggestWifiNetwork" -> suggestWifiNetwork(call, result)
            "copyToClipboard" -> copyToClipboard(call, result)
            "getInitialMediaIntent" -> getInitialMediaIntent(result)
            "shareFile" -> shareFile(call, result)
            "shareMediaUris" -> shareMediaUris(call, result)
            "setAsWallpaper" -> setAsWallpaper(call, result)
            "getInitialPickRequest" -> getInitialPickRequest(result)
            "finishPick" -> finishPick(call, result)
            "cancelPick" -> cancelPick(result)
            else -> result.notImplemented()
        }
    }

    /**
     * Opens a `http`, `https`, `tel`, `mailto`, `sms` or `geo` URI.
     *
     * `ACTION_VIEW` with an explicit `Uri` is deliberate. `Intent.parseUri`
     * would accept the `intent:` form, which can name a target component and
     * carry its own extras — exactly the thing a hostile QR code wants.
     */
    private fun openUri(call: MethodCall, result: MethodChannel.Result) {
        val raw = call.argument<String>("uri")
        if (raw.isNullOrBlank()) {
            result.error("bad_uri", "No address was given", null)
            return
        }

        val uri = try {
            Uri.parse(raw)
        } catch (error: Exception) {
            result.error("bad_uri", "The address could not be read", null)
            return
        }

        val scheme = uri.scheme?.lowercase()
        if (scheme == null || scheme !in ALLOWED_SCHEMES) {
            result.error(
                "blocked_scheme",
                "This kind of address is not opened by the app",
                null
            )
            return
        }

        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            // Never let the code choose the component it lands in.
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        try {
            activity.startActivity(intent)
            result.success(true)
        } catch (error: ActivityNotFoundException) {
            result.error("no_app", "No app on this device can open it", null)
        } catch (error: SecurityException) {
            result.error("refused", "Android refused to open it", null)
        }
    }

    /** Opens the system Wi-Fi screen so the user picks the network by hand. */
    private fun openWifiSettings(result: MethodChannel.Result) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            Intent(Settings.Panel.ACTION_WIFI)
        } else {
            Intent(Settings.ACTION_WIFI_SETTINGS)
        }.apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }

        try {
            activity.startActivity(intent)
            result.success(true)
        } catch (error: ActivityNotFoundException) {
            result.error("no_app", "The Wi-Fi settings could not be opened", null)
        }
    }

    /**
     * Offers the network to Android, then opens the Wi-Fi screen.
     *
     * A suggestion is the strongest thing an app may do here without holding
     * location permission, and it is the right strength: Android decides, and
     * the user still taps the network themselves. The app never silently joins
     * anything, which matters when the code came off a wall in a cafe.
     *
     * Below Android 10 there is no suggestion API worth using — the old
     * `addNetwork` route is deprecated and refused to apps that do not own the
     * network — so the honest answer is to say it is not supported and let the
     * Dart side fall back to the settings screen and the copied password.
     */
    private fun suggestWifiNetwork(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }

        val ssid = call.argument<String>("ssid")
        if (ssid.isNullOrBlank()) {
            result.error("bad_network", "No network name was given", null)
            return
        }

        val password = call.argument<String>("password").orEmpty()
        val security = call.argument<String>("security").orEmpty().lowercase()
        val hidden = call.argument<Boolean>("hidden") ?: false

        val suggestion = try {
            WifiNetworkSuggestion.Builder()
                .setSsid(ssid)
                .setIsHiddenSsid(hidden)
                .apply {
                    when {
                        security == "sae" && password.isNotEmpty() ->
                            setWpa3Passphrase(password)
                        password.isNotEmpty() -> setWpa2Passphrase(password)
                        // An open network needs no passphrase set at all.
                    }
                }
                .build()
        } catch (error: IllegalArgumentException) {
            // A name or passphrase Android will not accept, such as one that
            // is too long. Not worth an error dialog: the settings screen is
            // still a perfectly good answer.
            result.success(false)
            return
        }

        val manager = activity.applicationContext
            .getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (manager == null) {
            result.success(false)
            return
        }

        val status = try {
            manager.addNetworkSuggestions(listOf(suggestion))
        } catch (error: Exception) {
            result.success(false)
            return
        }

        val accepted = status == WifiManager.STATUS_NETWORK_SUGGESTIONS_SUCCESS ||
            status == WifiManager.STATUS_NETWORK_SUGGESTIONS_ERROR_ADD_DUPLICATE

        result.success(accepted)
    }

    /**
     * Puts text on the clipboard.
     *
     * `isSensitive` marks a Wi-Fi password so Android 13 and above does not
     * show it in the clipboard preview toast. A password read off a card is
     * still a password, and it should not end up on a screen someone else is
     * looking at.
     */
    private fun copyToClipboard(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")
        if (text == null) {
            result.error("bad_text", "There was nothing to copy", null)
            return
        }

        val label = call.argument<String>("label").orEmpty()
        val sensitive = call.argument<Boolean>("isSensitive") ?: false

        val manager = activity.getSystemService(Context.CLIPBOARD_SERVICE)
            as? ClipboardManager
        if (manager == null) {
            result.error("no_clipboard", "The clipboard is not available", null)
            return
        }

        val clip = ClipData.newPlainText(label, text).apply {
            if (sensitive && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                description.extras = android.os.PersistableBundle().apply {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                }
            }
        }

        manager.setPrimaryClip(clip)
        result.success(true)
    }

    /**
     * Forwards an incoming intent to Flutter if it targets media viewing.
     * Called when the app is already in memory and receives a new intent.
     */
    fun handleNewIntent(intent: Intent) {
        val data = extractMediaIntentData(intent) ?: return
        channel.invokeMethod("onMediaIntent", data)
    }

    /**
     * Returns the media data from the launch intent if the app was opened
     * to view an image or video file. Consumed after the first read.
     */
    private fun getInitialMediaIntent(result: MethodChannel.Result) {
        if (initialIntentConsumed) {
            result.success(null)
            return
        }
        val data = extractMediaIntentData(activity.intent)
        if (data != null) {
            initialIntentConsumed = true
        }
        result.success(data)
    }

    /**
     * Shares a local file through the Android system share sheet (ACTION_SEND).
     *
     * Uses FileProvider to expose a content URI with read grant permissions,
     * maintaining 100% offline local IPC with zero external network access.
     */
    private fun shareFile(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        if (filePath.isNullOrBlank()) {
            result.error("bad_path", "No file path was given", null)
            return
        }

        val file = File(filePath)
        if (!file.exists()) {
            result.error("not_found", "The file does not exist", null)
            return
        }

        // Only files in the share folder may leave the app. The file provider
        // is limited to the same folder; this check gives a clear error
        // instead of an IllegalArgumentException from getUriForFile.
        val shareRoot = File(activity.cacheDir, SHARE_FOLDER).canonicalFile
        if (!file.canonicalPath.startsWith(shareRoot.path + File.separator)) {
            result.error("bad_path", "Only files in the share folder can be shared", null)
            return
        }

        val mimeType = call.argument<String>("mimeType") ?: "image/*"
        val title = call.argument<String>("title") ?: "Share Media"

        try {
            val contentUri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file
            )

            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            val chooser = Intent.createChooser(shareIntent, title).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(chooser)
            result.success(true)
        } catch (e: Exception) {
            result.error("share_failed", e.message ?: "Failed to share file", null)
        }
    }

    /**
     * Shares gallery items through the Android share sheet, by their own
     * MediaStore addresses. Nothing is copied.
     *
     * Only `content://media/...` addresses are accepted. Dart checks this too
     * (`canShareItem`); this second check means a bug there can never hand
     * out the app's own private files (vault, cache, database).
     *
     * One item goes out as ACTION_SEND, several as ACTION_SEND_MULTIPLE. The
     * addresses are also put in a ClipData: that is what makes the read grant
     * cover every item, not only the first, in a multiple share. The grant is
     * read-only and ends when the receiving app's task is done with it.
     */
    private fun shareMediaUris(call: MethodCall, result: MethodChannel.Result) {
        val raw = call.argument<List<String>>("uris")
        if (raw.isNullOrEmpty()) {
            result.error("bad_uri", "Nothing was given to share", null)
            return
        }
        if (raw.size > MAX_SHARE_ITEMS) {
            result.error("too_many", "Too many items to share at once", null)
            return
        }

        val uris = ArrayList<Uri>(raw.size)
        for (value in raw) {
            val uri = try {
                Uri.parse(value)
            } catch (e: Exception) {
                null
            }
            if (uri == null ||
                uri.scheme != ContentResolver.SCHEME_CONTENT ||
                uri.authority != MediaStore.AUTHORITY
            ) {
                result.error("bad_uri", "Only MediaStore items can be shared", null)
                return
            }
            uris.add(uri)
        }

        val mimeType = call.argument<String>("mimeType")
            ?.takeIf { it.contains('/') } ?: "*/*"
        val chooserTitle = call.argument<String>("chooserTitle") ?: ""

        val clip = ClipData.newRawUri("", uris.first()).apply {
            for (index in 1 until uris.size) {
                addItem(ClipData.Item(uris[index]))
            }
        }

        val shareIntent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).apply {
                putExtra(Intent.EXTRA_STREAM, uris.first())
            }
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
        }.apply {
            type = mimeType
            clipData = clip
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

        try {
            activity.startActivity(Intent.createChooser(shareIntent, chooserTitle))
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", "No app can receive these items", null)
        } catch (e: SecurityException) {
            result.error("refused", "Android refused to share these items", null)
        } catch (e: RuntimeException) {
            // A list too large for one intent (TransactionTooLargeException is
            // wrapped in a RuntimeException by startActivity).
            result.error("share_failed", "The share sheet could not be opened", null)
        }
    }

    /**
     * Opens Android's own wallpaper screen for one photo.
     *
     * The app never sets the wallpaper itself, so it needs no SET_WALLPAPER
     * permission: the system screen (or the app the user picks) does that.
     * The only thing handed out is a read grant for this one URI.
     *
     * Only a MediaStore address (`content://media/...`) is accepted. Dart
     * checks this too (`canSetAsWallpaper`); this second check means a bug
     * there can never hand out the app's own private files.
     */
    private fun setAsWallpaper(call: MethodCall, result: MethodChannel.Result) {
        val uriString = call.argument<String>("uri")
        val uri = uriString?.let { Uri.parse(it) }
        if (uri == null ||
            uri.scheme != ContentResolver.SCHEME_CONTENT ||
            uri.authority != MediaStore.AUTHORITY
        ) {
            result.error("bad_uri", "Only a MediaStore photo can be set as wallpaper", null)
            return
        }

        val mimeType = call.argument<String>("mimeType")
            ?.takeIf { it.startsWith("image/") } ?: "image/*"
        val chooserTitle = call.argument<String>("chooserTitle") ?: ""

        // First choice: the system crop-and-set screen. Some phone makers do
        // not support it and throw, so the "Set as" list is the fallback.
        val wallpaperIntent = try {
            WallpaperManager.getInstance(activity)
                .getCropAndSetWallpaperIntent(uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (e: Exception) {
            null
        }
        if (wallpaperIntent != null) {
            try {
                activity.startActivity(wallpaperIntent)
                result.success(true)
                return
            } catch (e: ActivityNotFoundException) {
                // Fall through to the "Set as" list.
            } catch (e: SecurityException) {
                // Fall through to the "Set as" list.
            }
        }

        val attachIntent = Intent(Intent.ACTION_ATTACH_DATA).apply {
            setDataAndType(uri, mimeType)
            putExtra("mimeType", mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            activity.startActivity(Intent.createChooser(attachIntent, chooserTitle))
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", "No app can set a wallpaper", null)
        } catch (e: SecurityException) {
            result.error("no_app", "No app can set a wallpaper", null)
        }
    }

    /** Whether the app was started by another app to pick photos or videos. */
    private fun isPickLaunch(): Boolean {
        val action = activity.intent?.action
        return action == Intent.ACTION_GET_CONTENT || action == Intent.ACTION_PICK
    }

    /**
     * Says whether the app was opened to pick for another app, and what for.
     *
     * Returns `{ kind: "image" | "video" | "any", allowMultiple }`, or null
     * for a normal start. Read on every call: unlike "Open with", the pick
     * request is the whole reason this activity exists, so it never changes.
     */
    private fun getInitialPickRequest(result: MethodChannel.Result) {
        val intent = activity.intent
        if (intent == null || !isPickLaunch()) {
            result.success(null)
            return
        }

        val types = mutableListOf<String>()
        intent.getStringArrayExtra(Intent.EXTRA_MIME_TYPES)?.let { types.addAll(it) }
        if (types.isEmpty()) intent.type?.let { types.add(it) }
        if (types.isEmpty()) {
            // An older app picks with a MediaStore folder address instead of
            // a type, for example content://media/external/images/media.
            intent.data?.let { uri ->
                val segments = uri.pathSegments
                when {
                    "images" in segments -> types.add("image/*")
                    "video" in segments -> types.add("video/*")
                }
            }
        }

        val lower = types.map { it.lowercase() }
        val kind = when {
            lower.isEmpty() -> "any"
            lower.all { it.startsWith("image/") || it == CURSOR_DIR_IMAGE } -> "image"
            lower.all { it.startsWith("video/") || it == CURSOR_DIR_VIDEO } -> "video"
            else -> "any"
        }

        result.success(
            mapOf(
                "kind" to kind,
                "allowMultiple" to intent.getBooleanExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
            )
        )
    }

    /**
     * Hands the chosen items back to the app that asked, and closes.
     *
     * Only a single photo or video MediaStore row address is accepted
     * (`content://media/<volume>/<images|video>/media/<id>`). Dart checks
     * this too (`canPickItem`); this second check means a bug there can never
     * hand out the app's own private files, a whole collection, or a
     * non-media file. The grant is read-only and not persistable: the other
     * app can read exactly these items, for as long as Android allows.
     */
    private fun finishPick(call: MethodCall, result: MethodChannel.Result) {
        if (!isPickLaunch()) {
            result.error("not_picking", "The app was not opened to pick", null)
            return
        }
        val raw = call.argument<List<String>>("uris")
        if (raw.isNullOrEmpty()) {
            result.error("bad_uri", "Nothing was chosen", null)
            return
        }
        val allowMultiple = activity.intent
            ?.getBooleanExtra(Intent.EXTRA_ALLOW_MULTIPLE, false) ?: false
        if (raw.size > 1 && !allowMultiple) {
            result.error("too_many", "Only one item may be chosen", null)
            return
        }
        if (raw.size > MAX_SHARE_ITEMS) {
            result.error("too_many", "Too many items chosen", null)
            return
        }

        val uris = ArrayList<Uri>(raw.size)
        for (value in raw) {
            val uri = try {
                Uri.parse(value)
            } catch (e: Exception) {
                null
            }
            if (uri == null || !isPickableMediaUri(uri)) {
                result.error("bad_uri", "Only gallery photos and videos can be chosen", null)
                return
            }
            uris.add(uri)
        }

        val mimeTypes = call.argument<List<String>>("mimeTypes").orEmpty()
        val clip = ClipData.newRawUri("", uris.first()).apply {
            for (index in 1 until uris.size) addItem(ClipData.Item(uris[index]))
        }
        val reply = Intent().apply {
            val firstType = mimeTypes.firstOrNull()?.takeIf { it.contains('/') }
            if (uris.size == 1 && firstType != null) {
                setDataAndType(uris.first(), firstType)
            } else {
                data = uris.first()
            }
            clipData = clip
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

        result.success(true)
        activity.setResult(Activity.RESULT_OK, reply)
        activity.finish()
    }

    /** Tells the app that asked that nothing was chosen, and closes. */
    private fun cancelPick(result: MethodChannel.Result) {
        if (!isPickLaunch()) {
            result.error("not_picking", "The app was not opened to pick", null)
            return
        }
        result.success(true)
        activity.setResult(Activity.RESULT_CANCELED)
        activity.finish()
    }

    /** `content://media/<volume>/<images|video>/media/<id>` and nothing else. */
    private fun isPickableMediaUri(uri: Uri): Boolean {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return false
        if (mediaStoreIdOf(uri) == null) return false
        return uri.pathSegments[1] in PICKABLE_COLLECTIONS
    }

    /**
     * Extracts safe URI, MIME type, and display name from an ACTION_VIEW intent.
     */
    private fun extractMediaIntentData(intent: Intent?): Map<String, Any?>? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        // A refused link is reported, so the user is told why nothing opened,
        // but nothing about it (URI, name, size) is sent across.
        if (!IncomingUriRules.isAllowed(activity, uri)) return REFUSED_INTENT

        val resolver = activity.contentResolver
        var mimeType = intent.type ?: resolver.getType(uri)
        var displayName: String? = null
        var size: Long? = null

        if (uri.scheme == ContentResolver.SCHEME_CONTENT) {
            try {
                resolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                    null,
                    null,
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIndex != -1) displayName = cursor.getString(nameIndex)
                        val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIndex != -1) size = cursor.getLong(sizeIndex)
                    }
                }
            } catch (_: Exception) {}
        }

        if (displayName.isNullOrBlank()) {
            displayName = uri.lastPathSegment ?: "media"
        }

        if (mimeType.isNullOrBlank()) {
            val extension = MimeTypeMap.getFileExtensionFromUrl(uri.toString())
            if (!extension.isNullOrEmpty()) {
                mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension.lowercase())
            }
        }

        val resolvedMime = mimeType ?: "image/*"
        val isVideo = resolvedMime.startsWith("video/")

        return mapOf(
            "uri" to uri.toString(),
            "mimeType" to resolvedMime,
            "displayName" to displayName,
            "size" to (size ?: 0L),
            "isVideo" to isVideo,
            "mediaStoreId" to findMediaStoreId(uri)
        )
    }

    /**
     * Finds the gallery's own MediaStore id for an "open with" link, or null.
     *
     * The gallery database keys every item by its MediaStore `_ID`. With that
     * id the viewer can open the item inside the timeline, so the user can
     * swipe to the photos around it, instead of seeing one lonely copy.
     *
     * The id is only a lookup key in the app's own database. It is never used
     * to open a file, so a wrong id can at worst show nothing extra.
     */
    private fun findMediaStoreId(uri: Uri): String? {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        mediaStoreIdOf(uri)?.let { return it }

        // A file manager link (Storage Access Framework). Android 10+ can
        // tell which MediaStore row it is; older versions cannot.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        return try {
            if (!DocumentsContract.isDocumentUri(activity, uri)) return null
            MediaStore.getMediaUri(activity, uri)?.let { mediaStoreIdOf(it) }
        } catch (_: Exception) {
            // Not a MediaStore file, or Android refused to say. The viewer
            // then shows the file on its own, as before.
            null
        }
    }

    /**
     * Reads the id from a `content://media/<volume>/<images|video|file>/media/<id>`
     * address. The shape is checked on purpose: the photo picker's
     * `content://media/picker/...` links end in a number too, but it is not
     * a MediaStore id.
     */
    private fun mediaStoreIdOf(uri: Uri): String? {
        if (uri.authority != MediaStore.AUTHORITY) return null
        val segments = uri.pathSegments
        if (segments.size != 4) return null
        if (segments[1] !in MEDIA_COLLECTIONS || segments[2] != "media") return null
        return try {
            ContentUris.parseId(uri).takeIf { it > 0 }?.toString()
        } catch (_: Exception) {
            null
        }
    }

    private companion object {
        const val CHANNEL_NAME = "in.sreerajp.imgvidgal/intents"

        /**
         * The cache sub-folder that shared files are written to. Must match
         * `ShareService.shareFolderName` in Dart and `res/xml/provider_paths.xml`.
         */
        const val SHARE_FOLDER = "shared_media"

        /**
         * The most items one share may hold. Kept in step with
         * `AppConstants.batchMaxSelectionSize` on the Dart side.
         */
        const val MAX_SHARE_ITEMS = 500

        /** MediaStore collections whose rows the gallery indexes. */
        val MEDIA_COLLECTIONS = setOf("images", "video", "file")

        /** Collections a pick may return. "file" rows can be any file. */
        val PICKABLE_COLLECTIONS = setOf("images", "video")

        /** Types older apps use when they pick with a MediaStore folder. */
        const val CURSOR_DIR_IMAGE = "vnd.android.cursor.dir/image"
        const val CURSOR_DIR_VIDEO = "vnd.android.cursor.dir/video"

        /** What Flutter receives for a link that IncomingUriRules refused. */
        val REFUSED_INTENT: Map<String, Any?> = mapOf("refused" to true)

        /**
         * The only schemes this app will ever launch.
         *
         * Kept in step with `AppConstants.scanLaunchableSchemes` on the Dart
         * side. Adding one here without a reason written down is a security
         * change, not a convenience.
         */
        val ALLOWED_SCHEMES = setOf(
            "http",
            "https",
            "tel",
            "mailto",
            "sms",
            "geo"
        )
    }
}
