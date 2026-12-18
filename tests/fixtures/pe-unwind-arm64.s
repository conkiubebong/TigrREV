.text
.globl fixture_entry
fixture_entry:
    sub sp, sp, #16
    mov w0, #17
    add sp, sp, #16
    ret

.p2align 4
fixture_xdata:
    sub sp, sp, #16
    mov w0, #31
    add sp, sp, #16
    ret

.section .xdata,"dr"
.p2align 2
fixture_unwind:
    .long 0x08200004     // Four instructions, one code word, shared epilog index 0.
    .byte 0x01, 0xE4, 0xE3, 0xE3  // Allocate 16 bytes, end, padding.

.section .pdata,"dr"
.p2align 2
    .rva fixture_entry
    .long 0x00800011     // One 16-byte frame unit, four instructions, packed flag.
    .rva fixture_xdata
    .rva fixture_unwind
