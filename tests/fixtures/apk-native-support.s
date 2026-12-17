.text
.global fixture_support
.type fixture_support, %function
fixture_support:
    mov x0, #7
    ret
.size fixture_support, .-fixture_support

.ifdef short_only
.global Java_Example_call
.type Java_Example_call, %function
Java_Example_call:
    mov x0, #4
    ret
.size Java_Example_call, .-Java_Example_call
.else
.global Java_Example_call__J
.type Java_Example_call__J, %function
Java_Example_call__J:
    mov x0, #3
    ret
.size Java_Example_call__J, .-Java_Example_call__J
.endif

.global JNI_OnLoad
.type JNI_OnLoad, %function
JNI_OnLoad:
    movz x0, #6
    movk x0, #1, lsl #16
    ret
.size JNI_OnLoad, .-JNI_OnLoad
