package com.vyro.app

import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/**
 * Writes 16-bit PCM to an MP3 file with LAME (VBR V2, about 190 kbps, the same
 * setting the Windows app gives ffmpeg).
 *
 * Call [write] with the samples and [finish] once; [close] always.
 */
internal class Mp3FileWriter(
    file: File,
    sampleRate: Int,
    private val channels: Int,
) : Closeable {
    private val output: RandomAccessFile
    private var handle: Long
    private var buffer = ByteArray(16 * 1024)

    init {
        require(channels == 1 || channels == 2) { "Only mono or stereo" }
        System.loadLibrary("mp3lame")
        System.loadLibrary("vyromp3")
        handle = nativeOpen(sampleRate, channels, VBR_QUALITY)
        if (handle == 0L) throw IOException("LAME rejected $sampleRate Hz")
        output = RandomAccessFile(file, "rw")
        output.setLength(0)
    }

    /** [pcm] holds [frames] frames, left and right interleaved in stereo. */
    fun write(pcm: ShortArray, frames: Int) {
        if (frames == 0) return
        require(frames * channels <= pcm.size)
        // LAME's own worst case for the output of one call.
        val needed = frames + frames / 4 + 7200
        if (buffer.size < needed) buffer = ByteArray(needed)
        save(nativeEncode(handle, pcm, frames, buffer))
    }

    fun finish() {
        save(nativeFlush(handle, buffer))
        val length = nativeHeaderFrame(handle, buffer)
        if (length > 0) {
            output.seek(0)
            output.write(buffer, 0, length)
        }
    }

    private fun save(length: Int) {
        if (length < 0) throw IOException("MP3 encoding failed ($length)")
        output.write(buffer, 0, length)
    }

    override fun close() {
        if (handle != 0L) {
            nativeClose(handle)
            handle = 0L
        }
        output.close()
    }

    private external fun nativeOpen(sampleRate: Int, channels: Int, quality: Int): Long

    private external fun nativeEncode(handle: Long, pcm: ShortArray, frames: Int, out: ByteArray): Int

    private external fun nativeFlush(handle: Long, out: ByteArray): Int

    private external fun nativeHeaderFrame(handle: Long, out: ByteArray): Int

    private external fun nativeClose(handle: Long)

    private companion object {
        const val VBR_QUALITY = 2
    }
}
