#define _GNU_SOURCE
#include <dlfcn.h>
#include <jni.h>

/* This shared adapter is used with both implementations of the scalar helper. */
extern jlong jni_subtract(jlong left, jlong right);

static jint subtract_int(JNIEnv *env, jclass owner, jint left, jint right)
{
    (void)env;
    (void)owner;
    return (jint)jni_subtract(left, right);
}

static jlong subtract_long(JNIEnv *env, jobject receiver, jlong left, jlong right)
{
    (void)env;
    (void)receiver;
    return jni_subtract(left, right);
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
                                                      "(Ljava/lang/String;Ljava/lang/String;I)V");
    if (record_method == NULL)
        return JNI_ERR;
    jstring path = (*env)->NewStringUTF(env, location.dli_fname);
    if (path == NULL)
        return JNI_ERR;
    (*env)->CallStaticVoidMethod(env, owner, record_path, path);
    if ((*env)->ExceptionCheck(env))
        return JNI_ERR;

    const JNINativeMethod methods[] = {
        {"subtract", "(II)I", (void *)subtract_int},
        {"subtract", "(JJ)J", (void *)subtract_long}
    };
    const int count = sizeof methods / sizeof methods[0];
    const jint status = (*env)->RegisterNatives(env, owner, methods, count);
    if (status != JNI_OK)
        return JNI_ERR;
    for (int i = 0; i < count; ++i) {
        jstring name = (*env)->NewStringUTF(env, methods[i].name);
        if (name == NULL)
            return JNI_ERR;
        jstring descriptor = (*env)->NewStringUTF(env, methods[i].signature);
        if (descriptor == NULL)
            return JNI_ERR;
        (*env)->CallStaticVoidMethod(env, owner, record_method, name, descriptor, status);
        if ((*env)->ExceptionCheck(env))
            return JNI_ERR;
    }
    return JNI_VERSION_1_6;
}
