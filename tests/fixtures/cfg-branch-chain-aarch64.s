.text
.global cfg_branch_chain
.type cfg_branch_chain, %function
cfg_branch_chain:
    // The 511 conditional branches give the CFG distinct taken and fall-through paths.
    .rept 511
    cbz x0, 1f
    eor x0, x0, x1
1:
    .endr
    ret
.size cfg_branch_chain, .-cfg_branch_chain

.section .note.GNU-stack,"",%progbits
