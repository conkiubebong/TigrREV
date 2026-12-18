# Assemble with x86_64-w64-mingw32-as and link with -e fixture_entry.
# Set PE data directory 13 to the RVA of .didat and a size of 64 bytes.
.text
.globl fixture_entry
.seh_proc fixture_entry
fixture_entry:
    sub $40, %rsp
    .seh_stackalloc 40
    .seh_endprologue
    call *delay_iat(%rip)
    call *delay_iat_ordinal(%rip)
    add $40, %rsp
    ret
    .seh_endproc

# Placeholder for unresolved IAT cells in this static fixture.
delay_unresolved:
    ud2

.section .didat,"dw"
.p2align 3
    .long 1                    # Descriptor pointers are RVAs.
    .rva delay_dll
    .rva delay_module_handle
    .rva delay_iat
    .rva delay_int
    .long 0, 0, 0              # Bound IAT, unload IAT, timestamp.
    .zero 32                   # End of the descriptor array.

delay_module_handle:
    .quad 0

delay_int:
    .rva delay_named
    .long 0                    # Upper half of the PE32+ name thunk.
    .quad 0x8000000000000005   # Ordinal 5.
    .quad 0

delay_iat:
    .quad delay_unresolved
delay_iat_ordinal:
    .quad delay_unresolved
    .quad 0

delay_dll:
    .asciz "fixture_peer.dll"

.p2align 1
delay_named:
    .short 0                   # Hint.
    .asciz "fixture_named"
