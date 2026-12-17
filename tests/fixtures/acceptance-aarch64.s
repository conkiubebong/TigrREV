.text
.global sample
.type sample, %function
sample:
    mrs x0, nzcv
    msr nzcv, x0
    ret
.size sample, .-sample
