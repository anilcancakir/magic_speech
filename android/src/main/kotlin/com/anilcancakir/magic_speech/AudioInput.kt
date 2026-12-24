package com.anilcancakir.magic_speech

import android.Manifest
import android.annotation.TargetApi
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.MediaRecorder
import android.os.Build

/** The one format of an [AudioInput]: mono, 16 bit, this many samples a second. */
internal const val SAMPLE_RATE = 16_000

internal const val BYTES_PER_SECOND = 2 * SAMPLE_RATE

/** Where the audio of a [Wake] comes from. */
internal interface AudioInput {
    /**
     * Waits for audio and answers how many bytes of [into] it filled, or
     * nothing above 0 once the audio is gone for good.
     */
    fun read(into: ByteArray): Int

    /** Ends the audio, and with it a [read] that waits. */
    fun stop()

    /** Gives everything back, once nothing reads any more. */
    fun release()
}

/** The microphone, open from the moment this exists. */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
internal class MicrophoneInput(
    context: Context,
) : AudioManager.AudioRecordingCallback(),
    AudioInput {
    private val recorder: AudioRecord

    /** A call or another app took the microphone, and Android hands out silence. */
    @Volatile
    private var isSilenced = false

    init {
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("The app may not use the microphone.")
        }

        recorder =
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                // A second, so that a busy phone loses nothing.
                BYTES_PER_SECOND,
            )
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            error("The microphone did not open.")
        }

        recorder.registerAudioRecordingCallback(Runnable::run, this)
        try {
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "The microphone is in use." }
        } catch (error: IllegalStateException) {
            release()
            throw error
        }
    }

    override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
        // The list may name the recordings of other apps as well.
        isSilenced = configs.any { it.clientAudioSessionId == recorder.audioSessionId && it.isClientSilenced }
    }

    override fun read(into: ByteArray): Int = if (isSilenced) 0 else recorder.read(into, 0, into.size)

    override fun stop() = recorder.stop()

    override fun release() {
        recorder.unregisterAudioRecordingCallback(this)
        recorder.release()
    }
}
