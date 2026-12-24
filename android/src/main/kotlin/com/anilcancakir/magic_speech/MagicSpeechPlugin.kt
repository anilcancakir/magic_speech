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
 * It opens one microphone at a time and reports what it hears, each time with
 * the id of the listen or the wake. When a listen ends, with which words, and
 * what is a wake phrase, is decided in Dart.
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

    private var current: OpenMicrophone? = null

    /** The `listen` whose microphone is not open yet. */
    private var opening: MethodChannel.Result? = null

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
            "isWakeSupported" -> isWakeSupported(tagOf(call.arguments()!!), result)
            "hasPermission" -> result.success(hasPermission())
            "prepare" -> prepare(result)
            "listen" -> listen(call, result)
            "wake" -> wake(call, result)
            "wakeCommand" -> {
                currentWake(call.argument("id"))?.command(isOn = call.argument("on")!!)
                result.success(null)
            }
            "wakeFinish" -> {
                currentWake(call.argument("id"))?.finishRound()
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

        // One that does not tell is asked by the listen itself.
        InstalledLanguages(context).include(languageTag) { result.success(it != Installed.NO) }
    }

    /** Whether a recogniser of this phone can listen to audio of the plugin. */
    private fun canWake(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            hasRecognizer() &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) &&
            !Wake.isPipeIgnored

    private fun isWakeSupported(
        languageTag: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !canWake()) return result.success(false)

        // A late one only needs more time, and the wake names a missing language.
        InstalledLanguages(context).include(languageTag) {
            result.success(it == Installed.YES || it == Installed.LATE)
        }
    }

    /** Answers [result] once the microphone is open, or behind the end. */
    private fun listen(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        close()

        val id = call.argument<Long>("id")!!
        // Throws, which Dart hears as an error, on a phone without an on-device
        // recogniser.
        val listen =
            Listen(
                context,
                id,
                SpeechSettings(call),
                endOnSilence = call.argument("endOnSilence")!!,
                pauseFor = call.argument<Number>("pauseFor")!!.toInt(),
                report = ListenReport(id),
            )
        current = listen
        try {
            listen.start(call.argument<Number>("listenFor")!!.toLong())
        } catch (error: RuntimeException) {
            close()
            throw error
        }
        opening = result
    }

    /** Answers [result] once the microphone is open, or why it is not. */
    private fun wake(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        close()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !canWake()) {
            return result.error("unavailable", "This phone cannot recognise a wake phrase.", null)
        }

        val id = call.argument<Long>("id")!!
        val wake =
            Wake(
                context,
                id,
                SpeechSettings(call),
                silenceMs = call.argument<Number>("silence")!!.toLong(),
                input = MicrophoneInput(context),
                report = WakeReport(id),
            )
        current = wake
        try {
            wake.start()
        } catch (error: RuntimeException) {
            close()
            throw error
        }
        result.success(null)
    }

    private fun currentWake(id: Long?): Wake? = (current as? Wake)?.takeIf { it.id == id }

    /** Passes on what the listen or wake [id] says, unless it is no longer the current one. */
    private fun report(
        id: Long,
        method: String,
        arguments: Map<String, Any?>,
        isLast: Boolean = false,
    ) {
        if (current?.id != id) return

        // The microphone closes before the report, and the call that opened it
        // is answered behind it: a failure is told by the end.
        val answer = if (isLast) opening else null
        if (isLast) {
            opening = null
            close()
        }
        channel.invokeMethod(method, mapOf("id" to id) + arguments)
        answer?.success(null)
    }

    private inner class ListenReport(
        private val id: Long,
    ) : Listen.Report {
        override fun open() {
            if (current?.id == id) answerOpening()
        }

        override fun words(
            words: String,
            isFinal: Boolean,
        ) = report(id, "words", mapOf("words" to words, "isFinal" to isFinal), isLast = isFinal)

        override fun level(level: Double) = report(id, "level", mapOf("level" to level))

        override fun end(failure: String?) = report(id, "end", mapOf("failure" to failure), isLast = true)
    }

    private inner class WakeReport(
        private val id: Long,
    ) : Wake.Report {
        override fun phrase(
            round: Int,
            words: String,
            closes: Boolean,
            isFinal: Boolean,
        ) = report(
            id,
            "phrase",
            mapOf("round" to round, "words" to words, "closes" to closes, "isFinal" to isFinal),
        )

        override fun level(level: Double) = report(id, "level", mapOf("level" to level))

        override fun end(failure: String?) = report(id, "end", mapOf("failure" to failure), isLast = true)
    }

    private fun close() {
        current?.destroy()
        current = null
        answerOpening()
    }

    private fun answerOpening() {
        opening?.success(null)
        opening = null
    }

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
