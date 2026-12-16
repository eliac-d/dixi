#include <jni.h>
#include <atomic>
#include <string>
#include <vector>
#include <android/log.h>
#include "llama.h"

#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "OrbitLlama", __VA_ARGS__)

struct LlamaSession {
    llama_model * model = nullptr;
    llama_context * ctx = nullptr;
    const llama_vocab * vocab = nullptr;
};

static std::atomic<bool> g_stop{false};
static bool g_backend_initialized = false;

static std::string jstring_to_string(JNIEnv * env, jstring s) {
    if (!s) return "";
    const char * chars = env->GetStringUTFChars(s, nullptr);
    std::string out(chars ? chars : "");
    env->ReleaseStringUTFChars(s, chars);
    return out;
}

static bool is_complete_utf8(const std::string & s) {
    if (s.empty()) return true;
    size_t i = s.size();
    while (i > 0 && (s[i - 1] & 0xC0) == 0x80) i--;
    if (i == 0) return false;
    unsigned char c = s[i - 1];
    int need = 0;
    if ((c & 0x80) == 0) need = 1;
    else if ((c & 0xE0) == 0xC0) need = 2;
    else if ((c & 0xF0) == 0xE0) need = 3;
    else if ((c & 0xF8) == 0xF0) need = 4;
    else return false;
    return (s.size() - (i - 1)) >= (size_t) need;
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_tuapp_asistente_actions_LlamaBridge_nativeLoadModel(
    JNIEnv * env, jobject, jstring jpath, jint n_ctx, jint n_threads) {

    std::string path = jstring_to_string(env, jpath);

    if (!g_backend_initialized) {
        llama_backend_init();
        g_backend_initialized = true;
    }

    llama_model_params mparams = llama_model_default_params();
    // use_mmap ya no existe; load_mode por defecto es LLAMA_LOAD_MODE_AUTO
    // que activa mmap automáticamente cuando es posible.

    llama_model * model = llama_model_load_from_file(path.c_str(), mparams);
    if (!model) {
        LOGE("No se pudo cargar el modelo: %s", path.c_str());
        return 0;
    }

    llama_context_params cparams = llama_context_default_params();
    cparams.n_ctx = (uint32_t) n_ctx;
    cparams.n_threads = (int32_t) n_threads;
    cparams.n_threads_batch = (int32_t) n_threads;

    llama_context * ctx = llama_init_from_model(model, cparams);
    if (!ctx) {
        llama_model_free(model);
        return 0;
    }

    auto * session = new LlamaSession();
    session->model = model;
    session->ctx = ctx;
    session->vocab = llama_model_get_vocab(model);
    return reinterpret_cast<jlong>(session);
}

extern "C" JNIEXPORT void JNICALL
Java_com_tuapp_asistente_actions_LlamaBridge_nativeGenerate(
    JNIEnv * env, jobject thiz, jlong ptr, jstring jprompt,
    jint max_tokens, jfloat temperature, jfloat top_p) {

    auto * session = reinterpret_cast<LlamaSession *>(ptr);
    if (!session || !session->ctx || !session->model) return;

    g_stop.store(false);
    std::string prompt = jstring_to_string(env, jprompt);

    jclass cls = env->GetObjectClass(thiz);
    jmethodID midToken = env->GetMethodID(cls, "onNativeToken", "(Ljava/lang/String;)V");
    jmethodID midDone = env->GetMethodID(cls, "onNativeDone", "()V");

    const llama_vocab * vocab = session->vocab;

    int n_prompt = -llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), nullptr, 0, true, true);
    if (n_prompt <= 0) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }

    std::vector<llama_token> tokens(n_prompt);
    if (llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), tokens.data(), (int32_t) tokens.size(), true, true) < 0) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }

    int n_ctx = llama_n_ctx(session->ctx);
    if ((int) tokens.size() > n_ctx - max_tokens - 8) {
        int keep = n_ctx - max_tokens - 8;
        if (keep > 0) {
            tokens.erase(tokens.begin(), tokens.end() - keep);
        } else {
            tokens.resize(1);
        }
    }

    // Nuevo batch extendido
    llama_batch_ext * batch = llama_batch_ext_init(session->ctx);
    if (!batch) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }

    for (size_t i = 0; i < tokens.size(); ++i) {
        int32_t idx = llama_batch_ext_add_token(batch, 0, tokens[i]);
        if (idx < 0) continue;
        llama_pos pos = (llama_pos) i;
        llama_batch_ext_set_pos(batch, idx, &pos);
    }

    if (llama_process(session->ctx, LLAMA_PROCESS_TYPE_DECODE, batch) != 0) {
        llama_batch_ext_free(batch);
        env->CallVoidMethod(thiz, midDone);
        return;
    }
    llama_batch_ext_free(batch);

    auto * smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
    llama_sampler_chain_add(smpl, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(smpl, llama_sampler_init_top_p(top_p, 1));
    llama_sampler_chain_add(smpl, llama_sampler_init_temp(temperature));
    llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));

    std::string utf8buf;
    llama_pos next_pos = (llama_pos) tokens.size();

    for (int i = 0; i < max_tokens && !g_stop.load(); ++i) {
        llama_token id = llama_sampler_sample(smpl, session->ctx, -1);
        if (llama_vocab_is_eog(vocab, id)) break;

        char piece[256];
        int n = llama_token_to_piece(vocab, id, piece, sizeof(piece), 0, true);
        if (n > 0) {
            utf8buf.append(piece, n);
            if (is_complete_utf8(utf8buf)) {
                jstring js = env->NewStringUTF(utf8buf.c_str());
                if (js) {
                    env->CallVoidMethod(thiz, midToken, js);
                    env->DeleteLocalRef(js);
                    utf8buf.clear();
                }
            }
        }

        // Batch extendido para el token generado
        llama_batch_ext * b = llama_batch_ext_init(session->ctx);
        if (!b) break;
        int32_t idx = llama_batch_ext_add_token(b, 0, id);
        if (idx >= 0) {
            llama_pos pos = next_pos++;
            llama_batch_ext_set_pos(b, idx, &pos);
            if (llama_process(session->ctx, LLAMA_PROCESS_TYPE_DECODE, b) != 0) {
                llama_batch_ext_free(b);
                break;
            }
        }
        llama_batch_ext_free(b);
    }

    if (!utf8buf.empty() && is_complete_utf8(utf8buf)) {
        jstring js = env->NewStringUTF(utf8buf.c_str());
        if (js) {
            env->CallVoidMethod(thiz, midToken, js);
            env->DeleteLocalRef(js);
        }
    }

    llama_sampler_free(smpl);
    env->CallVoidMethod(thiz, midDone);
}

extern "C" JNIEXPORT void JNICALL
Java_com_tuapp_asistente_actions_LlamaBridge_nativeStop(
    JNIEnv *, jobject, jlong) {
    g_stop.store(true);
}

extern "C" JNIEXPORT void JNICALL
Java_com_tuapp_asistente_actions_LlamaBridge_nativeFree(
    JNIEnv *, jobject, jlong ptr) {
    auto * session = reinterpret_cast<LlamaSession *>(ptr);
    if (!session) return;
    if (session->ctx) llama_free(session->ctx);
    if (session->model) llama_model_free(session->model);
    delete session;
}