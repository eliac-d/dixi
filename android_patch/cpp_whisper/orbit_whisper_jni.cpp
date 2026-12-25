#include <jni.h>
#include <string>
#include <vector>
#include <algorithm>
#include "whisper.h"

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_tuapp_asistente_actions_WhisperBridge_nativeLoadModel(
        JNIEnv *env,
        jobject,
        jstring pathJStr) {
    const char *path = env->GetStringUTFChars(pathJStr, nullptr);
    struct whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    struct whisper_context *ctx = whisper_init_from_file_with_params(path, cparams);
    env->ReleaseStringUTFChars(pathJStr, path);
    return reinterpret_cast<jlong>(ctx);
}

JNIEXPORT jstring JNICALL
Java_com_tuapp_asistente_actions_WhisperBridge_nativeTranscribe(
        JNIEnv *env,
        jobject,
        jlong ptr,
        jfloatArray pcmArray,
        jstring langJStr,
        jint nThreads) {
    auto *ctx = reinterpret_cast<struct whisper_context *>(ptr);
    if (ctx == nullptr || pcmArray == nullptr) {
        return env->NewStringUTF("");
    }

    jsize len = env->GetArrayLength(pcmArray);
    if (len <= 0) {
        return env->NewStringUTF("");
    }

    std::vector<float> pcm(len);
    env->GetFloatArrayRegion(pcmArray, 0, len, pcm.data());

    const char *lang = langJStr != nullptr ? env->GetStringUTFChars(langJStr, nullptr) : "auto";
    std::string langStr = (lang != nullptr && lang[0] != '\0') ? lang : "auto";
    if (langJStr != nullptr && lang != nullptr) {
        env->ReleaseStringUTFChars(langJStr, lang);
    }

    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.n_threads = std::max(1, static_cast<int>(nThreads));
    params.language = langStr.c_str();
    params.translate = false;
    params.detect_language = false;
    params.no_context = true;
    params.no_timestamps = true;
    params.single_segment = false;
    params.print_progress = false;
    params.print_realtime = false;
    params.print_special = false;
    params.print_timestamps = false;

    if (whisper_full(ctx, params, pcm.data(), static_cast<int>(pcm.size())) != 0) {
        return env->NewStringUTF("");
    }

    std::string result;
    const int nSegments = whisper_full_n_segments(ctx);
    for (int i = 0; i < nSegments; ++i) {
        const char *seg = whisper_full_get_segment_text(ctx, i);
        if (seg != nullptr) {
            result += seg;
        }
    }

    return env->NewStringUTF(result.c_str());
}

JNIEXPORT void JNICALL
Java_com_tuapp_asistente_actions_WhisperBridge_nativeFree(
        JNIEnv *,
        jobject,
        jlong ptr) {
    auto *ctx = reinterpret_cast<struct whisper_context *>(ptr);
    if (ctx != nullptr) {
        whisper_free(ctx);
    }
}

}
