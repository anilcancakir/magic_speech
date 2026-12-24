package com.anilcancakir.magic_speech

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

private const val PERMISSION_REQUEST = 21075

/**
 * Speech's Android half, on the `magic_speech` channel.
 *
 * It opens one microphone at a time and reports what it hears as `words` and
 * `end`, each with the id of the listen. When a listen ends, and with which
 * words, is decided in Dart.
 */
class MagicSpeechPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var channel: MethodChannel

    private lateinit var context: Context

    private var activity: ActivityPluginBinding? = null

    /** The `prepare` that waits for the person's answer. */
    private var asking: MethodChannel.Result? = null

    private var current: Listen? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "magic_speech")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        close()
    }

    override fun onMethodCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "reset" -> {
                close()
                result.success(null)
            }
            "isSupported" -> isSupported(tagOf(call.arguments()!!), result)
            "hasPermission" -> result.success(hasPermission())
            "prepare" -> prepare(result)
            "listen" -> {
                listen(
                    call.argument<Long>("id")!!,
                    tagOf(call.argument("localeId")!!),
                    call.argument<Number>("listenFor")!!.toLong(),
                    call.argument<Number>("pauseFor")!!.toInt(),
                )
                result.success(null)
            }
            "stop" -> {
                current?.takeIf { it.id == call.arguments }?.stop()
                result.success(null)
            }
            "cancel" -> {
                if (current?.id == call.arguments) close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // Android 12 is the first version with a recogniser that is guaranteed to
    // stay on the device.
    private fun hasRecognizer(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    private fun isSupported(
        languageTag: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !hasRecognizer()) {
            return result.success(hasRecognizer())
        }

        InstalledLanguages(context).include(languageTag) { result.success(it) }
    }

    private fun listen(
        id: Long,
        languageTag: String,
        listenFor: Long,
        pauseFor: Int,
    ) {
        close()

        // Throws, which Dart hears as an error, on a phone without an on-device
        // recogniser.
        val listen =
            Listen(
                context,
                id,
                onWords = { words, isFinal ->
                    report(id, "words", mapOf("id" to id, "words" to words, "isFinal" to isFinal), isLast = isFinal)
                },
                onEnd = { failure ->
                    report(id, "end", mapOf("id" to id, "failure" to failure), isLast = true)
                },
            )
        current = listen
        try {
            listen.start(languageTag, listenFor, pauseFor)
        } catch (error: RuntimeException) {
            close()
            throw error
        }
    }

    /** Passes on what the listen [id] says, unless it is no longer the current one. */
    private fun report(
        id: Long,
        method: String,
        arguments: Map<String, Any?>,
        isLast: Boolean,
    ) {
        if (current?.id != id) return

        if (isLast) close()
        channel.invokeMethod(method, arguments)
    }

    private fun close() {
        current?.destroy()
        current = null
    }

    private fun tagOf(localeId: String): String = localeId.replace('_', '-')

    // ---------------------------------------------------------------------------
    // Permission
    // ---------------------------------------------------------------------------

    private fun hasPermission(): Boolean =
        context.checkPermission(
            Manifest.permission.RECORD_AUDIO,
            Process.myPid(),
            Process.myUid(),
        ) == PackageManager.PERMISSION_GRANTED

    private fun prepare(result: MethodChannel.Result) {
        val host = activity?.activity
        when {
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !hasRecognizer() -> result.success("unavailable")
            hasPermission() -> result.success("granted")
            host == null -> result.success("interrupted")
            else -> {
                asking = result
                host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false

        // No answer at all is a prompt that was cancelled, not a refusal.
        answer(
            when {
                grantResults.isEmpty() -> "interrupted"
                hasPermission() -> "granted"
                else -> "denied"
            },
        )
        return true
    }

    private fun answer(permission: String) {
        asking?.success(permission)
        asking = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    // The prompt outlives a rotation: Android hands its answer to the next activity.
    override fun onDetachedFromActivityForConfigChanges() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
    }

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        answer("interrupted")
    }
}
