// Assemble for arm64-apple-macos13 and link as a dylib with ld64.lld.
// Use -no_fixup_chains or -fixup_chains to select the export-trie load command.
.text
.p2align 2
.globl _fixture_export_function
_fixture_export_function:
    mov w0, #7
    ret

.data
.p2align 3
.globl _fixture_export_data
_fixture_export_data:
    .quad 0x1122334455667788

.private_extern _fixture_hidden
_fixture_hidden:
    .quad 0x8877665544332211
