// Assemble with llvm-mc -triple=arm64-apple-macos11.0 -mattr=+v8.3a -filetype=obj.
// Link with ld64.lld -arch arm64 -platform_version macos 11.0 11.0 -e _main.
.text
.p2align 4
.globl _fixture_auth_return_a
_fixture_auth_return_a:
    paciasp
    retaa

.p2align 4
.globl _fixture_auth_return_b
_fixture_auth_return_b:
    pacibsp
    retab

// Give the second authenticated return a following LC_FUNCTION_STARTS entry.
.p2align 4
.globl _main
_main:
    mov w0, #0
    ret
