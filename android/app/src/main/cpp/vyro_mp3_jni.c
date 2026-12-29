/* Thin JNI layer over LAME for com.vyro.app.Mp3FileWriter. */
#include <jni.h>
#include <stdint.h>

#include "lame.h"

#define ENCODER(handle) ((lame_global_flags *)(intptr_t)(handle))

JNIEXPORT jlong JNICALL
Java_com_vyro_app_Mp3FileWriter_nativeOpen(JNIEnv *env, jobject self,
                                           jint sample_rate, jint channels,
                                           jint quality) {
    lame_global_flags *lame = lame_init();
    if (lame == NULL) return 0;
    lame_set_in_samplerate(lame, sample_rate);
    lame_set_num_channels(lame, channels);
    lame_set_mode(lame, channels == 1 ? MONO : JOINT_STEREO);
    lame_set_VBR(lame, vbr_default);
    lame_set_VBR_q(lame, quality);
    /* Song tags are written by the app afterwards. */
    lame_set_write_id3tag_automatic(lame, 0);
    if (lame_init_params(lame) < 0) {
        lame_close(lame);
        return 0;
    }
    return (jlong)(intptr_t)lame;
}

/* [pcm] holds [frames] frames of interleaved samples. */
JNIEXPORT jint JNICALL
Java_com_vyro_app_Mp3FileWriter_nativeEncode(JNIEnv *env, jobject self,
                                             jlong handle, jshortArray pcm,
                                             jint frames, jbyteArray out) {
    lame_global_flags *lame = ENCODER(handle);
    jshort *in = (*env)->GetShortArrayElements(env, pcm, NULL);
    if (in == NULL) return -1;
    jbyte *mp3 = (*env)->GetByteArrayElements(env, out, NULL);
    if (mp3 == NULL) {
        (*env)->ReleaseShortArrayElements(env, pcm, in, JNI_ABORT);
        return -1;
    }
    int size = (*env)->GetArrayLength(env, out);
    int written =
        lame_get_num_channels(lame) == 1
            ? lame_encode_buffer(lame, in, in, frames, (unsigned char *)mp3,
                                 size)
            : lame_encode_buffer_interleaved(lame, in, frames,
                                             (unsigned char *)mp3, size);
    (*env)->ReleaseByteArrayElements(env, out, mp3, 0);
    (*env)->ReleaseShortArrayElements(env, pcm, in, JNI_ABORT);
    return written;
}

JNIEXPORT jint JNICALL
Java_com_vyro_app_Mp3FileWriter_nativeFlush(JNIEnv *env, jobject self,
                                            jlong handle, jbyteArray out) {
    jbyte *mp3 = (*env)->GetByteArrayElements(env, out, NULL);
    if (mp3 == NULL) return -1;
    int written = lame_encode_flush(ENCODER(handle), (unsigned char *)mp3,
                                    (*env)->GetArrayLength(env, out));
    (*env)->ReleaseByteArrayElements(env, out, mp3, 0);
    return written;
}

/* The header frame with the duration and seek table, which belongs at the very
 * start of the file. Call after flushing. */
JNIEXPORT jint JNICALL
Java_com_vyro_app_Mp3FileWriter_nativeHeaderFrame(JNIEnv *env, jobject self,
                                                  jlong handle,
                                                  jbyteArray out) {
    jbyte *frame = (*env)->GetByteArrayElements(env, out, NULL);
    if (frame == NULL) return -1;
    size_t size = (size_t)(*env)->GetArrayLength(env, out);
    size_t needed =
        lame_get_lametag_frame(ENCODER(handle), (unsigned char *)frame, size);
    (*env)->ReleaseByteArrayElements(env, out, frame, 0);
    return needed <= size ? (jint)needed : -1;
}

JNIEXPORT void JNICALL
Java_com_vyro_app_Mp3FileWriter_nativeClose(JNIEnv *env, jobject self,
                                            jlong handle) {
    lame_close(ENCODER(handle));
}
