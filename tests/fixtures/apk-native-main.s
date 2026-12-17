.text
.global fixture_entry
.type fixture_entry, %function
fixture_entry:
    b fixture_support
.size fixture_entry, .-fixture_entry

.global Java_Example_call__I
.type Java_Example_call__I, %function
Java_Example_call__I:
    mov x0, #1
    ret
.size Java_Example_call__I, .-Java_Example_call__I

.type fixture_local_callback, %function
fixture_local_callback:
    mov x0, #1
    ret
.size fixture_local_callback, .-fixture_local_callback

.global Java_Example_call__J
.hidden Java_Example_call__J
.type Java_Example_call__J, %function
Java_Example_call__J:
    mov x0, #2
    ret
.size Java_Example_call__J, .-Java_Example_call__J
