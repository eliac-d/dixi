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

static std::string jstring_to_string(JNIEnv * env, jstring s) {
    if (!s) return "";
    const char * chars = env->GetStringUTFChars(s, nullptr);
    std::string out(chars ? chars : "");
    env->ReleaseStringUTFChars(s, chars);
    return out;
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_orbit_assistant_actions_LlamaBridge_nativeLoadModel(
    JNIEnv * env, jobject /*thiz*/, jstring jpath, jint n_ctx, jint n_threads) {

    std::string path = jstring_to_string(env, jpath);
    llama_backend_init();

    llama_model_params mparams = llama_model_default_params();
    mparams.use_mmap = true;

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
Java_com_orbit_assistant_actions_LlamaBridge_nativeGenerate(
    JNIEnv * env, jobject thiz, jlong ptr, jstring jprompt,
    jint max_tokens, jfloat temperature, jfloat top_p) {

    auto * session = reinterpret_cast<LlamaSession *>(ptr);
    if (!session || !session->ctx || !session->model) return;

    g_stop.store(false);
    std::string prompt = jstring_to_string(env, jprompt);

    jclass cls = env->GetObjectClass(thiz);
    jmethodID midToken = env->GetMethodID(cls, "onNativeToken", "(Ljava/lang/String;)V");
    jmethodID midDone = env->GetMethodID(cls, "onNativeDone", "()V");

    // Tokenizar prompt
    const llama_vocab * vocab = session->vocab;
    int n_prompt = -llama_tokenize(vocab, prompt.c_str(), prompt.size(), nullptr, 0, true, true);
    if (n_prompt <= 0) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }
    std::vector<llama_token> tokens(n_prompt);
    if (llama_tokenize(vocab, prompt.c_str(), prompt.size(), tokens.data(), tokens.size(), true, true) < 0) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }

    // Limitar al contexto disponible
    int n_ctx = llama_n_ctx(session->ctx);
    if ((int) tokens.size() > n_ctx - max_tokens - 8) {
        int keep = n_ctx - max_tokens - 8;
        if (keep > 0) {
            tokens.erase(tokens.begin(), tokens.end() - keep);
        }
    }

    // Decodificar prompt
    llama_batch batch = llama_batch_get_one(tokens.data(), tokens.size());
    if (llama_decode(session->ctx, batch) != 0) {
        env->CallVoidMethod(thiz, midDone);
        return;
    }

    // Sampler
    auto * smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
    llama_sampler_chain_add(smpl, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(smpl, llama_sampler_init_top_p(top_p, 1));
    llama_sampler_chain_add(smpl, llama_sampler_init_temp(temperature));
    llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));

    std::string utf8buf;

    for (int i = 0; i < max_tokens && !g_stop.load(); ++i) {
        llama_token id = llama_sampler_sample(smpl, session->ctx, -1);
        if (llama_vocab_is_eog(vocab, id)) break;

        char piece[256];
        int n = llama_token_to_piece(vocab, id, piece, sizeof(piece), 0, true);
        if (n > 0) {
            utf8buf.append(piece, n);
            // Emitir cuando sea UTF-8 razonablemente completo
            bool flush = utf8buf.size() >= 4 || (unsigned char) piece[n - 1] < 0x80;
            if (flush) {
                jstring js = env->NewStringUTF(utf8buf.c_str());
                if (js) {
                    env->CallVoidMethod(thiz, midToken, js);
                    env->DeleteLocalRef(js);
                    utf8buf.clear();
                }
            }
        }

        llama_batch b = llama_batch_get_one(&id, 1);
        if (llama_decode(session->ctx, b) != 0) break;
    }

    if (!utf8buf.empty()) {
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
Java_com_orbit_assistant_actions_LlamaBridge_nativeStop(
    JNIEnv * /*env*/, jobject /*thiz*/, jlong /*ptr*/) {
    g_stop.store(true);
}

extern "C" JNIEXPORT void JNICALL
Java_com_orbit_assistant_actions_LlamaBridge_nativeFree(
    JNIEnv * /*env*/, jobject /*thiz*/, jlong ptr) {
    auto * session = reinterpret_cast<LlamaSession *>(ptr);
    if (!session) return;
    if (session->ctx) llama_free(session->ctx);
    if (session->model) llama_model_free(session->model);
    delete session;
}