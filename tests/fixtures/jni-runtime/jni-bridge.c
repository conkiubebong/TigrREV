#define _GNU_SOURCE
#include <dlfcn.h>
#include <jni.h>
#include <stdint.h>
#ifdef TIGR_CALLBACK
#include <limits.h>
#include <stdio.h>
#include <string.h>
#endif

/* This shared adapter is used with both implementations of the scalar helper. */
extern jlong jni_subtract(jlong left, jlong right);

#ifdef TIGR_CALLBACK
typedef jlong (*ReconstructedCallback)(jlong, jlong, jlong, jlong);
static ReconstructedCallback reconstructed_int;
static ReconstructedCallback reconstructed_long;

static int load_callback(JNIEnv *env, jclass owner, const char *helper_path,
                         const char *library, const char *symbol, const char *record_method,
                         ReconstructedCallback *callback)
{
    const char *separator = strrchr(helper_path, '/');
    if (separator == NULL)
        return JNI_ERR;
    char path[PATH_MAX];
    int length = snprintf(path, sizeof path, "%.*s/%s",
                          (int)(separator - helper_path), helper_path, library);
    if (length < 0 || (size_t)length >= sizeof path)
        return JNI_ERR;
    void *module = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (module == NULL)
        return JNI_ERR;
    void *entry = dlsym(module, symbol);
    Dl_info location;
    if (entry == NULL || dladdr(entry, &location) == 0 || location.dli_fname == NULL ||
            strcmp(path, location.dli_fname) != 0)
        return JNI_ERR;
    jmethodID record = (*env)->GetStaticMethodID(env, owner, record_method,
                                                "(Ljava/lang/String;)V");
    if (record == NULL)
        return JNI_ERR;
    jstring callback_path = (*env)->NewStringUTF(env, location.dli_fname);
    if (callback_path == NULL)
        return JNI_ERR;
    (*env)->CallStaticVoidMethod(env, owner, record, callback_path);
    if ((*env)->ExceptionCheck(env))
        return JNI_ERR;
    *callback = (ReconstructedCallback)entry;
    return JNI_OK;
}
#endif

static jint subtract_int(JNIEnv *env, jclass owner, jint left, jint right)
{
#ifdef TIGR_CALLBACK
    return (jint)reconstructed_int((jlong)(uintptr_t)env, (jlong)(uintptr_t)owner, left, right);
#else
    (void)env;
    (void)owner;
    return (jint)jni_subtract(left, right);
#endif
}

static jlong subtract_long(JNIEnv *env, jobject receiver, jlong left, jlong right)
{
#ifdef TIGR_CALLBACK
    return reconstructed_long((jlong)(uintptr_t)env, (jlong)(uintptr_t)receiver, left, right);
#else
    (void)env;
    (void)receiver;
    return jni_subtract(left, right);
#endif
}

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved)
{
    (void)reserved;
    JNIEnv *env = NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK)
        return JNI_ERR;
    Dl_info location;
    if (dladdr((void *)jni_subtract, &location) == 0 || location.dli_fname == NULL)
        return JNI_ERR;
    jclass owner = (*env)->FindClass(env, "org/tigrrev/jnifixture/Example");
    if (owner == NULL)
        return JNI_ERR;
    jmethodID record_path = (*env)->GetStaticMethodID(env, owner, "recordImplementation",
                                                    "(Ljava/lang/String;)V");
    if (record_path == NULL)
        return JNI_ERR;
    jmethodID record_method = (*env)->GetStaticMethodID(env, owner, "recordRegistration",
                                                      "(Ljava/lang/String;Ljava/lang/String;ILjava/lang/String;J)V");
    if (record_method == NULL)
        return JNI_ERR;
    jstring path = (*env)->NewStringUTF(env, location.dli_fname);
    if (path == NULL)
        return JNI_ERR;
    (*env)->CallStaticVoidMethod(env, owner, record_path, path);
    if ((*env)->ExceptionCheck(env))
        return JNI_ERR;
#ifdef TIGR_CALLBACK
    if (load_callback(env, owner, location.dli_fname, "libjni-callback-int.so", "tigr_jni_callback_int",
                      "recordIntCallbackImplementation", &reconstructed_int) != JNI_OK ||
        load_callback(env, owner, location.dli_fname, "libjni-callback-long.so", "tigr_jni_callback_long",
                      "recordLongCallbackImplementation", &reconstructed_long) != JNI_OK)
        return JNI_ERR;
#endif

    const JNINativeMethod methods[] = {
        {"subtract", "(II)I", (void *)subtract_int},
        {"subtract", "(JJ)J", (void *)subtract_long}
    };
    const int count = sizeof methods / sizeof methods[0];
    const jint status = (*env)->RegisterNatives(env, owner, methods, count);
    if (status != JNI_OK)
        return JNI_ERR;
    for (int i = 0; i < count; ++i) {
        Dl_info callback;
        uintptr_t entry = (uintptr_t)methods[i].fnPtr;
        if (dladdr(methods[i].fnPtr, &callback) == 0 || callback.dli_fname == NULL ||
                callback.dli_fbase == NULL || entry < (uintptr_t)callback.dli_fbase)
            return JNI_ERR;
        jstring name = (*env)->NewStringUTF(env, methods[i].name);
        if (name == NULL)
            return JNI_ERR;
        jstring descriptor = (*env)->NewStringUTF(env, methods[i].signature);
        if (descriptor == NULL)
            return JNI_ERR;
        jstring module = (*env)->NewStringUTF(env, callback.dli_fname);
        if (module == NULL)
            return JNI_ERR;
        jlong rva = (jlong)(entry - (uintptr_t)callback.dli_fbase);
        (*env)->CallStaticVoidMethod(env, owner, record_method, name, descriptor, status, module, rva);
        if ((*env)->ExceptionCheck(env))
            return JNI_ERR;
    }
    return JNI_VERSION_1_6;
}
