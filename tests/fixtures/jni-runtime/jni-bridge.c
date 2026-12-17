#define _GNU_SOURCE
#include <dlfcn.h>
#include <jni.h>
#include <stdio.h>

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
    printf("implementation_path=%s\n", location.dli_fname);
    jclass owner = (*env)->FindClass(env, "Example");
    if (owner == NULL)
        return JNI_ERR;

    const JNINativeMethod methods[] = {
        {"subtract", "(II)I", (void *)subtract_int},
        {"subtract", "(JJ)J", (void *)subtract_long}
    };
    const int count = sizeof methods / sizeof methods[0];
    const jint status = (*env)->RegisterNatives(env, owner, methods, count);
    for (int i = 0; i < count; ++i)
        printf("registration owner=LExample; name=%s signature=%s status=%d\n",
               methods[i].name, methods[i].signature, status);
    fflush(stdout);
    (*env)->DeleteLocalRef(env, owner);
    return status == JNI_OK ? JNI_VERSION_1_6 : JNI_ERR;
}
