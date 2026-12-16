#include <jni.h>
#include <atomic>
#include <string>
#include <vector>
#include <algorithm>
#include <exception>
#include <android/log.h>
#include "llama.h"
#include "ggml.h"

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

static jstring utf8_to_jstring(JNIEnv * env, const std::string & s) {
    if (s.empty()) return env->NewStringUTF("");
    jbyteArray bytes = env->NewByteArray((jsize) s.size());
    if (!bytes) return nullptr;
    env->SetByteArrayRegion(bytes, 0, (jsize) s.size(), reinterpret_cast<const jbyte *>(s.data()));
    jclass strClass = env->FindClass("java/lang/String");
    jmethodID ctor = env->GetMethodID(strClass, "<init>", "([BLjava/lang/String;)V");
    jstring charset = env->NewStringUTF("UTF-8");
    jstring result = (jstring) env->NewObject(strClass, ctor, bytes, charset);
    env->DeleteLocalRef(bytes);
    env->DeleteLocalRef(charset);
    env->DeleteLocalRef(strClass);
    return result;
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

    try {
        std::string path = jstring_to_string(env, jpath);

        if (!g_backend_initialized) {
            llama_backend_init();
            g_backend_initialized = true;
        }

        llama_model_params mparams = llama_model_default_params();

        llama_model * model = llama_model_load_from_file(path.c_str(), mparams);
        if (!model) {
            LOGE("No se pudo cargar el modelo: %s", path.c_str());
            return 0;
        }

        llama_context_params cparams = llama_context_default_params();
        int safe_ctx = std::max(512, std::min((int) n_ctx, 2048));
        int safe_threads = std::max(1, std::min((int) n_threads, 4));

        cparams.n_ctx = (uint32_t) safe_ctx;
        cparams.n_batch = 256;
        cparams.n_ubatch = 256;
        cparams.n_threads = (int32_t) safe_threads;
        cparams.n_threads_batch = (int32_t) safe_threads;

        cparams.type_k = GGML_TYPE_Q8_0;
        cparams.type_v = GGML_TYPE_F16;
        cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED;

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
    } catch (const std::exception & e) {
        LOGE("Error cargando modelo: %s", e.what());
        return 0;
    } catch (...) {
        LOGE("Error desconocido cargando modelo");
        return 0;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_tuapp_asistente_actions_LlamaBridge_nativeGenerate(
    JNIEnv * env, jobject thiz, jlong ptr, jstring jprompt,
    jint max_tokens, jfloat temperature, jfloat top_p) {

    auto * session = reinterpret_cast<LlamaSession *>(ptr);
    if (!session || !session->ctx || !session->model) return;

    jclass cls = env->GetObjectClass(thiz);
    jmethodID midToken = env->GetMethodID(cls, "onNativeToken", "(Ljava/lang/String;)V");
    jmethodID midDone = env->GetMethodID(cls, "onNativeDone", "()V");
    jmethodID midError = env->GetMethodID(cls, "onNativeError", "(Ljava/lang/String;)V");

    bool done_called = false;
    auto finish = [&]() {
        if (!done_called) {
            done_called = true;
            env->CallVoidMethod(thiz, midDone);
        }
    };

    try {
        g_stop.store(false);
        std::string prompt = jstring_to_string(env, jprompt);
        if (prompt.empty()) {
            finish();
            return;
        }

        llama_memory_clear(llama_get_memory(session->ctx), true);

        const llama_vocab * vocab = session->vocab;

        int n_prompt = -llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), nullptr, 0, true, true);
        if (n_prompt <= 0) {
            jstring js = utf8_to_jstring(env, "Prompt vacío o inválido");
            if (js) {
                env->CallVoidMethod(thiz, midError, js);
                env->DeleteLocalRef(js);
            }
            finish();
            return;
        }

        std::vector<llama_token> tokens(n_prompt);
        if (llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), tokens.data(), (int32_t) tokens.size(), true, true) < 0) {
            jstring js = utf8_to_jstring(env, "Error tokenizando prompt");
            if (js) {
                env->CallVoidMethod(thiz, midError, js);
                env->DeleteLocalRef(js);
            }
            finish();
            return;
        }

        int n_ctx = (int) llama_n_ctx(session->ctx);
        int max_decode = std::min(n_ctx - max_tokens - 8, 256);
        if (max_decode <= 0) max_decode = 16;
        if ((int) tokens.size() > max_decode) {
            tokens.erase(tokens.begin(), tokens.end() - max_decode);
        }

        int tokens_size = (int) tokens.size();
        int safe_max_tokens = std::max(1, std::min((int) max_tokens, n_ctx - tokens_size - 4));

        llama_batch_ext * batch = llama_batch_ext_init(session->ctx);
        if (!batch) {
            jstring js = utf8_to_jstring(env, "No se pudo inicializar batch");
            if (js) {
                env->CallVoidMethod(thiz, midError, js);
                env->DeleteLocalRef(js);
            }
            finish();
            return;
        }

        int32_t last_idx = -1;
        for (int i = 0; i < tokens_size; ++i) {
            int32_t idx = llama_batch_ext_add_token(batch, 0, tokens[i]);
            if (idx < 0) continue;
            llama_pos pos = (llama_pos) i;
            llama_batch_ext_set_pos(batch, idx, &pos);
            last_idx = idx;
        }
        if (last_idx >= 0) {
            llama_batch_ext_set_output_logits(batch, last_idx, true);
        }

        if (llama_process(session->ctx, LLAMA_PROCESS_TYPE_DECODE, batch) != 0) {
            llama_batch_ext_free(batch);
            jstring js = utf8_to_jstring(env, "Error procesando prompt");
            if (js) {
                env->CallVoidMethod(thiz, midError, js);
                env->DeleteLocalRef(js);
            }
            finish();
            return;
        }
        llama_batch_ext_free(batch);

        auto * smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
        llama_sampler_chain_add(smpl, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.15f, 0.0f, 0.0f));
        llama_sampler_chain_add(smpl, llama_sampler_init_top_k(40));
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(top_p, 1));
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));

        std::string utf8buf;
        llama_pos next_pos = (llama_pos) tokens_size;

        for (int i = 0; i < safe_max_tokens && !g_stop.load(); ++i) {
            llama_token id = llama_sampler_sample(smpl, session->ctx, -1);
            if (llama_vocab_is_eog(vocab, id)) break;

            char piece[256];
            int n = llama_token_to_piece(vocab, id, piece, sizeof(piece), 0, true);
            if (n > 0) {
                utf8buf.append(piece, n);
                if (is_complete_utf8(utf8buf)) {
                    jstring js = utf8_to_jstring(env, utf8buf);
                    if (js) {
                        env->CallVoidMethod(thiz, midToken, js);
                        env->DeleteLocalRef(js);
                        utf8buf.clear();
                    }
                }
            }

            llama_batch_ext * b = llama_batch_ext_init(session->ctx);
            if (!b) break;
            int32_t idx = llama_batch_ext_add_token(b, 0, id);
            if (idx >= 0) {
                llama_pos pos = next_pos++;
                llama_batch_ext_set_pos(b, idx, &pos);
                llama_batch_ext_set_output_logits(b, idx, true);
                if (llama_process(session->ctx, LLAMA_PROCESS_TYPE_DECODE, b) != 0) {
                    llama_batch_ext_free(b);
                    break;
                }
            }
            llama_batch_ext_free(b);
        }

        if (!utf8buf.empty() && is_complete_utf8(utf8buf)) {
            jstring js = utf8_to_jstring(env, utf8buf);
            if (js) {
                env->CallVoidMethod(thiz, midToken, js);
                env->DeleteLocalRef(js);
            }
        }

        llama_sampler_free(smpl);
        finish();
    } catch (const std::exception & e) {
        jstring js = utf8_to_jstring(env, e.what());
        if (js) {
            env->CallVoidMethod(thiz, midError, js);
            env->DeleteLocalRef(js);
        }
        finish();
    } catch (...) {
        jstring js = utf8_to_jstring(env, "Memoria insuficiente en el modelo local");
        if (js) {
            env->CallVoidMethod(thiz, midError, js);
            env->DeleteLocalRef(js);
        }
        finish();
    }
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
    g_stop.store(true);
    if (session->ctx) llama_free(session->ctx);
    if (session->model) llama_model_free(session->model);
    delete session;
}
